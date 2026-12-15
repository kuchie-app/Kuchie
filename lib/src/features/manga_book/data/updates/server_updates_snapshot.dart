// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/chapter/chapter_model.dart';

/// The first page of a server's Updates, kept on this device so Updates
/// opens with the last list at once and the server's answer replaces it,
/// instead of loading from empty after every restart. One small file: one
/// server and filter at a time, at most one page.
class ServerUpdatesSnapshot {
  ServerUpdatesSnapshot({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  static const _fileName = 'server_updates_first_page.json';

  Future<File> _file() async =>
      File(p.join((await _directory()).path, _fileName));

  /// The saved page for [key], or null when none was saved for it.
  Future<List<ChapterWithMangaDto>?> read(String key) async {
    try {
      final file = await _file();
      if (!file.existsSync()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic> || json['key'] != key) return null;
      return [
        for (final item in json['items'] as List)
          ChapterWithMangaDto.fromJson(item as Map<String, dynamic>),
      ];
    } on Object {
      // A damaged or older file: the server's answer replaces it.
      return null;
    }
  }

  /// Saves [items] as the page for [key], replacing any other.
  Future<void> write(String key, List<ChapterWithMangaDto> items) async {
    try {
      final file = await _file();
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'key': key,
          'items': [for (final item in items) item.toJson()],
        }),
        flush: true,
      );
      await temp.rename(file.path);
    } on Object {
      // Only a faster start is lost.
    }
  }
}

/// Which server and filter a saved page belongs to.
String serverUpdatesSnapshotKey(String? serverUrl, Object filterInput) =>
    '${serverUrl ?? ''}|${jsonEncode(filterInput)}';

final serverUpdatesSnapshotProvider = Provider<ServerUpdatesSnapshot>(
  (ref) => ServerUpdatesSnapshot(),
);
