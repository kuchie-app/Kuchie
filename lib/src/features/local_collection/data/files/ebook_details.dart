// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'book_details.dart';
import 'file_kind.dart';
import 'zip_book.dart';

/// What an ebook says about itself, and its cover picture.
typedef EbookInfo = ({BookDetails details, Uint8List? cover});

/// The font scrambling EPUB defines. It hides fonts, not the book.
const _fontScrambling = {
  'http://www.idpf.org/2008/embedding',
  'http://ns.adobe.com/pdf/enc#RC',
};

/// Reads an EPUB's package file. Throws when the book is locked with DRM or
/// has no text to read. Blocks, so it runs off the UI isolate.
EbookInfo readEpubInfo(String path) {
  final book = ZipBook.openSync(path);
  if (book.contains('META-INF/rights.xml') ||
      book.contains('META-INF/sinf.xml') ||
      book.contains('META-INF/license.lcpl')) {
    throw const ImportException(ImportProblem.drm);
  }
  for (final method
      in book
              .readXml('META-INF/encryption.xml')
              ?.descendantElements
              .where((e) => e.name.local == 'EncryptionMethod') ??
          const <XmlElement>[]) {
    if (!_fontScrambling.contains(method.getAttribute('Algorithm'))) {
      throw const ImportException(ImportProblem.drm);
    }
  }

  final packagePath = book
      .readXml('META-INF/container.xml')
      ?.descendantElements
      .where((e) => e.name.local == 'rootfile')
      .firstOrNull
      ?.getAttribute('full-path');
  final package = packagePath == null ? null : book.readXml(packagePath);
  if (packagePath == null || package == null) {
    throw const ImportException(ImportProblem.damaged);
  }
  Iterable<XmlElement> all(String name) =>
      package.descendantElements.where((e) => e.name.local == name);
  if (all('itemref').isEmpty) {
    throw const ImportException(ImportProblem.damaged);
  }
  String? text(String name) {
    final values = [
      for (final element in all(name))
        if (element.innerText.trim() case final value when value.isNotEmpty)
          value,
    ];
    return values.firstOrNull;
  }

  final items = all('item').toList();
  final coverId = all('meta')
      .where((e) => e.getAttribute('name') == 'cover')
      .firstOrNull
      ?.getAttribute('content');
  bool isPicture(XmlElement item) =>
      item.getAttribute('media-type')?.startsWith('image/') ?? false;
  final cover =
      items
          .where(
            (item) =>
                item
                    .getAttribute('properties')
                    ?.split(' ')
                    .contains('cover-image') ??
                false,
          )
          .firstOrNull ??
      items
          .where(
            (item) =>
                isPicture(item) &&
                (item.getAttribute('id') == coverId ||
                    item.getAttribute('href') == coverId),
          )
          .firstOrNull ??
      items
          .where(
            (item) =>
                isPicture(item) &&
                '${item.getAttribute('id')} ${item.getAttribute('href')}'
                    .toLowerCase()
                    .contains('cover'),
          )
          .firstOrNull;
  final href = cover?.getAttribute('href');
  return (
    details: BookDetails(
      title: text('title'),
      author: _people(all('creator').map((e) => e.innerText)),
      description: switch (text('description')) {
        final value? => plainText(value),
        null => null,
      },
    ),
    cover: href == null
        ? null
        : book.read(resolveHref(packagePath, href), max: 32 * 1024 * 1024),
  );
}

/// Where [href], written in the entry [from], points inside the book.
String resolveHref(String from, String href) {
  final path = href.split('#').first;
  String decoded;
  try {
    decoded = Uri.decodeComponent(path);
  } on ArgumentError {
    decoded = path;
  }
  if (decoded.startsWith('/')) return decoded.substring(1);
  return p.posix.normalize(p.posix.join(p.posix.dirname(from), decoded));
}

String? _people(Iterable<String> names) {
  final all = {
    for (final name in names)
      if (name.trim() case final value when value.isNotEmpty) value,
  };
  return all.isEmpty ? null : all.join(', ');
}

/// Book descriptions are often a piece of HTML.
String plainText(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>', caseSensitive: false), '\n')
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// Reads the header of a MOBI, PRC, AZW or AZW3. Throws when the book is
/// locked with DRM. Blocks, so it runs off the UI isolate.
EbookInfo readMobiInfo(String path) {
  const damaged = ImportException(ImportProblem.damaged);
  final file = File(path).openSync();
  try {
    final length = file.lengthSync();
    final head = ByteData.sublistView(file.readSync(78));
    if (head.lengthInBytes < 78) throw damaged;
    final count = head.getUint16(76);
    final table = ByteData.sublistView(file.readSync(count * 8));
    if (count == 0 || table.lengthInBytes < count * 8) throw damaged;
    int start(int record) =>
        record < count ? table.getUint32(record * 8) : length;
    Uint8List record(int index, {int max = 32 * 1024 * 1024}) {
      final from = start(index);
      final size = start(index + 1) - from;
      if (index >= count || size <= 0 || size > max || from + size > length) {
        throw damaged;
      }
      file.setPositionSync(from);
      return file.readSync(size);
    }

    final bytes = record(0);
    final header = ByteData.sublistView(bytes);
    if (bytes.length < 132 || latin1.decode(bytes.sublist(16, 20)) != 'MOBI') {
      throw const ImportException(ImportProblem.unsupported);
    }
    if (header.getUint16(12) != 0) {
      throw const ImportException(ImportProblem.drm);
    }
    final unicode = header.getUint32(28) == 65001;
    String decode(List<int> value) =>
        (unicode
                ? utf8.decode(value, allowMalformed: true)
                : latin1.decode(value))
            .trim();

    final nameAt = header.getUint32(84);
    final nameLength = header.getUint32(88);
    String? title = nameAt + nameLength <= bytes.length
        ? decode(bytes.sublist(nameAt, nameAt + nameLength))
        : null;
    final authors = <String>[];
    String? description;
    int? coverIndex;
    int? thumbnailIndex;
    final exth = 16 + header.getUint32(20);
    if (header.getUint32(128) & 0x40 != 0 && exth + 12 <= bytes.length) {
      var at = exth + 12;
      for (var left = header.getUint32(exth + 8); left > 0; left--) {
        if (at + 8 > bytes.length) break;
        final type = header.getUint32(at);
        final size = header.getUint32(at + 4);
        if (size < 8 || at + size > bytes.length) break;
        final value = bytes.sublist(at + 8, at + size);
        switch (type) {
          case 100:
            authors.add(decode(value));
          case 103:
            description = plainText(decode(value));
          case 201 when size == 12:
            coverIndex = header.getUint32(at + 8);
          case 202 when size == 12:
            thumbnailIndex = header.getUint32(at + 8);
          case 503:
            title = decode(value);
        }
        at += size;
      }
    }
    Uint8List? cover;
    final firstPicture = header.getUint32(108);
    for (final index in [coverIndex, thumbnailIndex].nonNulls) {
      if (index == 0xffffffff || firstPicture == 0xffffffff) continue;
      try {
        cover = record(firstPicture + index);
        break;
      } on ImportException {
        // A wrong number in the header; the book still opens.
      }
    }
    return (
      details: BookDetails(
        title: title == null || title.isEmpty ? null : title,
        author: _people(authors),
        description: description,
      ),
      cover: cover,
    );
  } on RangeError {
    throw damaged;
  } finally {
    file.closeSync();
  }
}
