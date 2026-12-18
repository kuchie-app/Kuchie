// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/history/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/history/domain/history_item.dart';
import 'package:kuchie/src/features/reading_widget/reading_widget_host.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';

HistoryItemDto _item({
  required int chapterId,
  required int mangaId,
  int lastPageRead = 4,
  int pageCount = 20,
  bool isRead = false,
  int unread = 0,
}) => Fragment$HistoryChapterDto(
  id: chapterId,
  chapterNumber: 1,
  fetchedAt: '0',
  mangaId: mangaId,
  name: 'Chapter $chapterId',
  pageCount: pageCount,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/c/$chapterId',
  meta: const [],
  manga: Fragment$HistoryChapterDto$manga(
    id: mangaId,
    title: 'Series $mangaId',
    meta: const [],
    user: Fragment$HistoryChapterDto$manga$user(
      inLibrary: true,
      unreadCount: unread,
    ),
  ),
  user: Fragment$HistoryChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: isRead,
    lastPageRead: lastPageRead,
    lastReadAt: '1700000000',
  ),
);

void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  test('one row per series, newest first, three at most', () {
    final items = readingWidgetItems(
      [
        _item(chapterId: 10, mangaId: 1),
        _item(chapterId: 9, mangaId: 1),
        _item(chapterId: 20, mangaId: 2),
        _item(chapterId: 30, mangaId: 3),
        _item(chapterId: 40, mangaId: 4),
      ],
      local: false,
      l10n: l10n,
    );
    expect(items.map((i) => i.mangaId), [1, 2, 3]);
    expect(items.first.chapterId, 10);
    expect(items.first.title, 'Series 1');
    expect(items.first.chapter, 'Chapter 10');
  });

  test('progress counts the resume page, and a finished chapter is full', () {
    final items = readingWidgetItems(
      [
        _item(chapterId: 1, mangaId: 1, lastPageRead: 4, pageCount: 20),
        _item(chapterId: 2, mangaId: 2, lastPageRead: 19, pageCount: 20),
        _item(chapterId: 3, mangaId: 3, isRead: true),
        _item(chapterId: 4, mangaId: 4, pageCount: 0),
      ].sublist(0, 3),
      local: true,
      l10n: l10n,
    );
    expect(items[0].progress, closeTo(5 / 20, 1e-9));
    expect(items[1].progress, 1.0);
    expect(items[2].progress, 1.0);
    expect(
      readingWidgetItems(
        [_item(chapterId: 4, mangaId: 4, pageCount: 0)],
        local: true,
        l10n: l10n,
      ).single.progress,
      0,
    );
  });

  test('new chapters are counted in the app language, or left out', () {
    final items = readingWidgetItems(
      [
        _item(chapterId: 1, mangaId: 1, unread: 3),
        _item(chapterId: 2, mangaId: 2),
      ],
      local: false,
      l10n: l10n,
    );
    expect(items[0].newChapters, '3 new');
    expect(items[1].newChapters, isNull);
  });

  test('a large widget gets six rows', () {
    final history = [
      for (var i = 1; i <= 8; i++) _item(chapterId: i * 10, mangaId: i),
    ];
    expect(
      readingWidgetItems(history, local: false, l10n: l10n).length,
      readingWidgetItemCount,
    );
    expect(
      readingWidgetItems(
        history,
        local: false,
        l10n: l10n,
        limit: readingWidgetLargeItemCount,
      ).map((i) => i.mangaId),
      [1, 2, 3, 4, 5, 6],
    );
  });

  test('a finished chapter with newer ones waiting offers the next', () {
    List<bool> next({bool nextChapter = true}) => readingWidgetItems(
      [
        _item(chapterId: 1, mangaId: 1, isRead: true, unread: 2),
        _item(chapterId: 2, mangaId: 2, isRead: true),
        _item(chapterId: 3, mangaId: 3, unread: 4),
      ],
      local: false,
      l10n: l10n,
      nextChapter: nextChapter,
    ).map((i) => i.next).toList();
    // Finished with unread chapters; finished and caught up; halfway.
    expect(next(), [true, false, false]);
    // Turned off in Appearance: never.
    expect(next(nextChapter: false), [false, false, false]);
  });

  test('the chapter number is short, and missing without one', () {
    expect(readingWidgetChapterNumber(213), '213');
    expect(readingWidgetChapterNumber(12.5), '12.5');
    expect(readingWidgetChapterNumber(3.10), '3.1');
    expect(readingWidgetChapterNumber(1.25), '1.25');
    expect(readingWidgetChapterNumber(0), '0');
    expect(readingWidgetChapterNumber(-1), isNull);
    Map<String, Object?> json({required bool local}) => readingWidgetItems(
      [_item(chapterId: 7, mangaId: 7)],
      local: local,
      l10n: l10n,
    ).single.toJson();
    expect(json(local: false)['number'], '1');
    expect(json(local: false)['next'], false);
    // Local chapters have no number: none rather than History's 0.
    expect(json(local: true)['number'], isNull);
  });

  test('a row links to its chapter in the mode it came from', () {
    Uri link(bool local) => Uri.parse(
      readingWidgetItems(
        [_item(chapterId: 12, mangaId: 5)],
        local: local,
        l10n: l10n,
      ).single.link,
    );
    final server = link(false);
    expect(isReadingWidgetLink(server), isTrue);
    expect(server.queryParameters, {
      'mode': 'server',
      'manga': '5',
      'chapter': '12',
    });
    expect(link(true).queryParameters['mode'], 'local');
    expect(
      isReadingWidgetLink(Uri.parse('kuchie://downloads?tab=local')),
      isFalse,
    );
  });
}
