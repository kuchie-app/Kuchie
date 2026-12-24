// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/history/domain/history_item.dart';
import 'package:kuchie/src/features/history/presentation/history_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/resume_chapter.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/series_chapters.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chapter_test_helpers.dart';

class _FixedChapterList extends MangaChapterList {
  _FixedChapterList(this.chapters);
  final List<ChapterDto> chapters;
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => chapters;

  void show(List<ChapterDto> chapters) => state = AsyncData(chapters);
}

class _FixedManga extends MangaWithId {
  _FixedManga(this.manga);
  final MangaDto manga;
  @override
  Future<MangaDto?> build({required int mangaId}) async => manga;
}

class _FixedHistory extends ReadingHistory {
  _FixedHistory(this.items);
  final List<HistoryItemDto> items;
  @override
  Future<List<HistoryItemDto>?> build({required bool local}) async => items;
}

MangaDto _manga(int id, String source, {int? position, String lang = 'en'}) =>
    MangaDto.fromJson(
      localMangaJson(
        LocalSeries(id: 's$id', title: 'Title $id', chapters: const []),
        id: id,
        categoryIds: const [],
      ),
    ).copyWith(
      source: Fragment$MangaDto$source(
        id: '$id',
        name: source,
        displayName: source,
        lang: lang,
        contentWarning: Enum$ContentWarning.SAFE,
        iconUrl: '',
        $extension: Fragment$MangaDto$source$extension(isObsolete: false),
      ),
      meta: [
        if (position != null)
          Fragment$MangaDto$meta(
            key: sourceGroupMetaKey,
            value: SourceLink(group: 'g', position: position).encode(),
          ),
      ],
    );

List<ChapterDto> _chapters(
  int mangaId,
  int count, {
  int readUpTo = 0,
  String lastReadAt = '0',
}) => [
  for (var n = 1; n <= count; n++)
    ch(
      id: mangaId * 100 + n,
      mangaId: mangaId,
      number: n.toDouble(),
      sourceOrder: n,
      isRead: n <= readUpTo,
      lastReadAt: n == readUpTo ? lastReadAt : '0',
    ),
];

Future<ProviderContainer> _container(
  List<MangaDto> library,
  Map<int, List<ChapterDto>> chapters, {
  List<HistoryItemDto> history = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      libraryMangaListProvider.overrideWith((ref) async => library),
      combinedChaptersProvider.overrideWith((ref) async => chapters),
      readingHistoryProvider.overrideWith2((_) => _FixedHistory(history)),
      for (final manga in library) ...[
        mangaWithIdProvider(
          mangaId: manga.id,
        ).overrideWith(() => _FixedManga(manga)),
        mangaChapterListProvider(
          mangaId: manga.id,
        ).overrideWith(() => _FixedChapterList(chapters[manga.id]!)),
      ],
    ],
  );
  addTearDown(c.dispose);
  c.listen(libraryEntriesProvider, (_, _) {});
  await c.read(libraryMangaListProvider.future);
  await c.read(combinedChaptersProvider.future);
  for (final manga in library) {
    c
      ..listen(mangaWithIdProvider(mangaId: manga.id), (_, _) {})
      ..listen(mangaChapterListProvider(mangaId: manga.id), (_, _) {})
      ..listen(resumeChapterProvider(manga.id), (_, _) {});
    await c.read(mangaWithIdProvider(mangaId: manga.id).future);
    await c.read(mangaChapterListProvider(mangaId: manga.id).future);
  }
  return c;
}

