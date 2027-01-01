// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// How a chapter kept as one file is read. FB2, Word and text files become
/// an EPUB when they are imported.
enum DocumentKind {
  /// Its pages are drawn as pictures when the reader needs them.
  pdf,
  epub,
  mobi;

  /// Read in the text reader, where progress is a percentage.
  bool get isBook => this != pdf;
}

/// A chapter kept as the file it was imported from.
class LocalDocument {
  const LocalDocument({required this.kind, required this.file, this.cover});

  final DocumentKind kind;
  final File file;

  /// Its cover picture, beside [file].
  final File? cover;

  static LocalDocument? decode(String? json, String folder) {
    if (json == null) return null;
    final data = jsonDecode(json) as Map<String, dynamic>;
    return LocalDocument(
      kind: DocumentKind.values.byName(data['kind'] as String),
      file: File(p.join(folder, data['file'] as String)),
      cover: switch (data['cover']) {
        final String name => File(p.join(folder, name)),
        _ => null,
      },
    );
  }

  /// Names only: the folder moves when iOS updates the app.
  String encode() => jsonEncode({
    'kind': kind.name,
    'file': p.basename(file.path),
    if (cover case final cover?) 'cover': p.basename(cover.path),
  });
}

/// Where a book was left, as the text reader understands it, and how far
/// through that is.
typedef BookPlace = ({String place, int percent});

/// A place the reader marked in a book.
typedef BookBookmark = ({
  String place,

  /// The words there.
  String label,
  int percent,
  DateTime createdAt,
});

/// The highest progress a book has, so its "page count" is one more.
const bookProgressEnd = 100;
