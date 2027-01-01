import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';

// Local mode shows the Server Library screens: this iPhone's catalog has to
// come out in the server's shape, filters and sort included.

LocalChapter _chapter(String id, {DateTime? readAt}) => LocalChapter(
  id: id,
  title: id,
  pages: [File('/tmp/$id-1.jpg')],
  lastReadAt: readAt,
);

List<MangaDto> _filtered(
  List<MangaDto> input, {
  bool? unread,
  bool? downloaded,
  bool? bookmarked,
  int minRating = 0,
  MangaSort sort = MangaSort.alphabetical,
}) => applyLibraryFilterSort(
  input,
  query: null,
  mangaFilterUnread: unread,
  mangaFilterDownloaded: downloaded,
  mangaFilterCompleted: null,
  mangaFilterStarted: null,
  mangaFilterBookmarked: bookmarked,
  mangaFilterOffline: null,
  offlineMangaIds: const {},
  mangaFilterLewd: null,
  mangaFilterMinRating: minRating,
  filterCategories: false,
  filterCategoriesInclude: const {},
  filterCategoriesExclude: const {},
  filterTags: false,
  filterTagsInclude: const {},
  filterTagsExclude: const {},
  sortedBy: sort,
  sortedDirection: true,
);

void main() {
  final read = DateTime.utc(2026, 11, 1);
  final books = [
    LocalSeries(
      id: 'a',
      title: 'Alpha',
      categories: const ['Manga'],
      chapters: [
        _chapter('a1', readAt: read),
        _chapter('a2'),
        _chapter('a3'),
      ],
      source: const LocalSeriesSource(
        sourceId: 'pkg:7',
        mangaId: 'm-a',
        locator: '/a',
        sourceName: 'Source',
      ),
    ),
    LocalSeries(id: 'b', title: 'Beta', chapters: const []),
  ];
  final index = buildLocalLibraryIndex(
    series: books,
    categoryNames: const ['Manga', 'Manhwa'],
    details: {
      'a': (
        rating: 4,
        tags: const ['fav'],
        edits: const {'kuchie_title': 'Mine'},
        bookmarks: 1,
        readChapters: const {'a2'},
      ),
    },
    onlineReads: {'b': DateTime.utc(2026, 11, 20)},
  );
  final alpha = index.mangas.firstWhere((m) => m.title == 'Alpha');
  final beta = index.mangas.firstWhere((m) => m.title == 'Beta');

  test('ids are stable, distinct and keep 0 for the Default category', () {
    expect(localLibraryId('a'), localLibraryId('a'));
    expect(localLibraryId('a'), isNot(localLibraryId('b')));
    expect(localLibraryId('a'), greaterThan(0));
    expect(index.series[alpha.id]?.id, 'a');
    expect(index.categories.map((c) => (c.id, c.name)), [
      (localDefaultCategoryId, 'Default'),
      (localCategoryId('Manga'), 'Manga'),
      (localCategoryId('Manhwa'), 'Manhwa'),
    ]);
    // Beta has no category: an imported one is in the File tab, one with a
    // source in the Default category.
    expect(index.files.map((manga) => manga.title), contains(beta.title));
    expect(index.categories.first.mangas.totalCount, 0);
    final sourced = buildLocalLibraryIndex(
      series: [
        LocalSeries(
          id: 'c',
          title: 'Gamma',
          source: const LocalSeriesSource(
            sourceId: 's',
            mangaId: 'm',
            locator: '/m',
          ),
          chapters: const [],
        ),
      ],
      categoryNames: const ['Manga'],
    );
    expect(sourced.files, isEmpty);
    expect(sourced.categories.first.mangas.totalCount, 1);
    expect(index.categories[1].mangas.totalCount, 1);
  });

  test('categories follow the dragged order and carry the hidden flag', () {
    final arranged = buildLocalLibraryIndex(
      series: books,
      categoryNames: const ['Doujin', 'Manga', 'Manhwa'],
      // 'Gone' was deleted; Doujin is newer than the saved order.
      categoryOrder: const ['Manhwa', 'Gone', 'Manga'],
      hiddenCategories: const {'', 'Manga'},
    );
    expect(arranged.categories.map((c) => (c.name, c.order, c.isHidden)), [
      ('Default', 0, true),
      ('Manhwa', 1, false),
      ('Manga', 2, true),
      ('Doujin', 3, false),
    ]);
  });

  test('counts follow the chapters saved here, read marks included', () {
    // a1 read here, a2 marked read, a3 unread.
    expect(alpha.user.unreadCount, 1);
    expect(alpha.user.downloadCount, 3);
    expect(alpha.chapters.totalCount, 3);
    expect(alpha.user.bookmarkCount, 1);
    expect(alpha.user.firstUnreadChapter?.id, localLibraryId('chapter:a:a3'));
    expect(alpha.metaData.rating, 4);
    expect(alpha.metaData.userTags, ['fav']);
    // The reader's edits ride along under Server mode's keys.
    expect(alpha.withEdits().title, 'Mine');
    expect(alpha.source?.name, 'Source');
    expect(alpha.sourceId, 'pkg:7');
    expect(alpha.categories.nodes.map((c) => c.id), [localCategoryId('Manga')]);
    // Imported or source-less series read like the server's Local source.
    expect(beta.sourceId, '0');
    expect(beta.user.lastReadChapter?.user.lastReadAt, isNotNull);
    expect(index.saved, {alpha.id});
    expect(index.fallbackCovers.containsKey(alpha.id), isTrue);
  });

  test('the Server filters and sorts work on this iPhone\'s library', () {
    expect(_filtered(index.mangas, unread: true).map((m) => m.title), [
      'Alpha',
    ]);
    expect(_filtered(index.mangas, downloaded: false).map((m) => m.title), [
      'Beta',
    ]);
    expect(_filtered(index.mangas, bookmarked: true).map((m) => m.title), [
      'Alpha',
    ]);
    expect(_filtered(index.mangas, minRating: 3).map((m) => m.title), [
      'Alpha',
    ]);
    // Beta was read online more recently than Alpha's saved chapter.
    expect(
      _filtered(index.mangas, sort: MangaSort.lastRead).map((m) => m.title),
      ['Alpha', 'Beta'],
    );
  });
}
