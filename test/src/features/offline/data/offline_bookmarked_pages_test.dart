// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/offline/data/offline_database.dart';

import '../../../../helpers/offline_test_db.dart';

void main() {
  late OfflineDatabase db;
  setUp(() => db = testOfflineDatabase());
  tearDown(() => db.close());

  Future<void> server(Set<int>? bookmarks, {bool on = true}) =>
      db.upsertChapterMetadata(
        id: 5,
        mangaId: 1,
        name: 'c5',
        chapterIndex: 5,
        isRead: false,
        lastPageRead: 0,
        isBookmarked: on,
        bookmarks: bookmarks,
        serverIsDownloaded: true,
        pageCount: 30,
        updatedAt: DateTime(2027),
      );
  Future<OfflineChapter> row() async => (await db.chapterById(5))!;

  test('pages the server sends are there without a connection', () async {
    await server({2, 9});
    expect((await row()).bookmarks, {2, 9});
    expect((await row()).bookmarksOnServer, {2, 9});
    await server(const {}, on: false);
    expect((await row()).bookmarks, isEmpty);
  });

  test('pages marked here wait until the server has them', () async {
    await server({2});
    await db.setBookmarks(5, {2, 7});
    expect((await db.dirtyChapters()).single.id, 5);
    // Another page came from another device meanwhile.
    await db.settleBookmarks(5, sent: {2, 7}, held: {2, 7, 20});
    expect((await row()).bookmarks, {2, 7, 20});
    expect(await db.dirtyChapters(), isEmpty);
  });

  test('what changed while it was sent goes next time', () async {
    await server({2});
    await db.setBookmarks(5, {2, 7});
    await db.setBookmarks(5, {7});
    await db.settleBookmarks(5, sent: {2, 7}, held: {2, 7});
    expect((await row()).bookmarks, {7});
    expect((await row()).bookmarksOnServer, {2, 7});
    expect((await db.dirtyChapters()).single.id, 5);
  });

  test('a push of the chapter alone leaves its pages to be sent', () async {
    await server({2});
    await db.setBookmarks(5, {2, 7});
    await db.clearBookmarkDirtyIfUnchanged(5, isBookmarked: true);
    expect((await db.dirtyChapters()).single.id, 5);
  });

  test('a chapter bookmark taken off takes its pages along', () async {
    await server({2, 7});
    await db.setChapterBookmark(5, false);
    expect((await row()).bookmarks, isEmpty);
    await db.setChapterBookmark(5, true);
    expect((await row()).bookmarks, {wholeChapter});
  });

  test('a server of before keeps the pages known here', () async {
    await server({2});
    await server(null);
    expect((await row()).bookmarks, {2});
  });
}
