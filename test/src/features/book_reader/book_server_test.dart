import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/book_reader/data/book_server.dart';
import 'package:kuchie/src/features/local_collection/data/files/local_document.dart';
import 'package:path/path.dart' as p;

import '../local_collection/files/sample_files.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-book-server');
  });
  tearDown(() => root.delete(recursive: true));

  BookServer serving(DocumentKind kind, File file) => BookServer(
    document: LocalDocument(kind: kind, file: file),
    loadAsset: (name) => File('assets/book/$name').readAsBytes(),
  );

  Future<List<int>> get(BookServer server, String path) async =>
      (await server.answer(
        Uri.parse('kuchie-book://book.invalid/$path'),
      )).bytes;

  test('lists and unpacks an EPUB', () async {
    final server = serving(
      DocumentKind.epub,
      zip(p.join(root.path, 'a.epub'), {
        'OPS/bab 1.html': utf8.encode('<p>Halo</p>'),
        'OPS/besar.txt': Uint8List(400 * 1024),
      }),
    );
    final names =
        jsonDecode(utf8.decode(await get(server, 'book/names'))) as Map;
    expect(names, {'OPS/bab 1.html': 11, 'OPS/besar.txt': 400 * 1024});
    expect(
      utf8.decode(await get(server, 'book/entry/OPS/bab%201.html')),
      '<p>Halo</p>',
    );
    expect(await get(server, 'book/entry/OPS/besar.txt'), hasLength(409600));
    expect(await get(server, 'book/entry/none'), isEmpty);
  });

  test('reads a MOBI piece by piece', () async {
    final bytes = mobi();
    final file = File(p.join(root.path, 'a.mobi'))..writeAsBytesSync(bytes);
    final server = serving(DocumentKind.mobi, file);
    expect(await get(server, 'book/range/4-20'), bytes.sublist(4, 20));
    expect(
      await get(server, 'book/range/${bytes.length - 3}-99999999'),
      bytes.sublist(bytes.length - 3),
    );
    expect(await get(server, 'book/range/x-y'), isEmpty);
  });

  test('answers for a file that is damaged or gone', () async {
    final broken = File(p.join(root.path, 'b.epub'))..writeAsStringSync('no');
    final names = await get(serving(DocumentKind.epub, broken), 'book/names');
    expect(utf8.decode(names), '{}');
    final gone = File(p.join(root.path, 'gone.mobi'));
    expect(
      await get(serving(DocumentKind.mobi, gone), 'book/range/0-9'),
      isEmpty,
    );
  });

  test('gives out its own page and nothing else of the app', () async {
    final server = serving(DocumentKind.epub, File('none'));
    final page = await server.answer(
      Uri.parse('kuchie-book://book.invalid/index.html'),
    );
    expect(page.type, 'text/html');
    expect(page.bytes, isNotEmpty);
    for (final path in ['../icons/x.js', '%2e%2e/%2e%2e/pubspec.yaml', '']) {
      expect(await get(server, path), isEmpty, reason: path);
    }
  });

  test('every script the page needs is in the app', () {
    // Folders are not bundled with what is in them.
    final bundled = [
      for (final line in File('pubspec.yaml').readAsLinesSync())
        if (line.trim().startsWith('- assets/book/')) line.trim().substring(2),
    ];
    final imports = RegExp(
      r'''(?:from|import)\s*\(?\s*['"](\.{1,2}/[^'"]+)['"]''',
    );
    final sources = RegExp(r'src="([^"]+)"');
    final seen = <String>{};
    void visit(String path) {
      if (!seen.add(path)) return;
      expect(File(path).existsSync(), isTrue, reason: path);
      expect(bundled, contains('${p.dirname(path)}/'), reason: path);
      final text = File(path).readAsStringSync();
      final found = path.endsWith('.html') ? sources : imports;
      for (final match in found.allMatches(text)) {
        visit(p.normalize(p.join(p.dirname(path), match[1])));
      }
    }

    visit('assets/book/index.html');
    expect(seen, contains('assets/book/kuchie.js'));
    expect(seen, contains('assets/book/foliate/epub.js'));
    expect(seen, contains('assets/book/foliate/mobi.js'));
  });
}
