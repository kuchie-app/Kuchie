// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../local_collection/data/files/local_document.dart';
import '../../local_collection/data/files/zip_book.dart';

typedef BookResponse = ({Uint8List bytes, String type});

/// Answers what the book reader's page asks for: its own code, and the open
/// book piece by piece. Nothing goes over the network.
class BookServer {
  BookServer({required this.document, required this.loadAsset});

  final LocalDocument document;

  /// A file of `assets/book/`.
  final Future<Uint8List> Function(String name) loadAsset;

  late final Future<ZipBook> _zip = () {
    final path = document.file.path;
    return Isolate.run(() => ZipBook.openSync(path));
  }();

  static final _asset = RegExp(r'^[a-z\d-]+(/[a-z\d-]+)*\.(html|js)$');

  /// Larger entries are unpacked away from the screen's own thread.
  static const _large = 256 * 1024;

  static final _none = (
    bytes: Uint8List(0),
    type: 'application/octet-stream',
  );

  /// The answer for [uri], empty when there is nothing there: the page only
  /// asks for what it was told exists.
  Future<BookResponse> answer(Uri uri) async {
    try {
      final path = uri.pathSegments.join('/');
      if (path == 'book/names') {
        final zip = await _zip;
        return (
          bytes: utf8.encode(
            jsonEncode({for (final name in zip.names) name: zip.sizeOf(name)}),
          ),
          type: 'application/json',
        );
      }
      if (path.startsWith('book/entry/')) {
        return (
          bytes:
              await _entry(path.substring('book/entry/'.length)) ??
              _none.bytes,
          type: _none.type,
        );
      }
      if (path.startsWith('book/range/')) {
        final [start, end] = path.substring('book/range/'.length).split('-');
        return (
          bytes: await _range(int.parse(start), int.parse(end)),
          type: _none.type,
        );
      }
      if (!_asset.hasMatch(path)) return _none;
      return (
        bytes: await loadAsset(path),
        type: path.endsWith('.html') ? 'text/html' : 'text/javascript',
      );
    } on Object {
      // A damaged entry leaves a gap in the book, not a closed reader.
      return _none;
    }
  }

  Future<Uint8List?> _entry(String name) async {
    final zip = await _zip;
    if (zip.sizeOf(name) < _large) return zip.read(name);
    return Isolate.run(() => zip.read(name));
  }

  Future<Uint8List> _range(int start, int end) async {
    final file = await document.file.open();
    try {
      final size = await file.length();
      final from = start.clamp(0, size);
      await file.setPosition(from);
      return await file.read(
        math.min(end.clamp(from, size) - from, 4 * 1024 * 1024),
      );
    } finally {
      await file.close();
    }
  }
}
