// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/features/manga_book/domain/updates/updates_grouping.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/controller/combined_updates.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';

import '../manga_details/chapter_test_helpers.dart';

MangaDto _manga(int id, {int? position}) =>
    MangaDto.fromJson(
      localMangaJson(
        LocalSeries(id: 's$id', title: 'Title $id', chapters: const []),
        id: id,
        categoryIds: const [],
      ),
    ).copyWith(
      meta: [
        if (position != null)
          Fragment$MangaDto$meta(
            key: sourceGroupMetaKey,
            value: SourceLink(group: 'g', position: position).encode(),
          ),
      ],
    );

ChapterWithMangaDto _row(int mangaId, int number, {int found = 100}) =>
    ChapterWithMangaDto(
      chapterNumber: number.toDouble(),
      fetchedAt: '$found',
      id: mangaId * 100 + number,
      mangaId: mangaId,
      name: 'Chapter $number',
      pageCount: 10,
      sourceOrder: number,
      uploadDate: '0',
      url: '',
      meta: const [],
      manga: Fragment$MangaBaseDto(
        genre: const [],
        id: mangaId,
        initialized: true,
        meta: const [],
        sourceId: '1',
        status: Enum$MangaStatus.ONGOING,
        title: 'Title $mangaId',
        updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
        url: '',
        user: Fragment$MangaBaseDto$user(
          inLibrary: true,
          inLibraryAt: '0',
          unreadCount: 0,
        ),
      ),
      user: Fragment$ChapterWithMangaDto$user(
        isBookmarked: false,
        isDownloaded: false,
        isRead: false,
        lastPageRead: 0,
        lastReadAt: '0',
      ),
    );

/// Chapters 1 to [count], found at [found] each.
List<ChapterDto> _known(
  int mangaId,
  int count, {
  int found = 1,
  int readUpTo = 0,
}) => [
  for (var n = 1; n <= count; n++)
    ch(
      id: mangaId * 100 + n,
      mangaId: mangaId,
      number: n.toDouble(),
      sourceOrder: n,
      isRead: n <= readUpTo,
    ).copyWith(fetchedAt: '$found'),
];

CombinedUpdates _updates(
  Map<int, List<ChapterDto>> known, {
  bool local = false,
}) {
  final library = {
    1: _manga(1, position: 0),
    2: _manga(2, position: 1),
    3: _manga(3),
  };
  return CombinedUpdates(
    {
      for (final group in sourceGroupsOf(library.values).values)
        CombinedSeries(group, known),
    },
    library,
    foundWhenListed: local,
  );
}

void main() {
  test('a chapter both sources bring is listed once, where it was first', () {
    final rows = [
      _row(1, 14, found: 300),
      _row(3, 8, found: 250),
      _row(2, 14, found: 200),
    ];
    for (final local in [false, true]) {
      final updates = _updates({
        1: _known(1, 13),
        2: _known(2, 13),
      }, local: local);
      final shown = updates.shown(rows);
      expect(shown.keys, [308, 214], reason: 'local: $local');
      // Under the first source's name, still opening its own source.
      expect(shown[214]!.manga.title, 'Title 1');
      expect(shown[214]!.manga.id, 2);
      expect(shown[308], same(rows[1]));
    }
  });

  test('a source catching up brings nothing new', () {
    // The other source had chapter 14 long before; its row is on a page not
    // loaded, or in Local mode not in the list any more.
    final known = {1: _known(1, 13), 2: _known(2, 31, readUpTo: 20)};
    for (final local in [false, true]) {
      expect(
        _updates(known, local: local).shown([_row(1, 14)]),
        isEmpty,
        reason: 'local: $local',
      );
    }
    // Found at the same moment: the first source's is kept.
    final both = [_row(2, 32), _row(1, 32)];
    expect(_updates(known).shown(both).keys, [132]);
  });

  test('read in any source shows as read', () {
    final updates = _updates({
      1: _known(1, 14, found: 1),
      2: _known(2, 14, found: 50, readUpTo: 14),
    });
    expect(updates.shown([_row(1, 14, found: 1)])[114]!.user.isRead, isTrue);
  });

  test('chapters without a number go by the one in their name', () {
    ChapterWithMangaDto unnumbered(ChapterWithMangaDto row, {String? name}) =>
        row.copyWith(
          chapterNumber: 0,
          name: name ?? row.name,
          meta: [
            Fragment$ChapterWithMangaDto$meta(
              key: unnumberedChapterMetaKey,
              value: 'true',
            ),
          ],
        );
    final updates = _updates({1: _known(1, 13), 2: _known(2, 13)}, local: true);
    final rows = [
      unnumbered(_row(2, 15, found: 200)),
      unnumbered(_row(2, 14, found: 200)),
      unnumbered(_row(1, 14, found: 300)),
      // Nothing to go by: each is only like itself.
      unnumbered(_row(1, 98, found: 300), name: 'Notice'),
      unnumbered(_row(2, 99, found: 200), name: 'Extra 14'),
    ];
    expect(updates.shown(rows).keys, [215, 214, 198, 299]);
  });

  test('rows of one day join whichever source they are from', () {
    final updates = _updates({1: _known(1, 13), 2: _known(2, 13)});
    final rows = [_row(2, 15), _row(1, 14)];
    final shown = updates.shown(rows).values.toList();
    expect(shown.length, 2);
    expect(groupUpdatesForDisplay(shown).length, 2);
    final joined = groupUpdatesForDisplay(shown, seriesOf: updates.seriesOf);
    expect(joined.single.tail.length, 1);
  });

  test('a source kept out of All keeps its own rows', () {
    final split = [
      for (var n = 0; n < 30; n++)
        ch(
          id: 200 + n,
          mangaId: 2,
          number: 1 + n ~/ 3 + (n % 3 + 1) / 10,
          sourceOrder: n,
        ),
    ];
    final updates = _updates({1: _known(1, 13), 2: split});
    final rows = [_row(2, 14), _row(1, 14)];
    expect(updates.shown(rows).keys, [214, 114]);
    expect(updates.shown(rows)[214]!.manga.title, 'Title 2');
  });
}
