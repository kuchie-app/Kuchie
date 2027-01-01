// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:path/path.dart' as p;
import 'package:pointycastle/digests/sha256.dart';

import '../local_catalog.dart' show looksLikeImage;
import '../local_cover_thumbnail.dart';
import 'book_converter.dart';
import 'book_details.dart';
import 'ebook_details.dart';
import 'file_kind.dart';
import 'file_staging.dart';
import 'import_support.dart';
import 'local_document.dart';
import 'text_encoding.dart';

/// A chapter ready to publish, its files in the staging folder.
typedef StagedItem = ({
  List<String> pages,
  LocalDocument? document,
  BookDetails? details,
  String fingerprint,

  /// What opened a locked PDF.
  String? password,
});

/// Asks for the password of the PDF [name]; null when the reader gives up.
/// [wrong] after one that didn't open it.
typedef AskPassword = Future<String?> Function(String name, bool wrong);

/// Pictures only some systems decode.
const _systemPictures = {'.avif', '.heic', '.heif', '.jxl', '.tif', '.tiff'};

/// Writes [item] into the empty folder [staging]. The heavy parts run in
/// another isolate. Throws an [ImportException] when it can't be read.
Future<StagedItem> stageItem(
  ImportItem item,
  Directory staging, {
  required bool move,
  ImportSupport? support,
  AskPassword? askPassword,
}) async {
  final source = item.paths.first;
  final kind = item.paths.length > 1 || isImportImage(p.basename(source))
      ? FileKind.image
      : await _inBackground(detectFileKind, source);
  switch (kind) {
    case FileKind.archive || FileKind.image:
      return _stageComic(item, staging, kind, support);
    case FileKind.pdf:
      return _stagePdf(source, item.name, staging, move, support, askPassword);
    case FileKind.epub || FileKind.mobi:
      final epub = kind == FileKind.epub;
      final info = await _inBackground(
        epub ? readEpubInfo : readMobiInfo,
        source,
      );
      final file = File(p.join(staging.path, epub ? 'book.epub' : 'book.mobi'));
      final fingerprint = await _moveDocument(source, file.path, move);
      return (
        pages: const <String>[],
        document: LocalDocument(
          kind: epub ? DocumentKind.epub : DocumentKind.mobi,
          file: file,
          cover: await _stageCover(info.cover, staging),
        ),
        details: info.details,
        fingerprint: fingerprint,
        password: null,
      );
    case _:
      return _stageConverted(source, item.name, staging, kind, support);
  }
}

Future<R> _inBackground<A, R>(R Function(A) work, A argument) =>
    Isolate.run(() => work(argument));

Future<StagedItem> _stageComic(
  ImportItem item,
  Directory staging,
  FileKind kind,
  ImportSupport? support,
) async {
  final (:pages, :details, :fingerprint) = await _stagePages(
    item.paths,
    staging.path,
    archive: kind == FileKind.archive,
  );
  var names = pages;
  final doubtful = names
      .where((name) => _systemPictures.contains(p.extension(name)))
      .firstOrNull;
  if (doubtful != null &&
      support != null &&
      !await support.canShow(File(p.join(staging.path, doubtful)))) {
    if (!p.extension(doubtful).startsWith('.tif')) {
      throw const ImportException(ImportProblem.device);
    }
    names = await _convertTiffs(staging.path, names);
  }
  return (
    pages: names,
    document: null,
    details: details,
    fingerprint: fingerprint,
    password: null,
  );
}

Future<({List<String> pages, BookDetails? details, String fingerprint})>
_stagePages(List<String> paths, String staging, {required bool archive}) =>
    Isolate.run(() async {
      final staged = archive
          ? stageArchive(paths.single, staging)
          : stagePictures(paths, staging);
      return (
        pages: staged.names,
        details: staged.details,
        fingerprint: await fingerprintPages(Directory(staging), staged.names),
      );
    });

/// Android shows no TIFF, so its pages become JPEGs there.
Future<List<String>> _convertTiffs(String staging, List<String> names) =>
    Isolate.run(() {
      final converted = <String>[];
      for (final name in names) {
        if (!p.extension(name).startsWith('.tif')) {
          converted.add(name);
          continue;
        }
        final file = File(p.join(staging, name));
        final image.Image? picture;
        try {
          picture = image.decodeTiff(file.readAsBytesSync());
        } on Object {
          throw const ImportException(ImportProblem.device);
        }
        if (picture == null) throw const ImportException(ImportProblem.device);
        final jpeg = '${p.basenameWithoutExtension(name)}.jpg';
        File(
          p.join(staging, jpeg),
        ).writeAsBytesSync(image.encodeJpg(picture, quality: 92));
        file.deleteSync();
        converted.add(jpeg);
      }
      return converted;
    });

