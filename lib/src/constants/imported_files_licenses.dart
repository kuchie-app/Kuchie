// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/platform/platform_runtime.dart';

/// What imported files are read with: archives, books and, on Android, PDFs.
void registerImportedFilesLicenses() => LicenseRegistry.addLicense(() async* {
  for (final (name, file) in [
    ('libarchive', 'libarchive-BSD'),
    ('XZ Utils', 'xz-0BSD'),
    ('foliate-js', 'foliate-js-MIT'),
    ('fflate', 'fflate-MIT'),
    if (isAndroidRuntime) ...[
      ('PDFium', 'pdfium-BSD'),
      ('PdfiumAndroidKt', 'Apache-2.0'),
    ],
  ]) {
    yield LicenseEntryWithLineBreaks([
      name,
    ], await rootBundle.loadString('assets/licenses/$file.txt'));
  }
});
