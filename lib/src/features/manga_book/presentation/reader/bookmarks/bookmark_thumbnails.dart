// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../../widgets/server_image.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../settings/data/server_connection/server_port.dart';
import '../../../../settings/data/server_connection/server_url.dart';
import '../../../domain/chapter/chapter_model.dart';

final bookmarkThumbnailsProvider = Provider<BookmarkThumbnails>((ref) {
  final thumbnails = BookmarkThumbnails();
  ref.onDispose(thumbnails.changed.dispose);
  return thumbnails;
});

/// A small picture of every page bookmarked on this device. Page lists are
/// gone once a chapter closes, and loading whole chapters again only to show
/// what was bookmarked would cost far more than the 20 KB each of these has.
class BookmarkThumbnails {
  BookmarkThumbnails({Future<Directory> Function()? folder, this.most = 2000})
    : _folderOf = folder ?? _inSupport;

  static const width = 240;
  static const height = 344;

  /// The oldest go beyond this many.
  final int most;
  final Future<Directory> Function() _folderOf;

  /// Tells an open list that one came or went.
  final changed = ValueNotifier(0);

  static final _name = RegExp(r'^.+-\d+\.jpg$');

  Directory? _folder;
  Future<Directory>? _opening;
  final _names = <String>{};

  static Future<Directory> _inSupport() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'bookmark_pages'),
  );

  /// Lists the folder, the first time it is needed.
  Future<Directory> open() => _opening ??= () async {
    final folder = await _folderOf();
    await folder.create(recursive: true);
    final files = [
      await for (final entry in folder.list())
        if (entry is File && _name.hasMatch(p.basename(entry.path))) entry,
    ];
    if (files.length > most) {
      final ages = {
        for (final file in files) file: (await file.stat()).modified,
      };
      files.sort((a, b) => ages[b]!.compareTo(ages[a]!));
      for (final old in files.sublist(most)) {
        await old.delete();
      }
      files.length = most;
    }
    _names.addAll([for (final file in files) p.basename(file.path)]);
    _folder = folder;
    changed.value++;
    return folder;
  }();

  static String nameOf(WidgetRef ref, int chapterId, int page) =>
      '${chapterOf(ref, chapterId)}-$page.jpg';

  /// What the names of a chapter's pages start with: its number, which a Local
  /// chapter has on every device, and a server's chapter only on that server.
  static String chapterOf(WidgetRef ref, int chapterId) {
    if (!canBeServerId(chapterId)) return 'l$chapterId';
    final server =
        '${ref.read(serverUrlProvider)}|${ref.read(serverPortProvider)}';
    final hash = sha1.convert(utf8.encode(server)).toString().substring(0, 12);
    return 's$hash-$chapterId';
  }

  /// The picture of a page, if there is one and the folder has been [open]ed.
  File? find(String name) => switch (_folder) {
    final folder? when _names.contains(name) => File(p.join(folder.path, name)),
    _ => null,
  };

  /// Keeps [image], the page as the reader loaded it. One that can't be kept
  /// leaves the page with its number alone.
  Future<void> keep(
    WidgetRef ref,
    ChapterDto chapter,
    int page,
    String image,
  ) async {
    if (kIsWeb) return;
    try {
      final name = nameOf(ref, chapter.id, page);
      final file = File(await serverPageFilePath(ref, image));
      final bytes = await _small(file);
      if (bytes == null) return;
      final folder = await open();
      final part = File(p.join(folder.path, '$name.part'));
      await part.writeAsBytes(bytes);
      await part.rename(p.join(folder.path, name));
      _names.add(name);
      changed.value++;
    } on Object catch (error) {
      debugPrint('BookmarkThumbnails: $error');
    }
  }

  Future<void> drop(Iterable<String> names) async {
    if (kIsWeb) return;
    try {
      final folder = await open();
      for (final name in names) {
        if (_names.remove(name)) await File(p.join(folder.path, name)).delete();
      }
      changed.value++;
    } on Object catch (error) {
      debugPrint('BookmarkThumbnails: $error');
    }
  }

  /// Drops every page of [chapters], named by [chapterOf]: a list may not know
  /// which pages were bookmarked.
  Future<void> dropChapters(Set<String> chapters) async {
    if (kIsWeb) return;
    try {
      await open();
    } on Object catch (error) {
      return debugPrint('BookmarkThumbnails: $error');
    }
    final gone = [
      for (final name in _names)
        if (chapters.contains(name.substring(0, name.lastIndexOf('-')))) name,
    ];
    if (gone.isNotEmpty) await drop(gone);
  }

  static Future<Uint8List?> _small(File page) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(page.path);
    // Decoded small at once: a page of a long strip is large.
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final scale = math.min(1, math.max(width / w, height / h));
        return ui.TargetImageSize(
          width: math.max(1, (w * scale).round()),
          height: math.max(1, (h * scale).round()),
        );
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      final pixels = await image.toByteData();
      final size = (image.width, image.height);
      image.dispose();
      if (pixels == null) return null;
      return await compute(_encode, (
        pixels.buffer.asUint8List(),
        size.$1,
        size.$2,
      ));
    } finally {
      codec.dispose();
    }
  }
}

/// The top of the page, and the middle of a wide one.
Uint8List _encode((Uint8List, int, int) page) {
  final (pixels, w, h) = page;
  final whole = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: pixels.buffer,
    bytesOffset: pixels.offsetInBytes,
    numChannels: 4,
  );
  final width = math.min(w, BookmarkThumbnails.width);
  return img.encodeJpg(
    img.copyCrop(
      whole,
      x: (w - width) ~/ 2,
      y: 0,
      width: width,
      height: math.min(h, BookmarkThumbnails.height),
    ),
    quality: 80,
  );
}
