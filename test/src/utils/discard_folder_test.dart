import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/utils/discard_folder.dart';

void main() {
  late Directory root;
  late Directory temporary;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-discard-test');
    temporary = await Directory('${root.path}/tmp').create();
  });

  tearDown(() => root.delete(recursive: true));

  test('a discarded folder is gone at once and its name is free', () async {
    final folder = await Directory('${root.path}/pages').create();
    await File('${folder.path}/1.jpg').writeAsBytes([1]);
    await discardFolder(folder, temporary: temporary);
    expect(folder.existsSync(), isFalse);

    // What is saved next is not touched by the clean-up still running.
    await folder.create();
    final kept = await File('${folder.path}/2.jpg').writeAsBytes([2]);
    await clearDiscardedFolders(temporary: temporary);
    expect(kept.existsSync(), isTrue);
    expect(temporary.listSync(), isEmpty);
  });

  test('a missing folder is nothing to discard', () async {
    await discardFolder(
      Directory('${root.path}/missing'),
      temporary: temporary,
    );
  });

  test('a folder that cannot be moved is deleted in place', () async {
    final folder = await Directory('${root.path}/pages').create();
    await discardFolder(folder, temporary: Directory('${root.path}/nowhere'));
    expect(folder.existsSync(), isFalse);
  });

  test('only discarded folders are cleared after a restart', () async {
    final left = await Directory(
      '${temporary.path}/kuchie-discarded-1',
    ).create();
    final other = await Directory('${temporary.path}/kuchie-reader-1').create();
    await clearDiscardedFolders(temporary: temporary);
    expect(left.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });
}
