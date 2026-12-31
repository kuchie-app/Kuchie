// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'book_details.dart';

const _escape = HtmlEscape(HtmlEscapeMode.attribute);

/// [text] as it is written inside HTML.
String escapeHtml(String text) => _escape.convert(text);

/// Writes the EPUB a converted document becomes. Text goes into parts of
/// about [_partLength], so a weak device lays out a little at a time.
class EpubBuilder {
  EpubBuilder(String target)
    : _output = OutputFileStream(target),
      _zip = ZipEncoder() {
    _zip.startEncode(_output);
    _add('mimetype', utf8.encode('application/epub+zip'), packed: false);
  }

  static const _partLength = 80 * 1024;

  final OutputFileStream _output;
  final ZipEncoder _zip;
  final _parts = <String>[];
  final _part = StringBuffer();
  final _contents = <({int level, String title, String href})>[];
  final _pictures = <({String id, String name, String type})>[];
  final _anchors = <String, int>{};
  int _headings = 0;

  /// Keeps everything in one part, for text whose blocks aren't whole.
  bool undivided = false;

  /// Whether anything was written yet.
  bool get isEmpty => _parts.isEmpty && _part.isEmpty;

  String _partName(int index) => 'part${index + 1}.html';

  /// Writes a heading and lists it in the contents. A chapter's heading
  /// starts a new part. [html] is escaped already, [title] is plain text.
  void heading(int level, String html, {required String title}) {
    if (level <= 2 && _part.length > 2000 && !undivided) _endPart();
    final id = 'kuchie-h${++_headings}';
    _part.writeln('<h$level id="$id">$html</h$level>');
    final name = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isNotEmpty) {
      _contents.add((
        level: level,
        title: name.length > 200 ? '${name.substring(0, 200)}…' : name,
        href: '${_partName(_parts.length)}#$id',
      ));
    }
  }

  /// Writes a paragraph, list, table or other whole block of HTML.
  void block(String html) {
    if (_part.length > _partLength && !undivided) _endPart();
    _part.writeln(html);
  }

  /// Notes that the id [anchor] is in the part being written, for
  /// [linkTo].
  void anchor(String anchor) => _anchors[anchor] = _parts.length;

  /// An address for the place [anchor], which may come later in the text.
  static String linkTo(String anchor) =>
      'kuchie-ref:${Uri.encodeComponent(anchor)}';

  /// Adds a picture and returns its address, or null when it isn't one a
  /// browser shows.
  String? picture(Uint8List bytes) {
    final (extension, type) = switch (bytes) {
      [0xff, 0xd8, ...] => ('jpg', 'image/jpeg'),
      [0x89, 0x50, 0x4e, 0x47, ...] => ('png', 'image/png'),
      [0x47, 0x49, 0x46, ...] => ('gif', 'image/gif'),
      [0x52, 0x49, 0x46, 0x46, ...] => ('webp', 'image/webp'),
      [0x42, 0x4d, ...] => ('bmp', 'image/bmp'),
      _ => ('', ''),
    };
    if (extension.isEmpty) return null;
    final id = 'picture${_pictures.length + 1}';
    final name = 'pictures/$id.$extension';
    _pictures.add((id: id, name: name, type: type));
    // Already compressed.
    _add('book/$name', bytes, packed: false);
    return name;
  }

  void _endPart() {
    if (_part.isEmpty) return;
    _parts.add(_part.toString());
    _part.clear();
  }

  void finish(BookDetails details, {required String name, String? language}) {
    _endPart();
    if (_parts.isEmpty) _parts.add('<p></p>');
    for (final (index, body) in _parts.indexed) {
      final linked = body.replaceAllMapped(
        RegExp(r'kuchie-ref:([A-Za-z0-9%_.!~*()-]+)'),
        (match) {
          final anchor = Uri.decodeComponent(match.group(1)!);
          final part = _anchors[anchor];
          return part == null
              ? '#'
              : '${_partName(part)}#${escapeHtml(anchor)}';
        },
      );
      _add('book/${_partName(index)}', utf8.encode(_page(linked, language)));
    }
    final title = escapeHtml(details.title ?? name);
    _add(
      'book/contents.xhtml',
      utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<html xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:epub="http://www.idpf.org/2007/ops"><head><title>$title'
        '</title></head><body><nav epub:type="toc">${_contentsList()}</nav>'
        '</body></html>',
      ),
    );
    _add('book/package.opf', utf8.encode(_package(details, title, language)));
    _add(
      'META-INF/container.xml',
      utf8.encode(
        '<?xml version="1.0"?><container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
        '<rootfile full-path="book/package.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles>'
        '</container>',
      ),
    );
    _zip.endEncode();
    _output.closeSync();
  }

  /// Closes the file of a conversion that failed.
  void abandon() => _output.closeSync();

  String _page(String body, String? language) =>
      '<!DOCTYPE html><html${language == null ? '' : ' lang="${escapeHtml(language)}"'}>'
      '<head><meta charset="utf-8"><title></title></head>'
      '<body>\n$body</body></html>';

  String _contentsList() {
    final items = _contents.isEmpty
        ? [(level: 1, title: '1', href: _partName(0))]
        : _contents;
    final output = StringBuffer();
    final open = <int>[];
    for (final item in items) {
      while (open.isNotEmpty && item.level < open.last) {
        output.write('</li></ol>');
        open.removeLast();
      }
      if (open.isEmpty || item.level > open.last) {
        output.write('<ol>');
        open.add(item.level);
      } else {
        output.write('</li>');
      }
      output.write('<li><a href="${item.href}">${escapeHtml(item.title)}</a>');
    }
    for (var i = 0; i < open.length; i++) {
      output.write('</li></ol>');
    }
    return output.toString();
  }

  String _package(BookDetails details, String title, String? language) =>
      '<?xml version="1.0" encoding="utf-8"?>\n'
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
      'unique-identifier="id"><metadata '
      'xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:identifier id="id">kuchie</dc:identifier>'
      '<dc:title>$title</dc:title>'
      '<dc:language>${escapeHtml(language ?? 'und')}</dc:language>'
      '${details.author == null ? '' : '<dc:creator>${escapeHtml(details.author!)}</dc:creator>'}'
      '</metadata><manifest>'
      '<item id="contents" href="contents.xhtml" '
      'media-type="application/xhtml+xml" properties="nav"/>'
      '${[for (final (index, _) in _parts.indexed) '<item id="part$index" href="${_partName(index)}" media-type="text/html"/>'].join()}'
      '${[for (final picture in _pictures) '<item id="${picture.id}" href="${picture.name}" media-type="${picture.type}"/>'].join()}'
      '</manifest><spine>'
      '${[for (final (index, _) in _parts.indexed) '<itemref idref="part$index"/>'].join()}'
      '</spine></package>';

  void _add(String name, List<int> bytes, {bool packed = true}) {
    final file = ArchiveFile.bytes(name, bytes);
    if (!packed) file.compression = CompressionType.none;
    _zip.add(file);
  }
}
