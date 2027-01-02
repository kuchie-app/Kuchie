// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/bookmarks/bookmark_marks.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/bookmarks/reader_return.dart';
import 'package:kuchie/src/features/migration/domain/chapter_matcher.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';

void main() {
  group('what is bookmarked of a chapter', () {
    test('follows its own bookmark, with or without pages', () {
      expect(decodeBookmarks(isBookmarked: false, pages: '[3]'), isEmpty);
      expect(decodeBookmarks(isBookmarked: true, pages: null), {wholeChapter});
      expect(decodeBookmarks(isBookmarked: true, pages: '[11,43]'), {11, 43});
      // Written by something else.
      for (final broken in ['', 'x', '{}', '["a"]', '[-5]']) {
        expect(decodeBookmarks(isBookmarked: true, pages: broken), {
          wholeChapter,
        }, reason: broken);
      }
    });

    test('is written in order, and not at all without pages', () {
      expect(encodeBookmarks({43, 11}), '[11,43]');
      expect(encodeBookmarks({11, wholeChapter}), '[-1,11]');
      expect(encodeBookmarks({wholeChapter}), isNull);
      expect(encodeBookmarks({}), isNull);
    });

    test('keeps what each of two devices changed', () {
      // Here 5 came and 1 went, there 9 came and 2 went.
      expect(
        mergeBookmarks(before: {1, 2, 3}, now: {2, 3, 5}, theirs: {1, 3, 9}),
        {3, 5, 9},
      );
      expect(mergeBookmarks(before: {}, now: {4}, theirs: {8}), {4, 8});
      expect(mergeBookmarks(before: {4}, now: {}, theirs: {4}), isEmpty);
    });

    test('a chapter row names the first dozen', () {
      expect(bookmarkPagesText([11, 43]), '12, 44');
      expect(
        bookmarkPagesText(List.generate(300, (i) => i)),
        '1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, …',
      );
    });
  });

  group('the way back', () {
    const ReaderPlace start = (
      mangaId: 1,
      chapterId: 10,
      number: 7,
      scanlatorGroup: '',
      page: 30,
    );
    ReaderPlace at(int chapterId, int page) => (
      mangaId: 1,
      chapterId: chapterId,
      number: chapterId.toDouble(),
      scanlatorGroup: '',
      page: page,
    );

    test('leads to where the reading stopped, over several bookmarks', () {
      final container = ProviderContainer.test();
      container.listen(readerReturnProvider, (_, _) {});
      final way = container.read(readerReturnProvider.notifier);
      ReaderPlace? back(int chapterId, int page) => readerWayBack(
        container.read(readerReturnProvider),
        chapterId: chapterId,
        page: page,
      );

      expect(back(10, 30), isNull);
      way.jumped(start, chapterId: 10, page: 5);
      expect(back(10, 5), start);
      // Reading on from the bookmark keeps the way back.
      expect(back(10, 8), start);
      // There again, there is nothing to go back to.
      expect(back(10, 30), isNull);

      way.jumped(at(10, 5), chapterId: 12, page: 2);
      expect(back(12, 2), start);
      expect(back(10, 5), isNull);

      // Read on in between: this is the new place.
      way.jumped(at(12, 9), chapterId: 12, page: 40);
      expect(back(12, 40), at(12, 9));

      way.clear();
      expect(back(12, 40), isNull);
    });

    test('stays away for a tap on the page that is open', () {
      final container = ProviderContainer.test();
      container.listen(readerReturnProvider, (_, _) {});
      container
          .read(readerReturnProvider.notifier)
          .jumped(start, chapterId: 10, page: 30);
      expect(container.read(readerReturnProvider), isNull);
    });
  });

  group('a tap on the slider', () {
    int? tap(double position, {List<int> pages = const [10, 12, 50]}) =>
        bookmarkAt(
          position,
          pages: pages,
          current: 50,
          positionOf: (page) => page * 4,
        );

    test('means the nearest mark in reach', () {
      expect(tap(40), 10);
      expect(tap(45), 12);
      expect(tap(28), 10);
      expect(tap(70), isNull);
      expect(tap(40, pages: const []), isNull);
    });

    test('beside the page on screen means the place itself', () {
      expect(tap(200), isNull);
    });
  });

  group('room for the button back', () {
    test('is in the widest stretch without a button', () {
      const layout = ReaderToolbarLayout(
        {
          0: ReaderToolbarButton.bookmark,
          3: ReaderToolbarButton.chapters,
          5: ReaderToolbarButton.settings,
        },
        seekBar: (start: 7, length: 4),
      );
      final left = layout.roomBetween(0, 370, 90)!;
      expect(
        left,
        greaterThanOrEqualTo(layout.leftOf(0, 370) + kReaderToolbarButtonSize),
      );
      expect(left + 90, lessThanOrEqualTo(layout.leftOf(3, 370)));
      expect(layout.roomBetween(0, 370, 300), isNull);
    });

    test('is not there in a full row', () {
      final layout = ReaderToolbarLayout(
        {
          for (var slot = 0; slot < kReaderToolbarColumns; slot++)
            slot: ReaderToolbarButton.values[slot],
        },
        seekBar: const (start: 7, length: 4),
      );
      expect(layout.roomBetween(0, 370, 90), isNull);
    });
  });

  group('moving a series to another source', () {
    ChapterState state(int id, double number, Set<int> bookmarks) =>
        ChapterState(
          id: id,
          chapterNumber: number,
          name: '$number',
          isRead: false,
          isBookmarked: bookmarks.isNotEmpty,
          lastPageRead: 0,
          bookmarks: bookmarks,
        );

    test('takes bookmarked pages along and keeps those already there', () {
      final result = matchChapterState(
        source: [
          state(1, 1, {3, 8}),
          state(2, 2, {wholeChapter}),
          state(3, 3, {4}),
          state(4, 4, {}),
        ],
        target: [
          state(11, 1, {}),
          state(12, 2, {}),
          state(13, 3, {4, 6}),
          state(14, 4, {2}),
        ],
      );
      expect(result.unmatchedState, 0);
      final patches = {for (final patch in result.patches) patch.id: patch};
      expect(patches.keys, {11, 12});
      expect(patches[11]!.addBookmarks, {3, 8});
      expect(patches[11]!.isBookmarked, isNull);
      expect(patches[12]!.isBookmarked, isTrue);
      expect(patches[12]!.addBookmarks, isEmpty);
    });
  });
}
