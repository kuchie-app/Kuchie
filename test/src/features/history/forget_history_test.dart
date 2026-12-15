// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/history/data/forgotten_history.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Local', () {
    late Directory workspace;
    late LocalCatalog catalog;

    Future<void> read(String series, String chapter, int page) =>
        catalog.recordRemoteRead(
          series: LocalSeries(id: series, title: series, chapters: const []),
          chapterId: chapter,
          chapterTitle: chapter,
          progress: page,
        );
    Future<List<String>> shown() async => [
      for (final read in await catalog.remoteHistory()) read.chapterId,
    ];

    setUp(() async {
      workspace = await Directory.systemTemp.createTemp('kuchie-forget');
      catalog = LocalCatalog(workspace);
      await read('a', 'a1', 3);
      await read('b', 'b1', 5);
    });
    tearDown(() async {
      await catalog.close();
      await workspace.delete(recursive: true);
    });

    test('a series leaves History, and keeps its page', () async {
      await catalog.clearHistory(seriesId: 'a');
      expect(await shown(), ['b1']);
      expect(await catalog.remoteProgress('a', 'a1'), 3);
      final state = (await catalog.syncChapterStates('a'))['a1']!;
      expect((state.page, state.readAt), (3, null));
    });

    test('only what was read since a time leaves', () async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final since = DateTime.now();
      await read('c', 'c1', 1);
      await catalog.clearHistory(since: since);
      expect(await shown(), ['b1', 'a1']);
      expect(await catalog.remoteProgress('c', 'c1'), 1);
    });

    test('reading on brings it back', () async {
      await catalog.clearHistory();
      expect(await shown(), isEmpty);
      await read('a', 'a1', 4);
      expect(await shown(), ['a1']);
    });

    test('resetting a series keeps its History and bookmarks', () async {
      await catalog.setChapterMarks('a', ['a1'], read: true, bookmarked: true);
      await catalog.resetReading('a');
      final state = (await catalog.syncChapterStates('a'))['a1']!;
      expect((state.read, state.page, state.bookmarked), (false, 0, true));
      expect(await shown(), ['b1', 'a1']);
      expect(await catalog.remoteProgress('b', 'b1'), 5);
    });
  });

  test('a server read stays forgotten until it is read again', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    ForgottenHistory open([String url = 'http://one']) =>
        ForgottenHistory(preferences, url);
    final now = DateTime.now();
    final hourAgo = now.subtract(const Duration(hours: 1));
    final yesterday = now.subtract(const Duration(days: 1));

    await open().forget(mangaIds: [7]);
    expect(open().covers(7, hourAgo), isTrue);
    expect(open().covers(8, hourAgo), isFalse);
    expect(open().covers(7, now.add(const Duration(minutes: 1))), isFalse);

    await open().forget(since: now.subtract(const Duration(hours: 2)));
    expect(open().covers(8, hourAgo), isTrue);
    expect(open().covers(8, yesterday), isFalse);
    expect(open().covers(7, yesterday), isTrue);
    expect(open('http://two').covers(7, hourAgo), isFalse);

    await open().forget();
    expect(open().covers(8, yesterday), isTrue);
    expect(open().covers(8, null), isFalse);
  });
}
