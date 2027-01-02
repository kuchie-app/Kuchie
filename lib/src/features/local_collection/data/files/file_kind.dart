// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:kuchie_archive/kuchie_archive.dart';
import 'package:path/path.dart' as p;

import 'zip_book.dart';

/// What a picked file turns out to be, by its content.
enum FileKind {
  /// CBZ, CBR, CB7, CBT and the archives they are.
  archive,
  image,
  pdf,
  epub,

  /// MOBI, PRC, AZW and AZW3.
  mobi,
  fb2,

  /// An FB2 inside a ZIP.
  fb2Zip,
  docx,
  odt,
  rtf,
  html,
  markdown,
  text;

  /// Read in the text reader rather than as pages.
  bool get isBook => switch (this) {
    archive || image || pdf => false,
    _ => true,
  };
}

/// Why a file can't be imported. Each has one short sentence in
/// `import_messages.dart`.
enum ImportProblem {
  damaged,
  drm,

  /// An archive or document that opens only with a password.
  locked,

  /// A PDF whose password wasn't given.
  password,
  unsupported,

  /// A format Kuchie reads, packed in a way it can't open.
  packing,

  /// The device's system can't show these pictures.
  device,
  noPages,
  tooLarge,
  storageFull,

  /// Anything else that went wrong on the way.
  failed,
}

class ImportException implements Exception {
  const ImportException(this.problem);

  factory ImportException.fromArchive(ArchiveReadException error) =>
      ImportException(switch (error.problem) {
        ArchiveProblem.damaged => ImportProblem.damaged,
        ArchiveProblem.locked => ImportProblem.locked,
        ArchiveProblem.unsupported => ImportProblem.packing,
        ArchiveProblem.tooLarge => ImportProblem.tooLarge,
        ArchiveProblem.disk => ImportProblem.storageFull,
        ArchiveProblem.unknownFormat => ImportProblem.unsupported,
      });

  final ImportProblem problem;

  @override
  String toString() => 'ImportException: ${problem.name}';
}

/// Pictures the reader can show; some only where the system decodes them.
const importImageExtensions = {
  '.jpg',
  '.jpeg',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
  '.avif',
  '.tif',
  '.tiff',
  '.heic',
  '.heif',
  '.jxl',
};

bool isImportImage(String path) =>
    importImageExtensions.contains(p.extension(path).toLowerCase()) &&
    !isHiddenPath(path);

/// Files the system leaves beside the real ones, as macOS does in archives.
bool isHiddenPath(String path) => path
    .split('/')
    .any(
      (part) =>
          part == '__MACOSX' ||
          part.startsWith('.') && part != '.' && part != '..',
    );

/// What none of these formats looks like is text.
const _neverText = {
  '.cbz',
  '.cbr',
  '.cb7',
  '.cbt',
  '.zip',
  '.rar',
  '.7z',
  '.tar',
  '.pdf',
  '.epub',
  '.mobi',
  '.prc',
  '.azw',
  '.azw3',
  '.docx',
  '.odt',
  ...importImageExtensions,
};

/// Looks into [path]; throws [ImportException] for files Kuchie can't read.
/// Blocks, so it runs off the UI isolate.
FileKind detectFileKind(String path) {
  final file = File(path).openSync();
  final Uint8List head;
  final int length;
  try {
    length = file.lengthSync();
    head = file.readSync(64 * 1024);
  } finally {
    file.closeSync();
  }
  if (head.isEmpty) throw const ImportException(ImportProblem.damaged);

  bool at(int offset, List<int> bytes) {
    if (head.length < offset + bytes.length) return false;
    for (var i = 0; i < bytes.length; i++) {
      if (head[offset + i] != bytes[i]) return false;
    }
    return true;
  }

  bool ascii(int offset, String text) => at(offset, latin1.encode(text));

  if (at(0, const [0x50, 0x4b, 3, 4]) || at(0, const [0x50, 0x4b, 5, 6])) {
    if (!_hasZipEnd(path)) throw const ImportException(ImportProblem.damaged);
    return _zipKind(path);
  }
  if (ascii(0, 'Rar!\x1a\x07') ||
      at(0, const [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c]) ||
      ascii(257, 'ustar') ||
      _isTar(head) ||
      at(0, const [0x1f, 0x8b]) ||
      at(0, const [0xfd, 0x37, 0x7a, 0x58, 0x5a])) {
    return FileKind.archive;
  }
  // PDF readers accept a few bytes of junk before the header.
  final start = latin1.decode(head.sublist(0, head.length.clamp(0, 1024)));
  if (start.contains('%PDF-')) return FileKind.pdf;
  if (ascii(60, 'BOOKMOBI')) return FileKind.mobi;
  if (at(0, const [0xea, 0x44, 0x52, 0x4d, 0x49, 0x4f, 0x4e, 0xee])) {
    throw const ImportException(ImportProblem.drm);
  }
  if (_isPicture(head)) return FileKind.image;
  if (ascii(0, r'{\rtf')) return FileKind.rtf;
  // KFX, old Word, DjVu, LIT, CHM, ACE and the old Palm books.
  if (ascii(0, 'CONT') && head.length > 4 && head[4] < 8 ||
      at(0, const [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]) ||
      ascii(0, 'AT&TFORM') ||
      ascii(0, 'ITOLITLS') ||
      ascii(0, 'ITSF') ||
      ascii(7, '**ACE**') ||
      ascii(0, 'TPZ') ||
      ascii(60, 'TEXtREAd')) {
    throw const ImportException(ImportProblem.unsupported);
  }
  final extension = p.extension(path).toLowerCase();
  // Cut short, or the web page a download answered with instead of the file.
  if (_neverText.contains(extension)) {
    throw const ImportException(ImportProblem.damaged);
  }

  final markup = _asText(head)?.toLowerCase();
  if (markup == null) throw const ImportException(ImportProblem.unsupported);
  if (markup.trim().isEmpty && length <= head.length) {
    throw const ImportException(ImportProblem.noPages);
  }
  if (markup.contains('<fictionbook')) return FileKind.fb2;
  if (markup.contains('<fulfillmenttoken')) {
    // An ACSM is only a voucher for a locked book.
    throw const ImportException(ImportProblem.drm);
  }
  final beginning = markup.trimLeft();
  if (beginning.startsWith('<!doctype html') ||
      beginning.startsWith('<html') ||
      beginning.startsWith('<?xml') && beginning.contains('<html') ||
      const {'.html', '.htm', '.xhtml'}.contains(extension)) {
    return FileKind.html;
  }
  if (const {'.md', '.markdown', '.mdown'}.contains(extension)) {
    return FileKind.markdown;
  }
  return FileKind.text;
}

