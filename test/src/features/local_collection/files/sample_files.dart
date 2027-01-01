import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as image;
import 'package:kuchie/src/features/local_collection/data/files/file_kind.dart';
import 'package:kuchie/src/features/local_collection/data/files/import_support.dart';
import 'package:path/path.dart' as p;

/// A one-pixel PNG whose bytes differ by [shade].
Uint8List picture(int shade) => image.encodePng(
  image.fill(
    image.Image(width: 1, height: 1),
    color: image.ColorRgb8(shade, 0, 0),
  ),
);

/// When every sample was made, so that the same contents make the same file.
final _made = DateTime.utc(2020).millisecondsSinceEpoch ~/ 1000;

File zip(String path, Map<String, List<int>> entries) {
  final contents = Archive();
  for (final MapEntry(:key, :value) in entries.entries) {
    contents.addFile(ArchiveFile.bytes(key, value)..lastModTime = _made);
  }
  return File(path)..writeAsBytesSync(ZipEncoder().encode(contents));
}

File tar(String path, Map<String, List<int>> entries) {
  final contents = Archive();
  for (final MapEntry(:key, :value) in entries.entries) {
    contents.addFile(ArchiveFile.bytes(key, value)..lastModTime = _made);
  }
  return File(path)..writeAsBytesSync(TarEncoder().encode(contents));
}

/// A RAR 5 archive with its files stored, as `rar a -m0` makes one.
/// [encrypted] marks every file as locked.
Uint8List rar(Map<String, List<int>> entries, {bool encrypted = false}) {
  // Seven bits at a time, the top bit set while more follow.
  List<int> number(int value) =>
      value < 0x80 ? [value] : [value & 0x7f | 0x80, ...number(value >> 7)];
  List<int> crc(List<int> bytes) => (ByteData(
    4,
  )..setUint32(0, getCrc32(bytes), Endian.little)).buffer.asUint8List();
  List<int> header(List<int> body) {
    final sized = [...number(body.length), ...body];
    return [...crc(sized), ...sized];
  }

  final output = BytesBuilder()
    ..add(const [0x52, 0x61, 0x72, 0x21, 0x1a, 7, 1, 0])
    ..add(header([1, 0, 0]));
  for (final MapEntry(:key, :value) in entries.entries) {
    final name = utf8.encode(key);
    // The record that says a file is encrypted: AES-256 with its salt.
    final extra = encrypted
        ? [49, 1, 0, 0, 15, for (var i = 0; i < 32 + 12 + 1; i++) i]
        : const <int>[];
    output
      ..add(
        header([
          2,
          2 | (encrypted ? 1 : 0),
          if (encrypted) ...number(extra.length),
          ...number(value.length),
          4, // the file's CRC follows
          ...number(value.length),
          ...number(0x1a4),
          ...crc(value),
          0, // stored
          1, // Unix
          ...number(name.length),
          ...name,
          ...extra,
        ]),
      )
      ..add(value);
  }
  output.add(header([5, 0, 0]));
  return output.takeBytes();
}

/// A 7z of b/10.png, b/2.png and b/1.png, each its [picture], and b/notes.txt.
/// Made with `bsdtar --format 7zip`, which not every machine has.
final Uint8List sevenZip = base64.decode(
  'N3q8ryccAAMM94/ZAQEAAAAAAAAiAAAAAAAAAFvaREIARJQFxHon9vfuiY5QkIizqtVQIJYzd/'
  'L5Gy/Sixp8YD8/O5mGScNRak3mDj1+HSoiN+ilanlzcSTqqRJTPUOlm1yiZtIKMUfDlI+WBHrW'
  '77HXsjUlFRaSIO84yP/8LcwAAACBMweuD9Ocyz1AwJDTQ8Th+ehR1Xf4DWb7tfxdB9N1iIpD0b'
  'a4bNrxS1FXEJRzaI4GhihsXNb24sXrbyG46+0qdn0nb+TVz8dAygP1Co3oQ/ezOiXFliS5WJzT'
  'C0ju23gYZhJU4s4q5gmVaHic0MYtLXhxW18AY4gHe/iT9jVHv0yD6q5PD1mJSVPFUlhFOk2BuB'
  'cTSn/0yd//VA4AABcGYQEJgKAABwsBAAEjAwEBBV0AAIAADIEHCgEFnS/0AAA=',
);

