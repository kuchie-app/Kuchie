// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/merged_chapters.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/missing_chapters.dart';

import '../manga_details/chapter_test_helpers.dart';

/// Chapters of series [mangaId]: ids run from mangaId * 1000.
SourceChapters source(
  int mangaId,
  Iterable<num> numbers, {
  Set<num> read = const {},
  Set<num> downloaded = const {},
}) => (
  mangaId: mangaId,
  chapters: [
    for (final (index, number) in numbers.indexed)
      ch(
        id: mangaId * 1000 + index,
        mangaId: mangaId,
        number: number.toDouble(),
        isRead: read.contains(number),
        isDownloaded: downloaded.contains(number),
        sourceOrder: index,
      ),
  ],
);

/// Chapters of a source that gives no numbers, as Local mode lists them: the
/// place in the list stands in, flagged as such.
SourceChapters unnumbered(
  int mangaId,
  Iterable<String> names, {
  Set<String> read = const {},
}) => (
  mangaId: mangaId,
  chapters: [
    for (final (index, name) in names.indexed)
      ch(
        id: mangaId * 1000 + index,
        mangaId: mangaId,
        number: index + 1,
        name: name,
        isRead: read.contains(name),
        sourceOrder: index + 1,
      ).copyWith(
        meta: [
          Fragment$ChapterDto$meta(
            key: unnumberedChapterMetaKey,
            value: 'true',
          ),
        ],
      ),
  ],
);

Iterable<String> named(int from, int to, [String word = 'Chapter']) => [
  for (var i = from; i <= to; i++) '$word ${'$i'.padLeft(2, '0')}',
];

Iterable<int> upTo(int last) => [for (var i = 1; i <= last; i++) i];

Map<double, int> opened(MergedChapters merged) => {
  for (final chapter in merged.chapters) chapter.chapterNumber: chapter.mangaId,
};

