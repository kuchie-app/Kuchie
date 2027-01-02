import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/files/drawn_pages.dart';
import 'package:kuchie/src/features/local_collection/data/files/local_document.dart';
import 'package:path/path.dart' as p;

import 'sample_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('draws a page once and drops those far behind', () async {
    final root = await Directory.systemTemp.createTemp('kuchie-drawn-test');
    addTearDown(() => root.delete(recursive: true));
    final other = Directory(p.join(root.path, 'other'))..createSync();
    final support = FakeSupport();
    final pages = [
      for (var i = 0; i < 100; i++) File(p.join(root.path, 'pdf', '$i.jpg')),
    ];
    final drawn = DrawnPages(
      document: LocalDocument(
        kind: DocumentKind.pdf,
        file: File(p.join(root.path, 'book.pdf')),
      ),
      pages: pages,
      support: support,
      password: () async => null,
    );
    Future<File> prepare(int page) => drawn.prepare(pages[page].uri.toString());

    await Future.wait([prepare(0), prepare(0), prepare(1)]);
    expect(support.drawn, unorderedEquals([0, 1]));
    expect(pages[0].existsSync(), isTrue);
    await prepare(0);
    expect(support.drawn, unorderedEquals([0, 1]));

    await prepare(90);
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(pages[0].existsSync(), isFalse);
    expect(pages[90].existsSync(), isTrue);
    expect(other.existsSync(), isFalse, reason: 'pages of a closed PDF');
    await prepare(0);
    expect(pages[0].existsSync(), isTrue);
    drawn.close();
  });
}
