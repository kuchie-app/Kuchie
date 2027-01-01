// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;

import '../../../../utils/discard_folder.dart';
import 'import_support.dart';
import 'local_document.dart';

/// Draws the pages of one PDF as the reader reaches them, and deletes those
/// it has left far behind: a thousand pages would take half a gigabyte.
class DrawnPages {
  DrawnPages({
    required this.document,
    required this.pages,
    required this.support,
    required this.password,
  }) {
    _openFolders.add(_folder);
  }

  /// Folders of the PDFs open now; those of others are cleared.
  static final _openFolders = <String>{};
  String get _folder => pages.first.parent.path;

  void close() => _openFolders.remove(_folder);

  final LocalDocument document;

  /// Where each page is drawn.
  final List<File> pages;
  final ImportSupport support;
  final Future<String?> Function() password;

  /// Pages kept on either side of the one being read.
  static const kept = 40;

  late final _places = {
    for (final (index, page) in pages.indexed) page.uri.toString(): index,
  };
  String? _password;
  final _drawing = <int, Future<File>>{};
  final _drawn = <int>{};
  bool _swept = false;

  /// Sharp when zoomed in a little, and no more than an old phone holds.
  static int get width {
    final view = ui.PlatformDispatcher.instance.implicitView;
    final side = view?.physicalSize.shortestSide ?? 0;
    return (side * 1.5).round().clamp(1200, 2200);
  }

  Future<File> prepare(String uri) {
    final index = _places[uri]!;
    return _drawing[index] ??= _draw(index).whenComplete(() {
      unawaited(_drawing.remove(index));
    });
  }

  Future<File> _draw(int index) async {
    final page = pages[index];
    if (!_swept) {
      _swept = true;
      await page.parent.create(recursive: true);
      unawaited(_sweep(page.parent));
    }
    if (!await page.exists()) {
      try {
        await _drawTo(page, index);
      } on Object {
        // The system empties this folder when the device runs full.
        await page.parent.create(recursive: true);
        await _drawTo(page, index);
      }
    }
    _drawn.add(index);
    for (final far in _drawn.where((i) => (i - index).abs() > kept).toList()) {
      _drawn.remove(far);
      unawaited(_delete(pages[far]));
    }
    return page;
  }

  Future<void> _drawTo(File page, int index) async => support.drawPdfPage(
    document.file,
    index,
    page,
    maxWidth: width,
    // Asked again while missing: importing the file once more brings it back.
    password: _password ??= await password(),
  );

  /// Pages of an earlier visit, and of every other PDF.
  Future<void> _sweep(Directory folder) async {
    try {
      final own = {for (final page in pages) p.basename(page.path): page};
      await for (final entry in folder.list()) {
        final index = own.containsKey(p.basename(entry.path))
            ? _places[own[p.basename(entry.path)]!.uri.toString()]
            : null;
        if (index != null) _drawn.add(index);
      }
      await for (final other in folder.parent.list()) {
        if (other is Directory && !_openFolders.contains(other.path)) {
          await discardFolder(other);
        }
      }
    } on FileSystemException {
      // Cleared by the system meanwhile.
    }
  }

  Future<void> _delete(File page) async {
    try {
      await page.delete();
    } on FileSystemException {
      // Gone already.
    }
  }
}
