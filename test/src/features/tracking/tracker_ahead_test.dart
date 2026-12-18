import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/tracking/domain/tracker_ahead.dart';

ChapterDto _chapter(double number, {bool read = false, bool numbered = true}) =>
    Fragment$ChapterDto(
      chapterNumber: number,
      fetchedAt: '0',
      id: (number * 10).round(),
      mangaId: 1,
      name: 'Chapter $number',
      pageCount: 0,
      sourceOrder: number.round(),
      uploadDate: '0',
      url: '',
      meta: [
        if (!numbered)
          Fragment$ChapterDto$meta(key: unnumberedChapterMetaKey, value: '1'),
      ],
      user: Fragment$ChapterDto$user(
        isBookmarked: false,
        isDownloaded: false,
        isRead: read,
        lastPageRead: 0,
        lastReadAt: '0',
      ),
    );

List<ChapterDto> _series({required int read, int total = 10}) => [
  for (var i = 1; i <= total; i++) _chapter(i.toDouble(), read: i <= read),
];

void main() {
  test('offers the unread chapters up to the furthest tracker', () {
    final ahead = trackerAhead(
      progress: const [
        (tracker: 'AniList', chapter: 5),
        (tracker: 'MyAnimeList', chapter: 7),
      ],
      chapters: _series(read: 3),
    );
    expect(ahead?.tracker, 'MyAnimeList');
    expect(ahead?.chapter, 7);
    expect([for (final c in ahead!.unread) c.chapterNumber], [4, 5, 6, 7]);
  });

  test('stays quiet when this library is level or ahead', () {
    expect(
      trackerAhead(
        progress: const [(tracker: 'MAL', chapter: 5)],
        chapters: _series(read: 5),
      ),
      isNull,
    );
    expect(
      trackerAhead(
        progress: const [(tracker: 'MAL', chapter: 3)],
        chapters: _series(read: 6),
      ),
      isNull,
    );
    // A half chapter read here counts as its whole chapter on the tracker.
    expect(
      trackerAhead(
        progress: const [(tracker: 'MAL', chapter: 5)],
        chapters: [..._series(read: 5), _chapter(5.5, read: true)],
      ),
      isNull,
    );
    expect(
      trackerAhead(progress: const [], chapters: _series(read: 0)),
      isNull,
    );
  });

  test('a turned-down chapter is asked again only once the tracker moves', () {
    final chapters = _series(read: 2);
    expect(
      trackerAhead(
        progress: const [(tracker: 'MAL', chapter: 6)],
        chapters: chapters,
        declined: 6,
      ),
      isNull,
    );
    expect(
      trackerAhead(
        progress: const [(tracker: 'MAL', chapter: 8)],
        chapters: chapters,
        declined: 6,
      )?.unread.length,
      6,
    );
  });

  test('nothing to mark when the chapters are not here yet', () {
    expect(
      trackerAhead(
        progress: const [(tracker: 'MAL', chapter: 40)],
        chapters: _series(read: 10),
      ),
      isNull,
    );
  });

  test('skips chapters without a number and past the tracker', () {
    final ahead = trackerAhead(
      progress: const [(tracker: 'MAL', chapter: 3)],
      chapters: [
        _chapter(1, read: true),
        _chapter(2),
        _chapter(2.5),
        _chapter(3),
        _chapter(3.5),
        _chapter(4, numbered: false),
        _chapter(0),
      ],
    );
    expect([for (final c in ahead!.unread) c.chapterNumber], [2, 2.5, 3]);
  });

  test('chapter labels drop a whole number\'s decimals', () {
    expect(trackerChapterLabel(45), '45');
    expect(trackerChapterLabel(45.5), '45.5');
  });
}