File epub(
  String path, {
  String title = 'A Book',
  Map<String, List<int>> extra = const {},
}) => zip(path, {
  'mimetype': utf8.encode('application/epub+zip'),
  'META-INF/container.xml': utf8.encode(
    '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
            '<rootfiles><rootfile full-path="OPS/a%20b.opf"/></rootfiles></container>'
        .replaceFirst('a%20b', 'package'),
  ),
  'OPS/package.opf': utf8.encode(
    '<package xmlns="http://www.idpf.org/2007/opf" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata>'
    '<dc:title>$title</dc:title><dc:creator>Ann Author</dc:creator>'
    '<dc:description>&lt;p&gt;About &amp;amp; more&lt;/p&gt;</dc:description>'
    '</metadata><manifest>'
    '<item id="c" href="my%20cover.png" media-type="image/png" '
    'properties="cover-image"/>'
    '<item id="t" href="text.xhtml" media-type="application/xhtml+xml"/>'
    '</manifest><spine><itemref idref="t"/></spine></package>',
  ),
  'OPS/my cover.png': picture(9),
  'OPS/text.xhtml': utf8.encode(
    '<html xmlns="http://www.w3.org/1999/xhtml"><body><p>Words</p></body>'
    '</html>',
  ),
  ...extra,
});

/// The header of a MOBI book, as much as importing reads.
Uint8List mobi({int encryption = 0, String title = 'Mobi Book'}) {
  final name = utf8.encode(title);
  final cover = picture(3);
  final author = utf8.encode('Mo Bi');
  final exth = BytesBuilder();
  void record(int type, List<int> value) => exth
    ..add(
      (ByteData(8)
            ..setUint32(0, type)
            ..setUint32(4, value.length + 8))
          .buffer
          .asUint8List(),
    )
    ..add(value);
  record(100, author);
  record(201, const [0, 0, 0, 0]);
  final records = exth.takeBytes();
  const length = 232;
  final nameAt = 16 + length + 12 + records.length;
  final first = ByteData(nameAt + name.length)
    ..setUint16(0, 1)
    ..setUint16(12, encryption)
    ..setUint32(16, 0x4d4f4249)
    ..setUint32(20, length)
    ..setUint32(28, 65001)
    ..setUint32(84, nameAt)
    ..setUint32(88, name.length)
    ..setUint32(108, 1)
    ..setUint32(128, 0x40)
    ..setUint32(16 + length, 0x45585448)
    ..setUint32(20 + length, 12 + records.length)
    ..setUint32(24 + length, 2);
  final header = first.buffer.asUint8List()
    ..setAll(28 + length, records)
    ..setAll(nameAt, name);
  final table = ByteData(78 + 16);
  table.buffer.asUint8List().setAll(60, latin1.encode('BOOKMOBI'));
  table
    ..setUint16(76, 2)
    ..setUint32(78, 94)
    ..setUint32(86, 94 + header.length);
  return Uint8List.fromList([
    ...table.buffer.asUint8List(),
    ...header,
    ...cover,
  ]);
}

File docx(String path, {String body = ''}) => zip(path, {
  '[Content_Types].xml': utf8.encode('<Types/>'),
  'word/document.xml': utf8.encode(
    '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a"><w:body>'
    '<w:p><w:pPr><w:pStyle w:val="H1"/></w:pPr><w:r><w:t>One</w:t></w:r></w:p>'
    '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Bold &lt;b&gt;</w:t></w:r>'
    '<w:r><w:footnoteReference w:id="2"/></w:r></w:p>'
    '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="7"/></w:numPr>'
    '</w:pPr><w:r><w:t>first</w:t></w:r></w:p>'
    '<w:p><w:pPr><w:numPr><w:ilvl w:val="1"/><w:numId w:val="7"/></w:numPr>'
    '</w:pPr><w:r><w:t>inner</w:t></w:r></w:p>'
    '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>cell</w:t></w:r></w:p></w:tc></w:tr>'
    '</w:tbl>'
    '<w:p><w:r><w:drawing><a:blip r:embed="rId1"/></w:drawing></w:r></w:p>'
    '$body</w:body></w:document>',
  ),
  'word/styles.xml': utf8.encode(
    '<w:styles xmlns:w="w"><w:style w:styleId="H1">'
    '<w:name w:val="heading 1"/></w:style></w:styles>',
  ),
  'word/numbering.xml': utf8.encode(
    '<w:numbering xmlns:w="w"><w:abstractNum w:abstractNumId="0">'
    '<w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl>'
    '<w:lvl w:ilvl="1"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum>'
    '<w:num w:numId="7"><w:abstractNumId w:val="0"/></w:num></w:numbering>',
  ),
  'word/footnotes.xml': utf8.encode(
    '<w:footnotes xmlns:w="w"><w:footnote w:id="2"><w:p><w:r>'
    '<w:t>The note</w:t></w:r></w:p></w:footnote></w:footnotes>',
  ),
  'word/_rels/document.xml.rels': utf8.encode(
    '<Relationships><Relationship Id="rId1" Target="media/i.png"/>'
    '</Relationships>',
  ),
  'word/media/i.png': picture(4),
  'docProps/core.xml': utf8.encode(
    '<c xmlns:dc="dc"><dc:title>Doc Title</dc:title>'
    '<dc:creator>Doc Author</dc:creator></c>',
  ),
});

