// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_download_queue.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/utils/download_ahead.dart';
import 'package:kuchie/src/utils/webui_meta/webui_settings.dart';

const _series = 'series-1';

Fragment$ChapterDto _chapter(int id, int order, {required bool saved}) =>
    Fragment$ChapterDto(
      id: id,
      mangaId: 1,
      name: 'Chapter $order',
      chapterNumber: order.toDouble(),
      sourceOrder: order,
      pageCount: 10,
      fetchedAt: '0',
      uploadDate: '0',
      url: '',
      meta: const <Fragment$ChapterDto$meta>[],
      user: Fragment$ChapterDto$user(
        isRead: false,
        isBookmarked: false,
        isDownloaded: saved,
        lastPageRead: 0,
        lastReadAt: '0',
      ),
    );

/// Download ahead in Local mode queues on this iPhone, not on a server.
void main() {
  late LocalChapterRegistry registry;
  late List<Fragment$ChapterDto> chapters;

  setUp(() {
    registry = LocalChapterRegistry();
    chapters = [
      for (var order = 1; order <= 5; order++)
        _chapter(
          registry.register((
            seriesId: _series,
            chapterId: 'c$order',
            title: 'Chapter $order',
            extension: null,
            manga: null,
            chapter: null,
          )),
          order,
          // Chapters 1 and 2 are saved; reading 1 with 2 ready next.
          saved: order <= 2,
        ),
    ];
  });

  Future<List<int>> readAhead(
    WidgetTester tester, {
    Set<String> alreadyQueued = const {},
  }) async {
    final queued = <int>[];
    final actions = LocalLibraryActions()
      ..downloadChapters = (ids) async {
        queued.addAll(ids);
        return 0;
      };
    late WidgetRef widgetRef;
    final current = chapters.first;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localLibraryActiveProvider.overrideWithValue(true),
          downloadAheadLimitProvider.overrideWithValue(3),
          localChapterRegistryProvider.overrideWithValue(registry),
          localLibraryActionsProvider.overrideWithValue(actions),
          localDownloadQueueProvider.overrideWithValue({
            for (final id in alreadyQueued)
              (_series, id): LocalDownload(
                LocalDownloadRequest(
                  seriesId: _series,
                  title: 'Lantern',
                  chapterId: id,
                  chapterTitle: id,
                  pages: const [],
                ),
                LocalDownloadState.queued,
              ),
          }),
          mangaChapterListWithFilterProvider(
            mangaId: 1,
            keepChapterId: current.id,
          ).overrideWithValue(AsyncData(chapters)),
          getNextAndPreviousChaptersProvider(
            mangaId: 1,
            chapterId: current.id,
          ).overrideWithValue((first: chapters[1], second: null)),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    await downloadAhead(widgetRef, 1, current.id, 5);
    return queued;
  }

  testWidgets('queues the next unsaved chapters on this iPhone', (
    tester,
  ) async {
    expect(await readAhead(tester), [chapters[2].id, chapters[3].id]);
  });

  testWidgets('skips a chapter already in the download queue', (tester) async {
    expect(await readAhead(tester, alreadyQueued: {'c3'}), [chapters[3].id]);
  });
}
