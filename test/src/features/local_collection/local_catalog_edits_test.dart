// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory workspace;
  late LocalCatalog catalog;

  LocalCatalog open(String name) =>
      LocalCatalog(Directory(p.join(workspace.path, name)));

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-edits-test');
    catalog = open('catalog');
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  test('keeps the reader\'s edits beside rating and tags', () async {
    await catalog.setRating('s', 4);
    await catalog.setEdits('s', {'kuchie_title': 'Mine', '': 'dropped'});
    await catalog.close();
    catalog = open('catalog');
    final meta = await catalog.seriesMeta('s');
    expect(meta.edits, {'kuchie_title': 'Mine'});
    expect(meta.rating, 4);
    expect((await catalog.libraryDetails())['s']?.edits, {
      'kuchie_title': 'Mine',
    });
    await catalog.setEdits('s', const {});
    expect((await catalog.seriesMeta('s')).edits, isEmpty);
  });

  test(
    'a catalog from before edits gains the column and keeps its data',
    () async {
      await catalog.setTags('s', ['Favorite']);
      await catalog.close();
      final db = sqlite3.open(
        p.join(workspace.path, 'catalog', 'catalog.sqlite'),
      );
      try {
        db.execute(
          'ALTER TABLE series_meta DROP COLUMN edits; PRAGMA user_version = 9',
        );
      } finally {
        db.close();
      }
      catalog = open('catalog');
      expect((await catalog.seriesMeta('s')).tags, ['Favorite']);
      expect((await catalog.seriesMeta('s')).edits, isEmpty);
      await catalog.setEdits('s', {'kuchie_author': 'Someone'});
      expect((await catalog.seriesMeta('s')).edits, {
        'kuchie_author': 'Someone',
      });
    },
  );

  test('backups carry rating, notes, tags and edits; a restore only fills '
      'what is empty', () async {
    await catalog.setRating('a', 5);
    await catalog.setNotes('a', 'Great');
    await catalog.setTags('a', ['Favorite']);
    await catalog.setEdits('a', {'kuchie_title': 'Mine'});
    await catalog.setRating('b', 2);
    await catalog.setEdits('b', {'kuchie_title': 'Old', 'kuchie_sources': 'g'});
    final backup = File(p.join(workspace.path, 'backup.json'));
    await catalog.exportMetadata(backup);
    await catalog.close();

    catalog = open('restored');
    // Changed here after the backup: kept.
    await catalog.setRating('b', 4);
    await catalog.setEdits('b', {'kuchie_title': 'New'});
    await catalog.restoreMetadata(backup);
    final a = await catalog.seriesMeta('a');
    expect((a.rating, a.notes), (5, 'Great'));
    expect(a.tags, ['Favorite']);
    expect(a.edits, {'kuchie_title': 'Mine'});
    expect((await catalog.seriesMeta('b')).rating, 4);
    expect((await catalog.seriesMeta('b')).edits, {
      'kuchie_title': 'New',
      'kuchie_sources': 'g',
    });
  });

  const source = LocalSeriesSource(
    sourceId: 'qa.source',
    mangaId: 'lantern',
    locator: 'https://comics.example/chapters',
  );
  LocalSeries lantern() => LocalSeries(
    id: 'lantern',
    title: 'Lantern',
    chapters: const [],
    source: source,
  );

  Future<void> save(String chapterId) => catalog.saveRemoteChapter(
    seriesId: 'lantern',
    title: 'Lantern',
    chapterId: chapterId,
    chapterTitle: 'Chapter $chapterId',
    pages: [
      for (final page in [1, 2, 3])
        Uri.parse('https://comics.example/$chapterId/$page.png'),
    ],
    client: MockClient(
      (request) async => http.Response.bytes(
        request.url.path.codeUnits,
        200,
        headers: {'content-type': 'image/png'},
      ),
    ),
    source: source,
  );

  test('backups carry what was read and marked online', () async {
    await catalog.setInLibrary(
      seriesId: 'lantern',
      title: 'Lantern',
      inLibrary: true,
      source: source,
    );
    await catalog.setChapterMarks('lantern', ['1', '2'], read: true);
    await catalog.setChapterMarks('lantern', ['2'], bookmarked: true);
    await catalog.recordRemoteRead(
      series: lantern(),
      chapterId: '3',
      chapterTitle: 'Chapter 3',
      progress: 7,
      pageCount: 20,
    );
    // Saved on this device only.
    await save('4');
    await catalog.setProgress('lantern', '4', 2);
    await catalog.setBookmark('lantern', '4', true);
    final backup = File(p.join(workspace.path, 'backup.json'));
    await catalog.exportMetadata(backup);
    await catalog.close();

    catalog = open('restored');
    // Read and marked here after the backup: kept.
    await catalog.setChapterMarks('lantern', ['5'], read: true);
    await save('3');
    expect(await catalog.restoreMetadata(backup), (restored: 4, skipped: 0));
    final marks = await catalog.chapterMarks('lantern');
    expect(marks['1'], (read: true, bookmarked: false, pages: null));
    expect(marks['2'], (read: true, bookmarked: true, pages: null));
    expect(marks['4'], (read: false, bookmarked: true, pages: null));
    expect(marks['5'], (read: true, bookmarked: false, pages: null));
    final history = {
      for (final entry in await catalog.remoteHistory())
        entry.chapterId: (entry.chapterTitle, entry.progress),
    };
    expect(history, {'4': ('Chapter 4', 2)});
    // Chapter 3 is saved here, and has fewer pages than the one read online.
    expect((await catalog.find('lantern'))!.chapters.single.progress, 2);

    // Twice changes nothing.
    await catalog.restoreMetadata(backup);
    expect(await catalog.chapterMarks('lantern'), marks);
    expect(await catalog.remoteHistory(), hasLength(1));
  });

  test(
    'library details: read marks of saved chapters, one series alone',
    () async {
      await catalog.setInLibrary(
        seriesId: 'lantern',
        title: 'Lantern',
        inLibrary: true,
        source: source,
      );
      // Read online, never saved: not part of a tile's counts.
      await catalog.setChapterMarks('lantern', ['1', '2'], read: true);
      await catalog.setChapterMarks('lantern', ['2'], bookmarked: true);
      await save('4');
      await catalog.setChapterMarks('lantern', ['4'], read: true);
      await catalog.setRating('lantern', 3);
      await catalog.setRating('other', 5);

      final all = await catalog.libraryDetails();
      expect(all['lantern']?.readChapters, {'4'});
      expect(all['lantern']?.bookmarks, 1);
      expect(all['lantern']?.rating, 3);
      expect(all['other']?.rating, 5);

      final one = await catalog.libraryDetailsOf('lantern');
      expect(one?.readChapters, {'4'});
      expect(one?.bookmarks, 1);
      expect(one?.rating, 3);
      expect(await catalog.libraryDetailsOf('missing'), isNull);
    },
  );

  test('the write stamp moves with writes, not with reads', () async {
    final before = await catalog.writeStamp();
    await catalog.list();
    await catalog.libraryDetails();
    expect(await catalog.writeStamp(), before);
    await catalog.setInLibrary(
      seriesId: 'lantern',
      title: 'Lantern',
      inLibrary: true,
      source: source,
    );
    final added = await catalog.writeStamp();
    expect(added, isNot(before));
    await catalog.setChapterMarks('lantern', ['1'], read: true);
    expect(await catalog.writeStamp(), isNot(added));
  });

  test('a newer read here survives a restore', () async {
    Future<void> read(int progress) => catalog.recordRemoteRead(
      series: lantern(),
      chapterId: '1',
      chapterTitle: 'Chapter 1',
      progress: progress,
      pageCount: 20,
    );
    await read(3);
    final backup = File(p.join(workspace.path, 'backup.json'));
    await catalog.exportMetadata(backup);
    await read(15);
    await catalog.restoreMetadata(backup);
    expect((await catalog.remoteHistory()).single.progress, 15);
  });

  test('a backup from before marks were kept still restores', () async {
    await catalog.setRating('a', 5);
    await catalog.setChapterMarks('a', ['1'], read: true);
    final backup = File(p.join(workspace.path, 'backup.json'));
    await catalog.exportMetadata(backup);
    final old = jsonDecode(await backup.readAsString()) as Map<String, dynamic>
      ..remove('marks')
      ..remove('history');
    // The version an older Kuchie accepts.
    expect(old['version'], 3);
    await backup.writeAsString(jsonEncode(old));
    await catalog.close();
    catalog = open('restored');
    await catalog.restoreMetadata(backup);
    expect((await catalog.seriesMeta('a')).rating, 5);
    expect(await catalog.chapterMarks('a'), isEmpty);
    await backup.writeAsString(
      jsonEncode({
        ...old,
        'marks': {'a': 1},
      }),
    );
    await expectLater(catalog.restoreMetadata(backup), throwsFormatException);
  });
}