void main() {
  test('20 chapters and 21 chapters show as 21', () {
    final merged = mergeChapters([source(1, upTo(20)), source(2, upTo(21))]);
    expect(merged.chapters, hasLength(21));
    expect(merged.chapters.map((c) => c.chapterNumber), upTo(21));
    expect(opened(merged)[20], 1);
    expect(opened(merged)[21], 2);
    expect(merged.versions[1000]!.map((c) => c.mangaId), [1, 2]);
    // One order for both, first to last.
    expect(merged.chapters.map((c) => c.sourceOrder), [
      for (var i = 0; i < 21; i++) i,
    ]);
  });

  test(
    'the first source catching up takes its chapter over, read as before',
    () {
      final merged = mergeChapters([
        source(1, upTo(21)),
        source(2, upTo(21), read: {21}),
      ]);
      expect(merged.chapters, hasLength(21));
      expect(opened(merged)[21], 1);
      expect(merged.chapters.last.user.isRead, isTrue);
      expect(merged.unread, 20);
    },
  );

  test('gaps are filled where they belong', () {
    final merged = mergeChapters([
      source(1, [2, 3, 5]),
      source(2, [1, 2, 3, 3.5, 4, 5, 6]),
    ]);
    expect(merged.chapters.map((c) => c.chapterNumber), [
      1,
      2,
      3,
      3.5,
      4,
      5,
      6,
    ]);
    expect([for (final c in merged.chapters) c.mangaId], [2, 1, 1, 2, 2, 1, 2]);
  });

  test('a begun chapter stays in the version it was begun in', () {
    final first = source(1, upTo(3));
    final second = (
      mangaId: 2,
      chapters: [
        ch(id: 2000, mangaId: 2, number: 2, lastPageRead: 4, lastReadAt: '50'),
      ],
    );
    expect(opened(mergeChapters([first, second]))[2], 2);
    // Read in either: the first source again.
    final done = source(1, upTo(3), read: {2});
    expect(opened(mergeChapters([done, second]))[2], 1);
  });

  test('a downloaded version opens before one that is not', () {
    final merged = mergeChapters([
      source(1, upTo(3)),
      source(2, upTo(3), downloaded: {2}),
    ]);
    expect(opened(merged), {1: 1, 2: 2, 3: 1});
  });

  test('the version open in the reader keeps its place', () {
    final merged = mergeChapters([
      source(1, upTo(3)),
      source(2, upTo(3)),
    ], keepChapterId: 2001);
    expect(opened(merged), {1: 1, 2: 2, 3: 1});
  });

  test('chapters without a number join by name only', () {
    SourceChapters unnumbered(int mangaId, List<String> names) => (
      mangaId: mangaId,
      chapters: [
        for (final (index, name) in names.indexed)
          ch(
            id: mangaId * 1000 + index,
            mangaId: mangaId,
            number: -1,
            name: name,
            sourceOrder: index,
          ),
      ],
    );
    final merged = mergeChapters([
      unnumbered(1, ['Prologue', 'Oneshot']),
      unnumbered(2, ['Notice', '  prologue ']),
    ]);
    expect(merged.chapters.map((c) => c.name), ['Prologue', 'Oneshot']);
    expect(merged.versions[1000], hasLength(2));
  });

  group('a source that gives no numbers', () {
    test('goes by those in its names', () {
      final official = unnumbered(1, named(1, 13));
      final fans = unnumbered(2, named(1, 31, 'Ch.'));
      expect(chapterNumbersMatch(official.chapters, fans.chapters), isTrue);
      final merged = mergeChapters([official, fans]);
      expect(merged.chapters, hasLength(31));
      expect(merged.chapters.map((c) => c.chapterNumber), upTo(31));
      expect(merged.versions[1012], hasLength(2));
      expect(merged.versions[2013], hasLength(1));
    });

    test('mixes with one that does', () {
      // It starts at 12, so its places say nothing.
      final late = unnumbered(2, named(12, 15), read: {'Chapter 14'});
      final merged = mergeChapters([source(1, upTo(13)), late]);
      expect(merged.chapters.map((c) => c.chapterNumber), upTo(15));
      expect(merged.chapters[13].user.isRead, isTrue);
      expect(readNumbers(late.chapters).furthest, 14);
      expect(merged.versionsOf(late.chapters.first), hasLength(2));
      // Its own rows stay as they were.
      expect(merged.versions[2002]!.single.chapterNumber, 3);
    });

    test('keeps chapters whose names say nothing apart', () {
      final merged = mergeChapters([
        unnumbered(1, ['Prologue', ...named(1, 4), 'Extra 1']),
        unnumbered(2, [...named(1, 5), 'Extra 1', 'Extra 2']),
      ]);
      expect(merged.chapters.map((c) => c.name), [
        'Prologue',
        ...named(1, 4),
        'Chapter 05',
        'Extra 1',
      ]);
      expect(merged.versions[1005], hasLength(2));
    });

    test('makes no gap of the place of a chapter without one', () {
      final merged = mergeChapters([
        unnumbered(1, [...named(1, 4), for (final i in upTo(9)) 'Extra $i']),
        unnumbered(2, named(1, 5)),
      ]);
      expect(
        findMissingChapterRanges(merged.chapters.map((c) => c.chapterNumber)),
        isEmpty,
      );
    });

    test('does not match when its names start over each season', () {
      final seasons = unnumbered(1, [
        for (final i in upTo(20)) 'S1 Ep. $i',
        for (final i in upTo(20)) 'S2 Ep. $i',
      ]);
      expect(
        chapterNumbersMatch(seasons.chapters, source(2, upTo(40)).chapters),
        isFalse,
      );
    });

    test('has no gap where its place and its number differ', () {
      final late = unnumbered(2, named(12, 15)).chapters;
      final merged = mergeChapters([
        source(1, upTo(13)),
        (mangaId: 2, chapters: late),
      ]);
      // From its own row of 14 on to the list's 15, and from the other
      // source's 13 to its own row of 14.
      expect(chaptersBetween(late[2], merged.chapters[14]), 0);
      expect(chaptersBetween(source(1, upTo(13)).chapters.last, late[2]), 0);
      expect(chaptersBetween(merged.chapters[9], late[2]), 3);
      // Within one source's own list its places count, as before.
      expect(chaptersBetween(late[0], late[3]), 2);
    });
  });

  test('several releases within one source all stay', () {
    final merged = mergeChapters([
      source(1, [1, 1, 2]),
      source(2, [1, 2, 3]),
    ]);
    expect(merged.chapters.map((c) => c.id), [1000, 1001, 1002, 2002]);
  });

  test('a missing source leaves the others whole', () {
    final merged = mergeChapters([source(1, const []), source(2, upTo(4))]);
    expect(merged.chapters.map((c) => c.mangaId).toSet(), {2});
    expect(merged.chapters, hasLength(4));
  });

  group('numbers', () {
    List<ChapterDto> of(Iterable<num> numbers) => source(1, numbers).chapters;

    test('match when nearly all shared ones agree', () {
      expect(chapterNumbersMatch(of(upTo(13)), of(upTo(31))), isTrue);
      // A few specials on one side change nothing.
      expect(
        chapterNumbersMatch(of([1, 2, 3, 4, 5]), of([1, 1.5, 2, 3, 4, 5, 6])),
        isTrue,
      );
      // Nothing shared: one goes on where the other stops.
      expect(chapterNumbersMatch(of(upTo(20)), of([21, 22, 23, 24])), isTrue);
    });

    test('do not match when one splits its chapters', () {
      expect(
        chapterNumbersMatch(
          of(upTo(50)),
          of([
            for (var i = 1; i <= 50; i++) ...[i + 0.1, i + 0.2],
          ]),
        ),
        isFalse,
      );
    });

    test('do not match when they start over each season', () {
      expect(
        chapterNumbersMatch(of([...upTo(20), ...upTo(20)]), of(upTo(40))),
        isFalse,
      );
    });

    test('do not match without any', () {
      expect(chapterNumbersMatch(of([-1, -1]), of(upTo(3))), isFalse);
    });
  });

  test('five thousand chapters from five sources merge quickly', () {
    final sources = [for (var i = 1; i <= 5; i++) source(i, upTo(5000))];
    final watch = Stopwatch()..start();
    expect(mergeChapters(sources).chapters, hasLength(5000));
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });

  group('bookmarks of a combined row', () {
    ChapterDto row(Set<int> first, Set<int> second) => mergeChapters([
      for (final (index, bookmarks) in [first, second].indexed)
        (
          mangaId: index + 1,
          chapters: [
            ch(
              id: index + 1,
              mangaId: index + 1,
              number: 1,
            ).withBookmarks(bookmarks),
          ],
        ),
    ]).chapters.single;

    for (final (name, first, second, own, pages) in [
      ('none', <int>{}, <int>{}, false, <int>[]),
      ('its own', {wholeChapter}, <int>{}, true, <int>[]),
      ("another source's", <int>{}, {wholeChapter}, true, <int>[]),
      ("its pages and another's own", {4}, {wholeChapter}, true, [4]),
      ("pages of another source's", <int>{}, {4}, false, [4]),
      ('pages of both', {4}, {9}, false, [4]),
    ]) {
      test(name, () {
        final shown = row(first, second);
        expect(shown.isMerged, isTrue);
        expect(shown.isChapterBookmarked, own);
        expect(shown.bookmarkedPages, pages);
        expect(shown.user.isBookmarked, {...first, ...second}.isNotEmpty);
      });
    }
  });
}
