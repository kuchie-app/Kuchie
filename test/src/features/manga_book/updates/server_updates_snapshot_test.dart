// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kuchie/src/features/manga_book/data/updates/server_updates_snapshot.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/utils/hooks/paging_controller_hook.dart';

Fragment$MangaBaseDto _manga() => Fragment$MangaBaseDto(
  id: 1,
  genre: const [],
  initialized: true,
  meta: const [],
  sourceId: '1',
  status: Enum$MangaStatus.ONGOING,
  thumbnailUrl: '/thumb/1',
  title: 'Series',
  updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
  url: '/manga/1',
  user: Fragment$MangaBaseDto$user(
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 0,
  ),
);

Fragment$ChapterWithMangaDto _chapter(int id) => Fragment$ChapterWithMangaDto(
  id: id,
  chapterNumber: id.toDouble(),
  fetchedAt: '0',
  mangaId: 1,
  name: 'Chapter $id',
  pageCount: 10,
  sourceOrder: id,
  uploadDate: '0',
  url: '/c/$id',
  meta: const [],
  manga: _manga(),
  user: Fragment$ChapterWithMangaDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: false,
    lastPageRead: 0,
    lastReadAt: '0',
  ),
);

void main() {
  late Directory dir;
  late ServerUpdatesSnapshot saved;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('updates-snapshot-');
    saved = ServerUpdatesSnapshot(directory: () async => dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'the saved first page comes back for its server and filter only',
    () async {
      final key = serverUpdatesSnapshotKey('http://a', {'read': false});
      expect(await saved.read(key), isNull);
      await saved.write(key, [_chapter(3), _chapter(2)]);
      final back = await saved.read(key);
      expect(back?.map((c) => c.id), [3, 2]);
      expect(back?.first.manga.title, 'Series');
      // Another server or filter does not get it.
      expect(
        await saved.read(serverUpdatesSnapshotKey('http://b', {'read': false})),
        isNull,
      );
      expect(
        await saved.read(serverUpdatesSnapshotKey('http://a', {})),
        isNull,
      );
    },
  );

  test('a damaged file reads as nothing saved', () async {
    File(
      '${dir.path}/server_updates_first_page.json',
    ).writeAsStringSync('{oops');
    expect(await saved.read('k'), isNull);
  });

  test(
    'a fresh first page replaces the saved one without going empty',
    () async {
      final controller = ServerPagingController<int>(
        firstPageKey: 0,
        fetchPage: (key) async => (items: [1, 2], hasNextPage: false),
      );
      controller.fetchNextPage();
      await pumpEventQueue();
      expect(controller.items, [1, 2]);

      controller.replaceFirstPage([9, 8, 7], hasNextPage: true);
      expect(controller.items, [9, 8, 7]);
      expect(controller.value.keys, [0]);
      expect(controller.value.hasNextPage, isTrue);
      controller.dispose();
    },
  );
}
