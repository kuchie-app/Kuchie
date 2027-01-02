import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_providers.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_download_queue.dart';
import 'package:kuchie/src/features/local_collection/data/local_history.dart';
import 'package:kuchie/src/features/local_collection/data/local_history_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/utils/versioned_file_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final day = DateTime(2026, 11, 15);
  const source = LocalSeriesSource(
    sourceId: 'shinigami',
    mangaId: 'demon',
    locator: '/demon',
  );

  LocalRemoteRead online(
    String chapterId,
    DateTime at, {
    int progress = 0,
    int? pageCount,
  }) => LocalRemoteRead(
        seriesId: 'demon',
        seriesTitle: 'Crazy Demon',
        source: source,
        chapterId: chapterId,
        chapterTitle: 'Chapter $chapterId',
        progress: progress,
        pageCount: pageCount,
        lastReadAt: at,
      );

  test('chapters read online appear without a saved series', () {
    final history = mergeLocalHistory(const [], [
      online('165', day, progress: 2),
    ]);
    final entry = history.single;
    expect(entry.saved, isFalse);
    expect(entry.book.title, 'Crazy Demon');
    expect(entry.book.source?.locator, '/demon');
    expect(entry.chapter.title, 'Chapter 165');
    expect(entry.chapter.progress, 2);
    expect(entry.chapter.lastReadAt, day);
  });

  test('a chapter read online keeps its page count for History', () {
    final history = mergeLocalHistory(const [], [
      online('165', day, progress: 3, pageCount: 5),
      online('164', day.subtract(const Duration(days: 1))),
    ]);
    expect(history.map((entry) => entry.pageCount), [5, null]);
    final index = buildLocalHistoryIndex(history);
    expect(index.items.map((item) => item.pageCount), [5]);
    expect(index.items.single.user.lastPageRead, 3);
  });

  test('a title only History knows still opens, with its source', () {
    // Read from Browse, never saved: the series page looks it up here.
    final index = buildLocalHistoryIndex(
      mergeLocalHistory(const [], [online('165', day)]),
    );
    final series = index.series[localLibraryId('demon')];
    expect(series?.title, 'Crazy Demon');
    expect(series?.source?.locator, '/demon');
  });

  test('a saved chapter opens from storage with the newer read time', () {
    final page = File('page-1.png');
    final series = LocalSeries(
      id: 'demon',
      title: 'Crazy Demon',
      source: source,
      chapters: [
        LocalChapter(
          id: '166',
          title: 'Chapter 166',
          pages: [page],
          progress: 4,
          lastReadAt: day,
        ),
        LocalChapter(id: '167', title: 'Chapter 167', pages: [page]),
      ],
    );
    final later = day.add(const Duration(hours: 1));
    final history = mergeLocalHistory(
      [series],
      [
        online('166', later),
        online('167', day.subtract(const Duration(hours: 1))),
        online('165', day.add(const Duration(minutes: 1))),
      ],
    );
    expect(
      [for (final entry in history) (entry.chapter.id, entry.saved)],
      [('166', true), ('165', false), ('167', true)],
    );
    expect(history.first.chapter.pages, [page]);
    expect(history.first.chapter.progress, 4);
    expect(history.first.chapter.lastReadAt, later);
  });

  // Sync keeps the server's covers in the background, so once a server is
  // disconnected History is often read before its covers are here.
  test('a cover kept after History was read shows by itself', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('kuchie-history-cover');
    final catalog = LocalCatalog(Directory('${root.path}/catalog'));
    addTearDown(() async {
      await catalog.close();
      await root.delete(recursive: true);
    });
    await catalog.loadKeptCovers();
    await catalog.recordRemoteRead(
      series: LocalSeries(
        id: 'demon',
        title: 'Crazy Demon',
        source: source,
        chapters: const [],
      ),
      chapterId: '166',
      chapterTitle: 'Chapter 166',
      progress: 4,
    );
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(true),
        localCollectionServicesProvider.overrideWith(
          (ref) async => LocalCollectionServices.custom(
            catalog: catalog,
            sources: LocalSources(root, client: MockClient((_) async => throw 0)),
            downloads: LocalDownloadQueue(catalog, File('${root.path}/d.json')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(localHistoryCoversProvider, (_, _) {});
    final index = await container.read(localHistoryIndexProvider.future);
    final series = localLibraryId('demon');
    expect(index.items.single.mangaId, series);
    expect(container.read(localHistoryCoversProvider)?.of(series), isNull);

    await catalog.saveSourceCover(
      'demon',
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j0l8AAAAASUVORK5CYII=',
      ),
    );
    container.read(localCoverEpochProvider.notifier).state++;
    expect(
      container.read(localHistoryCoversProvider)?.of(series),
      VersionedFileImage(catalog.sourceCoverFile('demon')),
    );
    expect(
      container.read(localHistoryIndexProvider).value,
      same(index),
      reason: 'the list itself is not read again',
    );
  });
}