void main() {
  final official = _manga(1, 'Official', position: 0);
  final fans = _manga(2, 'Fans', position: 1);

  test('the Library lists a combined series once, counted as one', () async {
    final library = [official, fans, _manga(3, 'Other')];
    final c = await _container(library, {
      1: _chapters(1, 13),
      2: _chapters(2, 31, readUpTo: 29),
      3: _chapters(3, 4),
    });
    final entries = c.read(libraryEntriesProvider)(library);
    expect(entries.map((manga) => manga.id), [1, 3]);
    // Local and Server count alike here: nothing is saved, so ask the list.
    expect(
      CombinedSeries(
        c.read(sourceGroupsProvider)[2]!,
        c.read(combinedChaptersProvider).value!,
      ).unread,
      2,
    );
  });

  test('every page of the series shows one list, in reading order', () async {
    final c = await _container(
      [official, fans],
      {1: _chapters(1, 13), 2: _chapters(2, 31)},
    );
    for (final id in [1, 2]) {
      expect(c.read(seriesPageIdProvider(id)), 1);
      final rows = c
          .read(seriesChaptersProvider(chapterListOf(id)))
          .chapters
          .value!;
      expect(rows.length, 31);
      expect(rows.map((row) => row.mangaId).toSet(), {1, 2});
      expect(rows[12].mangaId, 1);
      expect(rows[13].mangaId, 2);
    }
  });

  test('a source catching up brings nothing new', () async {
    final c = await _container(
      [official, fans],
      {1: _chapters(1, 13), 2: _chapters(2, 31)},
    );
    final status = seriesChapterCheckProvider(1);
    c.listen(status, (_, _) {});
    void check(int id, ChapterCheckState state, [int count = 0]) => c
        .read(mangaChapterCheckProvider(mangaId: id).notifier)
        .set((state: state, count: count));
    void found(int id, int chapters, int count) {
      check(id, ChapterCheckState.newChapters, count);
      (c.read(mangaChapterListProvider(mangaId: id).notifier)
              as _FixedChapterList)
          .show(_chapters(id, chapters));
    }

    check(1, ChapterCheckState.checking);
    check(2, ChapterCheckState.checking);
    expect(c.read(status)?.state, ChapterCheckState.checking);
    found(1, 14, 1);
    expect(c.read(status)?.state, ChapterCheckState.checking);
    check(2, ChapterCheckState.upToDate);
    expect(c.read(status)?.state, ChapterCheckState.upToDate);

    check(1, ChapterCheckState.checking);
    check(2, ChapterCheckState.checking);
    found(1, 15, 1);
    found(2, 32, 1);
    expect(c.read(status), (state: ChapterCheckState.newChapters, count: 1));

    // One that gave no answer is told, but not over a new chapter.
    check(1, ChapterCheckState.checking);
    check(2, ChapterCheckState.checking);
    check(1, ChapterCheckState.failed);
    check(2, ChapterCheckState.upToDate);
    expect(c.read(status)?.state, ChapterCheckState.failed);
    check(2, ChapterCheckState.checking);
    found(2, 33, 1);
    expect(c.read(status), (state: ChapterCheckState.newChapters, count: 1));
    found(1, 16, 1);

    // One source on its own tells of its own chapters.
    c.read(sourceViewProvider('g').notifier).show(1);
    expect(c.read(status), (state: ChapterCheckState.newChapters, count: 1));
  });

  test('the reader goes on into the next source and back', () async {
    final c = await _container(
      [official, fans],
      {1: _chapters(1, 13), 2: _chapters(2, 31)},
    );
    ({ChapterDto? first, ChapterDto? second}) around(int mangaId, int id) =>
        c.read(
          getNextAndPreviousChaptersProvider(mangaId: mangaId, chapterId: id),
        )!;
    expect(around(1, 113).first?.id, 214);
    expect(around(2, 214).second?.id, 113);
    // The version that is open stays, also when another one leads.
    expect(around(2, 205).first?.id, 106);
    expect(around(2, 231).first, isNull);
  });

  test('Resume opens the next chapter in whichever source has it', () async {
    final c = await _container(
      [official, fans],
      {
        1: _chapters(1, 13),
        2: _chapters(2, 31, readUpTo: 29, lastReadAt: '50'),
      },
    );
    expect(c.read(resumeChapterProvider(1))?.id, 230);
  });

  test(
    'one source keeps its own marks and starts where the other is',
    () async {
      final c = await _container(
        [official, fans],
        {
          1: _chapters(1, 13),
          2: _chapters(2, 31, readUpTo: 6, lastReadAt: '50'),
        },
      );
      c.read(sourceViewProvider('g').notifier).show(1);
      final rows = c
          .read(seriesChaptersProvider(chapterListOf(1)))
          .chapters
          .value!;
      expect(rows.length, 13);
      expect(rows.any((row) => row.user.isRead), isFalse);
      final elsewhere = c.read(readElsewhereProvider(1));
      expect(elsewhere.sources.keys, [for (var n = 1; n <= 6; n++) 100 + n]);
      expect(elsewhere.sources[101], 'Fans');
      expect(c.read(resumeChapterProvider(1))?.id, 107);
    },
  );

  test('read all the way elsewhere, a source starts over', () async {
    final c = await _container(
      [official, fans],
      {
        1: _chapters(1, 13),
        2: _chapters(2, 31, readUpTo: 30, lastReadAt: '50'),
      },
    );
    c.read(sourceViewProvider('g').notifier).show(1);
    expect(c.read(resumeChapterProvider(1))?.id, 101);
  });

  test('another language is in the menu, not in All', () async {
    final c = await _container(
      [official, _manga(2, 'Komik', position: 1, lang: 'id')],
      {1: _chapters(1, 13), 2: _chapters(2, 24)},
    );
    expect(
      c.read(seriesChaptersProvider(chapterListOf(1))).chapters.value!.length,
      13,
    );
    // Opened on its own, the reader stays in that language.
    expect(
      c
          .read(getNextAndPreviousChaptersProvider(mangaId: 2, chapterId: 213))
          ?.first
          ?.id,
      214,
    );
  });

  test('numbers that do not agree are not mixed', () async {
    final split = [
      for (var n = 0; n < 30; n++)
        ch(
          id: 200 + n,
          mangaId: 2,
          number: 1 + n ~/ 3 + (n % 3 + 1) / 10,
          sourceOrder: n,
        ),
    ];
    final c = await _container(
      [official, fans],
      {1: _chapters(1, 13), 2: split},
    );
    expect(c.read(seriesChaptersProvider(chapterListOf(1))).mixed, [1]);
  });

  test('History has one row, with the chapter read last anywhere', () async {
    HistoryItemDto item(int mangaId, int readAt) => HistoryItemDto.fromJson({
      ..._chapters(mangaId, 1).single
          .copyWith(
            user: _chapters(
              mangaId,
              1,
            ).single.user.copyWith(lastPageRead: 2, lastReadAt: '$readAt'),
          )
          .toJson(),
      '__typename': 'ChapterType',
      'manga': {
        '__typename': 'MangaType',
        'id': mangaId,
        'title': 'Title $mangaId',
        'thumbnailUrl': null,
        'thumbnailUrlLastFetched': null,
        'author': null,
        'meta': const <Object>[],
        'user': {
          '__typename': 'MangaUserType',
          'inLibrary': true,
          'unreadCount': 9,
        },
      },
    });
    final c = await _container(
      [official, fans, _manga(3, 'Other')],
      {
        1: _chapters(1, 13),
        2: _chapters(2, 31, readUpTo: 29),
        3: _chapters(3, 4),
      },
      history: [item(2, 1700000300), item(3, 1700000200), item(1, 1700000100)],
    );
    c.listen(readingHistoryProvider(local: false), (_, _) {});
    await c.read(readingHistoryProvider(local: false).future);
    final rows = [
      for (final group in c.read(historyGroupedByDateProvider)) ...group.items,
    ];
    expect(rows.map((row) => row.mangaId), [2, 3]);
    expect(rows.first.manga.title, 'Title 1');
    expect(rows.first.manga.user.unreadCount, 2);
  });

  test('links: combining joins groups', () {
    final groups = sourceGroupsOf([official, fans, _manga(3, 'Other')]);
    final joined = combinedLinks([3, 2], groups);
    expect(joined.keys, [3, 2, 1]);
    expect(joined.values.map((link) => link!.group).toSet(), {'g'});
    expect(joined.values.map((link) => link!.position), [0, 1, 2]);
    expect(currentLinks([1, 2, 3], groups), {
      1: const SourceLink(group: 'g', position: 0),
      2: const SourceLink(group: 'g', position: 1),
      3: null,
    });
  });
}
