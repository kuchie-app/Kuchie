import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/utils/picked_copies.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-copies-test');
  });

  tearDown(() => root.delete(recursive: true));

  Future<File> put(String path) async {
    final file = File(p.join(root.path, path));
    await file.parent.create(recursive: true);
    return file.writeAsBytes([1]);
  }

  test('copies of an import go, files and folders alike', () async {
    final file = await put('app.kuchie.reader-Inbox/Lantern.cbz');
    final page = await put('app.kuchie.reader-Inbox/Ferry/1.jpg');
    final android = await put('file_picker/1767200000/Lantern.pdf');
    await discardPickedCopies([
      file.path,
      page.parent.path,
      android.path,
      p.join(root.path, 'app.kuchie.reader-Inbox', 'moved.pdf'),
    ]);
    expect(file.existsSync(), isFalse);
    expect(page.parent.existsSync(), isFalse);
    expect(android.existsSync(), isFalse);
  });

  test('what is not a copy of ours stays', () async {
    final own = await put('Comics/Lantern.cbz');
    // Android reads a picked folder where it is, whatever its name.
    final outside = await Directory(
      p.join(Directory.current.path, '.dart_tool', 'opened', 'copies-test'),
    ).create(recursive: true);
    addTearDown(() => outside.parent.delete(recursive: true));
    final page = await File(p.join(outside.path, '1.jpg')).writeAsBytes([1]);
    await discardPickedCopies([own.path, own.parent.path, outside.path]);
    expect(own.existsSync(), isTrue);
    expect(page.existsSync(), isTrue);
  });

  test('copies an earlier run left go, new ones and the rest stay', () async {
    final copies = [
      await put('app.kuchie.reader-Inbox/Lantern.cbz'),
      await put('opened/6D1F/0/Ferry.epub'),
      await put('file_picker/1767200000/Lantern.pdf'),
      await put('0F3A1B2C-1111-2222-3333-444455556666/extension.apk'),
    ];
    final others = [
      await put('kuchie-reader-1/0.image'),
      await put('WebKit/data'),
    ];
    // The date of the original says nothing about when the copy was made.
    await copies.first.setLastModified(DateTime(2020));

    await discardLeftCopies(temporary: root);
    expect(copies.every((copy) => copy.existsSync()), isTrue);

    await discardLeftCopies(
      temporary: root,
      now: DateTime.now().add(const Duration(hours: 2)),
    );
    expect(copies.any((copy) => copy.existsSync()), isFalse);
    expect(others.every((other) => other.existsSync()), isTrue);
  });
}
