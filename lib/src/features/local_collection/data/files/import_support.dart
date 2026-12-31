// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'file_kind.dart';
import 'text_encoding.dart';

/// What importing needs from the system: PDFKit or PDFium, its picture
/// decoders and its text encodings.
abstract class ImportSupport implements TextDecoder {
  const ImportSupport();

  /// How many pages the PDF has. Throws an [ImportException]: `password`
  /// when [password] is missing or wrong.
  Future<int> pdfPageCount(File pdf, {String? password});

  /// Draws page [page], counted from 0, as a JPEG at [target], [maxWidth]
  /// pixels wide at most.
  Future<void> drawPdfPage(
    File pdf,
    int page,
    File target, {
    required int maxWidth,
    String? password,
  });

  /// Whether this device can show [picture].
  Future<bool> canShow(File picture);

  /// Keeps the password of the PDF saved as chapter [chapterId].
  Future<void> rememberPassword(String chapterId, String password);
}

/// One file that couldn't be imported.
typedef ImportFailure = ({String name, ImportProblem problem});

/// How an import of several files went.
typedef ImportResult = ({
  /// The titles that got a chapter, in the order they were picked, with the
  /// chapter to open.
  List<({String seriesId, String chapterId})> imported,
  List<ImportFailure> failed,

  /// Titles whose ComicInfo says which way pages turn.
  Map<String, bool> rightToLeft,
});
