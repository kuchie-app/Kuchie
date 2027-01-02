// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/sync/data/sync_journal.dart';
import 'package:kuchie/src/features/sync/domain/sync_records.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory workspace;
  late LocalCatalog catalog;

  LocalCatalog open(String name) =>
      LocalCatalog(Directory(p.join(workspace.path, name)))
        ..journalEnabled = true;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-bookmarks');
    catalog = open('catalog');
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  test('pages come and go, and the chapter with them', () async {
    expect(await catalog.changeBookmarks('s', 'c', add: {11}), {11});
    expect(await catalog.changeBookmarks('s', 'c', add: {43}), {11, 43});
    expect((await catalog.syncChapterStates('s'))['c']!.bookmarked, isTrue);
    // Waiting for the next sync.
    expect(await SyncJournal(catalog).pending(), isNotEmpty);

    await catalog.close();
    catalog = open('catalog');
    expect(await catalog.bookmarkPages('s'), {'c': '[11,43]'});

    expect(await catalog.changeBookmarks('s', 'c', remove: {11}), {43});
    expect(await catalog.changeBookmarks('s', 'c', remove: {43}), isEmpty);
    expect(await catalog.bookmarkPages('s'), isEmpty);
    expect(
      (await catalog.syncChapterStates('s'))['c']?.bookmarked ?? false,
      isFalse,
    );
  });

  test('a chapter bookmarked before stays so beside its pages', () async {
    await catalog.setChapterMarks('s', ['c'], bookmarked: true);
    expect(await catalog.changeBookmarks('s', 'c', add: {2}), {
      wholeChapter,
      2,
    });
    // Bookmarked once more from a list, its pages are still there.
    await catalog.setChapterMarks('s', ['c'], bookmarked: true);
    expect(await catalog.bookmarkPages('s'), {'c': '[-1,2]'});
    // Marked read, they are not touched.
    await catalog.setChapterMarks('s', ['c'], read: true);
    expect(await catalog.bookmarkPages('s'), {'c': '[-1,2]'});
    // Its own bookmark taken off leaves them, and the flag with them.
    await catalog.setChapterMarks('s', ['c', 'd'], bookmarked: false);
    expect(await catalog.bookmarkPages('s'), {'c': '[2]'});
    expect((await catalog.chapterMarks('s'))['c'], (
      read: true,
      bookmarked: true,
      pages: '[2]',
    ));
    expect((await catalog.marksOf([('s', 'c')])).values.single.pages, '[2]');
    await catalog.setChapterMarks('s', ['c'], bookmarked: true);
    expect(await catalog.bookmarkPages('s'), {'c': '[-1,2]'});
    // Without pages nothing is left.
    await catalog.changeBookmarks('s', 'c', remove: {2});
    await catalog.setChapterMarks('s', ['c'], bookmarked: false);
    expect((await catalog.chapterMarks('s'))['c']!.bookmarked, isFalse);
    expect(await catalog.bookmarkPages('s'), isEmpty);
  });

  test('a large selection keeps every chapter its own pages', () async {
    for (var i = 0; i < 60; i++) {
      await catalog.changeBookmarks('s', 'c$i', add: {i});
    }
    final all = [for (var i = 0; i < 4000; i++) 'c$i'];
    final watch = Stopwatch()..start();
    await catalog.setChapterMarks('s', all, bookmarked: true);
    await catalog.setChapterMarks('s', all, bookmarked: false);
    // ignore: avoid_print
    print('4,000 chapters on and off in ${watch.elapsedMilliseconds} ms');
    final marks = await catalog.chapterMarks('s');
    expect(marks.values.where((m) => m.bookmarked), hasLength(60));
    expect(marks['c59']!.pages, '[59]');
  });

  test('a backup brings them back and joins those made since', () async {
    await catalog.setInLibrary(seriesId: 's', title: 'S', inLibrary: true);
    await catalog.changeBookmarks('s', 'a', add: {1, 5});
    await catalog.setChapterMarks('s', ['b'], bookmarked: true);
    final backup = File(p.join(workspace.path, 'library.json'));
    await catalog.exportMetadata(backup);
    await catalog.close();

    catalog = open('restored');
    await catalog.changeBookmarks('s', 'a', add: {9});
    await catalog.restoreMetadata(backup);
    expect(await catalog.bookmarkPages('s'), {'a': '[1,5,9]'});
    expect((await catalog.syncChapterStates('s'))['b']!.bookmarked, isTrue);
  });

  test('a backup made before pages could be bookmarked still reads', () async {
    await catalog.setInLibrary(seriesId: 's', title: 'S', inLibrary: true);
    await catalog.setChapterMarks('s', ['a'], bookmarked: true);
    final backup = File(p.join(workspace.path, 'library.json'));
    await catalog.exportMetadata(backup);
    expect(await backup.readAsString(), isNot(contains('"pages"')));
  });

  test('a sync writes the pages another device has', () async {
    await catalog.applySync(
      const LocalSyncWrite(
        chapters: [
          LocalSyncChapterWrite(
            seriesId: 's',
            seriesTitle: 'S',
            chapterId: 'c',
            chapterTitle: 'One',
            state: ChapterState(bookmarked: true, bookmarkPages: '[3,4]'),
          ),
        ],
      ),
    );
    expect(await SyncJournal(catalog).pending(), isEmpty);
    expect(await catalog.bookmarkPages('s'), {'c': '[3,4]'});
    expect(
      (await catalog.syncChapterStates('s'))['c'],
      const ChapterState(bookmarked: true, bookmarkPages: '[3,4]'),
    );
  });

  test('a catalog of 2.7.0 keeps its bookmarks', () async {
    await catalog.setChapterMarks('s', ['c'], bookmarked: true);
    await catalog.close();
    final file = Directory(p.join(workspace.path, 'catalog'))
        .listSync()
        .whereType<File>()
        .firstWhere(
          (f) => f.path.endsWith('.sqlite') || f.path.endsWith('.db'),
        );
    final db = sqlite3.open(file.path);
    db
      ..execute('ALTER TABLE chapter_marks DROP COLUMN pages')
      ..execute('PRAGMA user_version = 12')
      ..close();

    catalog = open('catalog');
    expect((await catalog.syncChapterStates('s'))['c']!.bookmarked, isTrue);
    expect(await catalog.changeBookmarks('s', 'c', add: {7}), {
      wholeChapter,
      7,
    });
  });

  test('thousands of bookmarked chapters are read and saved quickly', () async {
    const chapters = 5000;
    await catalog.setInLibrary(seriesId: 's', title: 'S', inLibrary: true);
    await catalog.applySync(
      LocalSyncWrite(
        chapters: [
          for (var i = 0; i < chapters; i++)
            LocalSyncChapterWrite(
              seriesId: 's',
              seriesTitle: 'S',
              chapterId: 'c$i',
              chapterTitle: '$i',
              state: ChapterState(
                bookmarked: true,
                bookmarkPages: jsonEncode([for (var p = 0; p < 40; p++) p * 3]),
              ),
            ),
        ],
      ),
    );
    final watch = Stopwatch()..start();
    expect(await catalog.bookmarkPages('s'), hasLength(chapters));
    final read = watch.elapsedMilliseconds;
    watch.reset();
    await catalog.changeBookmarks('s', 'c77', add: {1});
    final saved = watch.elapsedMilliseconds;
    watch.reset();
    final backup = File(p.join(workspace.path, 'library.json'));
    await catalog.exportMetadata(backup);
    final exported = watch.elapsedMilliseconds;
    watch.reset();
    await catalog.restoreMetadata(backup);
    final restored = watch.elapsedMilliseconds;
    // ignore: avoid_print
    print(
      'read $read ms, saved $saved ms, exported $exported ms, '
      'restored $restored ms, backup ${await backup.length() ~/ 1024} KB',
    );
    expect(read, lessThan(1000));
    expect(saved, lessThan(300));
    expect(await catalog.bookmarkPages('s'), hasLength(chapters));
  });
}