/// Whether the ZIP has the list of its files, which comes last: a download
/// that was cut short doesn't.
bool _hasZipEnd(String path) {
  final file = File(path).openSync();
  try {
    final length = file.lengthSync();
    final from = length > 66000 ? length - 66000 : 0;
    file.setPositionSync(from);
    final tail = file.readSync(length - from);
    for (var i = tail.length - 22; i >= 0; i--) {
      if (tail[i] == 0x50 &&
          tail[i + 1] == 0x4b &&
          tail[i + 2] == 5 &&
          tail[i + 3] == 6) {
        return true;
      }
    }
    return false;
  } finally {
    file.closeSync();
  }
}

FileKind _zipKind(String path) {
  final names = <String>{};
  var pictures = 0;
  final ArchiveReader reader;
  try {
    reader = ArchiveReader.open(path);
  } on ArchiveReadException catch (error) {
    throw ImportException.fromArchive(error);
  }
  try {
    while (names.length < 40000 && reader.moveNext()) {
      final entry = reader.current;
      if (!entry.isFile) continue;
      names.add(entry.name);
      if (isImportImage(entry.name)) pictures++;
    }
  } on ArchiveReadException {
    // Reading its pages says what is wrong.
    return FileKind.archive;
  } finally {
    reader.close();
  }
  if (names.contains('META-INF/container.xml')) return FileKind.epub;
  if (names.contains('word/document.xml')) return FileKind.docx;
  if (names.contains('content.xml') && names.contains('mimetype')) {
    if (!_isOdt(path)) {
      throw const ImportException(ImportProblem.unsupported);
    }
    return FileKind.odt;
  }
  // PowerPoint, Excel and XPS.
  if (names.contains('[Content_Types].xml')) {
    throw const ImportException(ImportProblem.unsupported);
  }
  if (pictures == 0 &&
      names.where((name) => name.toLowerCase().endsWith('.fb2')).length == 1) {
    return FileKind.fb2Zip;
  }
  return FileKind.archive;
}

/// Text, not one of OpenDocument's spreadsheets or slides.
bool _isOdt(String path) =>
    ZipBook.openSync(path).readText('mimetype', max: 256)?.trim() ==
    'application/vnd.oasis.opendocument.text';

/// A TAR from before they had a mark: its header adds up to the sum in it.
bool _isTar(Uint8List head) {
  if (head.length < 512) return false;
  final written = int.tryParse(
    latin1.decode(head.sublist(148, 156)).replaceAll(RegExp('[^0-7]'), ''),
    radix: 8,
  );
  var sum = 0;
  for (var i = 0; i < 512; i++) {
    sum += i >= 148 && i < 156 ? 32 : head[i];
  }
  return written == sum;
}

bool _isPicture(Uint8List head) {
  bool at(int offset, List<int> bytes) =>
      head.length >= offset + bytes.length &&
      [
        for (var i = 0; i < bytes.length; i++) head[offset + i] == bytes[i],
      ].every((same) => same);
  final box = head.length >= 12 && at(4, latin1.encode('ftyp'))
      ? latin1.decode(head.sublist(8, 12))
      : '';
  return at(0, const [0xff, 0xd8, 0xff]) ||
      at(0, const [0x89, 0x50, 0x4e, 0x47]) ||
      at(0, latin1.encode('GIF8')) ||
      at(0, latin1.encode('RIFF')) && at(8, latin1.encode('WEBP')) ||
      at(0, latin1.encode('BM')) && at(6, const [0, 0, 0, 0]) ||
      at(0, const [0x49, 0x49, 0x2a, 0]) ||
      at(0, const [0x4d, 0x4d, 0, 0x2a]) ||
      at(0, const [0xff, 0x0a]) ||
      at(0, const [0, 0, 0, 0x0c, 0x4a, 0x58, 0x4c, 0x20]) ||
      const {
        'avif',
        'avis',
        'heic',
        'heix',
        'hevc',
        'heim',
        'heis',
        'mif1',
        'msf1',
      }.contains(box);
}

/// The start of a text file, whatever its encoding, or null for data.
String? _asText(Uint8List head) {
  if (head.length >= 2) {
    final mark = head[0] << 8 | head[1];
    if (mark == 0xfffe || mark == 0xfeff) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < head.length; i += 2)
          mark == 0xfffe
              ? head[i] | head[i + 1] << 8
              : head[i] << 8 | head[i + 1],
      ]);
    }
  }
  for (final byte in head) {
    if (byte < 32 &&
        byte != 9 &&
        byte != 10 &&
        byte != 13 &&
        byte != 12 &&
        // ISO-2022-JP switches alphabets with it.
        byte != 27 &&
        // The end mark old DOS editors left.
        byte != 26) {
      return null;
    }
  }
  return utf8.decode(head, allowMalformed: true).replaceFirst('\ufeff', '');
}