File odt(String path) => zip(path, {
  'mimetype': utf8.encode('application/vnd.oasis.opendocument.text'),
  'content.xml': utf8.encode(
    '<office:document-content xmlns:office="o" xmlns:text="t" '
    'xmlns:style="s" xmlns:fo="f" xmlns:draw="d" xmlns:xlink="x" '
    'xmlns:table="tb"><office:automatic-styles>'
    '<style:style style:name="T1"><style:text-properties '
    'fo:font-weight="bold"/></style:style></office:automatic-styles>'
    '<office:body><office:text>'
    '<text:h text:outline-level="1">Start</text:h>'
    '<text:p>Plain <text:span text:style-name="T1">strong</text:span></text:p>'
    '<text:list><text:list-item><text:p>item</text:p></text:list-item>'
    '</text:list>'
    '<table:table><table:table-row><table:table-cell><text:p>cell</text:p>'
    '</table:table-cell></table:table-row></table:table>'
    '<text:p><draw:frame><draw:image xlink:href="Pictures/a.png"/>'
    '</draw:frame></text:p>'
    '</office:text></office:body></office:document-content>',
  ),
  'styles.xml': utf8.encode('<s/>'),
  'Pictures/a.png': picture(5),
});

const rtf =
    r'{\rtf1\ansi\ansicpg1251{\fonttbl{\f0\fcharset204 Arial;}}'
    r'{\stylesheet{\s1 heading 1;}}{\info{\title The RTF}{\author R. T. Eff}}'
    r"\pard\s1 Top\par\pard\f0 \b \'cf\'f0\'e8\b0  \u26085 ?\{ok\}"
    r'{\footnote below}\par'
    r'\trowd\pard\intbl a\cell b\cell\row\pard end\par}';

String fb2() =>
    '<?xml version="1.0" encoding="windows-1251"?>'
    '<FictionBook xmlns:l="x"><description><title-info>'
    '<author><first-name>Лев</first-name><last-name>Толстой</last-name>'
    '</author><book-title>Книга</book-title><lang>ru</lang>'
    '<annotation><p>О книге</p></annotation>'
    '<coverpage><image l:href="#c.png"/></coverpage></title-info>'
    '</description><body><section id="s1"><title><p>Глава</p><p>1</p></title>'
    '<p>Текст <emphasis>курсив</emphasis><a l:href="#n1" type="note">1</a></p>'
    '<image l:href="#c.png"/></section></body>'
    '<body name="notes"><section id="n1"><p>Сноска</p></section></body>'
    '<binary id="c.png" content-type="image/png">${base64.encode(picture(6))}'
    '</binary></FictionBook>';

/// Stands in for the system: PDFs are text files that say how many pages
/// they have, and iconv knows the encodings.
class FakeSupport extends ImportSupport {
  FakeSupport({this.unshown = const {}});

  /// Extensions this "device" can't show.
  final Set<String> unshown;
  final passwords = <String, String>{};
  final drawn = <int>[];

  @override
  Future<int> pdfPageCount(File pdf, {String? password}) async {
    final text = latin1.decode(await pdf.readAsBytes());
    if (text.contains('broken')) {
      throw const ImportException(ImportProblem.damaged);
    }
    if (text.contains('/Encrypt') && password != 'open') {
      throw const ImportException(ImportProblem.password);
    }
    return int.parse(RegExp(r'/Count (\d+)').firstMatch(text)!.group(1)!);
  }

  @override
  Future<void> drawPdfPage(
    File pdf,
    int page,
    File target, {
    required int maxWidth,
    String? password,
  }) async {
    drawn.add(page);
    await target.parent.create(recursive: true);
    await target.writeAsBytes(picture(page));
  }

  @override
  Future<bool> canShow(File picture) async =>
      !unshown.contains(p.extension(picture.path));

  @override
  Future<void> rememberPassword(String chapterId, String password) async =>
      passwords[chapterId] = password;

  @override
  Future<String?> decode(Uint8List bytes, String charset) async {
    final process = await Process.start('iconv', [
      '-f',
      charset,
      '-t',
      'utf-8',
    ]);
    process.stdin.add(bytes);
    final text = process.stdout.transform(utf8.decoder).join();
    unawaited(process.stderr.drain<void>());
    try {
      await process.stdin.close();
    } on IOException {
      // iconv stops at the first character it can't read.
    }
    final decoded = await text;
    return await process.exitCode == 0 ? decoded : null;
  }
}