Future<StagedItem> _stagePdf(
  String source,
  String name,
  Directory staging,
  bool move,
  ImportSupport? support,
  AskPassword? askPassword,
) async {
  if (support == null) throw const ImportException(ImportProblem.unsupported);
  String? password;
  int count;
  while (true) {
    try {
      count = await support.pdfPageCount(File(source), password: password);
      break;
    } on ImportException catch (error) {
      if (error.problem != ImportProblem.password || askPassword == null) {
        rethrow;
      }
      final answer = await askPassword(name, password != null);
      if (answer == null) rethrow;
      password = answer;
    }
  }
  if (count < 1) throw const ImportException(ImportProblem.noPages);
  if (count > maxImportPages) {
    throw const ImportException(ImportProblem.tooLarge);
  }
  final file = File(p.join(staging.path, 'book.pdf'));
  final fingerprint = await _moveDocument(source, file.path, move);
  final cover = File(p.join(staging.path, 'cover.jpg'));
  await support.drawPdfPage(
    file,
    0,
    cover,
    maxWidth: keptCoverMaxPixels,
    password: password,
  );
  return (
    pages: [for (var i = 0; i < count; i++) importPageName(i, '.jpg')],
    document: LocalDocument(kind: DocumentKind.pdf, file: file, cover: cover),
    details: null,
    fingerprint: fingerprint,
    password: password,
  );
}

/// Word, OpenDocument, RTF, FB2 and text files become an EPUB, so opening
/// one later is as quick as any other book.
Future<StagedItem> _stageConverted(
  String source,
  String name,
  Directory staging,
  FileKind kind,
  ImportSupport? support,
) async {
  final file = File(p.join(staging.path, 'book.epub'));
  String? text;
  if (kind.needsText) {
    if (await File(source).length() > maxTextBytes) {
      throw const ImportException(ImportProblem.tooLarge);
    }
    text = await decodeTextFile(
      kind == FileKind.fb2Zip
          ? await _inBackground(readZippedFb2, source)
          : await File(source).readAsBytes(),
      support ?? const _NoDecoder(),
    );
  }
  final (:info, :fingerprint) = await _convert(
    source,
    file.path,
    kind,
    name,
    text,
  );
  return (
    pages: const <String>[],
    document: LocalDocument(
      kind: DocumentKind.epub,
      file: file,
      cover: await _stageCover(info.cover, staging),
    ),
    details: info.details,
    fingerprint: fingerprint,
    password: null,
  );
}

Future<({EbookInfo info, String fingerprint})> _convert(
  String source,
  String target,
  FileKind kind,
  String name,
  String? text,
) => Isolate.run(
  () => (
    info: convertToEpub(
      kind,
      source: source,
      target: target,
      name: name,
      text: text,
    ),
    fingerprint: fingerprintFile(File(source)),
  ),
);

Future<File?> _stageCover(Uint8List? bytes, Directory staging) async {
  if (bytes == null || !looksLikeImage(bytes)) return null;
  final file = File(p.join(staging.path, 'cover.img'));
  await file.writeAsBytes(bytes);
  await shrinkCoverFile(file);
  return file;
}

Future<String> _moveDocument(String source, String target, bool move) =>
    Isolate.run(() {
      stageDocument(source, target, move: move);
      return fingerprintFile(File(target));
    });

/// Tells a chapter's pages from any other's, on every device: a backup
/// finds an imported chapter again by it.
Future<String> fingerprintPages(Directory folder, List<String> pages) async {
  final digest = SHA256Digest();
  for (final name in pages) {
    final file = File(p.join(folder.path, name));
    final length = ByteData(8)..setUint64(0, await file.length());
    digest.update(length.buffer.asUint8List(), 0, 8);
    await for (final chunk in file.openRead()) {
      final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      digest.update(bytes, 0, bytes.length);
    }
  }
  return _finish(digest);
}

/// The same for a document: its size and sixteen pieces of it, as hashing
/// all of a large PDF takes an old phone half a minute.
String fingerprintFile(File file) {
  const piece = 64 * 1024;
  final digest = SHA256Digest();
  final input = file.openSync();
  try {
    final size = input.lengthSync();
    final length = ByteData(8)..setUint64(0, size);
    digest.update(length.buffer.asUint8List(), 0, 8);
    final last = size - piece;
    for (var i = 0; i < 16; i++) {
      final at = last <= 0 ? i * piece : last * i ~/ 15;
      if (at >= size) break;
      input.setPositionSync(at);
      final bytes = input.readSync(piece);
      digest.update(bytes, 0, bytes.length);
    }
  } finally {
    input.closeSync();
  }
  return _finish(digest);
}

String _finish(SHA256Digest digest) {
  final output = Uint8List(digest.digestSize);
  digest.doFinal(output, 0);
  return output.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

class _NoDecoder implements TextDecoder {
  const _NoDecoder();

  @override
  Future<String?> decode(Uint8List bytes, String charset) async => null;
}
