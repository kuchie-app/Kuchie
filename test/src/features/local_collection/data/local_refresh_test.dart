import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_providers.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_data_eraser.dart';
import 'package:kuchie/src/features/local_collection/data/local_download_queue.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/features/local_collection/data/local_updates_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/utils/versioned_file_image.dart';
import 'package:kuchie/src/widgets/cover_cache/cover_cache.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/delete_once_saved.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j0l8AAAAASUVORK5CYII=',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late LocalCatalog catalog;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-refresh-test');
    catalog = LocalCatalog(Directory('${root.path}/catalog'));
  });

  tearDown(() async {
    await catalog.close();
    await deleteOnceSaved(root);
  });

  test(
    'a refreshed cover replaces the old one; a failed one keeps it',
    () async {
      final file = catalog.sourceCoverFile('series');
      expect(await catalog.saveSourceCover('series', _png), isTrue);
      final shown = VersionedFileImage(file);
      expect(VersionedFileImage(file), shown);

      expect(
        await catalog.saveSourceCover('series', utf8.encode('<html>')),
        isFalse,
      );
      expect(await catalog.keptCoverIsImage('series'), isTrue);
      expect(VersionedFileImage(file), shown);

      // Lists draw the new file although its name stayed the same.
      expect(await catalog.saveSourceCover('series', _png), isTrue);
      expect(VersionedFileImage(file), isNot(shown));
    },
  );

  test('refreshed details change only the cover and genres', () async {
    await catalog.setInLibrary(
      seriesId: 'series',
      title: 'Series',
      inLibrary: true,
      source: LocalSeriesSource(
        sourceId: 'source',
        mangaId: 'manga',
        locator: '/manga',
        sourceName: 'Source',
      ),
    );
    await catalog.setSourceDetails(
      'series',
      cover: Uri.parse('https://example.com/new.png'),
      genres: ['Action'],
    );
    final series = (await catalog.list()).single;
    expect(series.inLibrary, isTrue);
    expect(series.source!.cover, Uri.parse('https://example.com/new.png'));
    expect(series.source!.genres, ['Action']);
    expect(series.source!.locator, '/manga');
    expect(series.source!.sourceName, 'Source');
    // A series without a source has nothing to refresh.
    await catalog.setSourceDetails('missing', cover: null, genres: const []);
    expect(await catalog.list(), hasLength(1));
  });

  test('Delete data does not wait for a download still running', () async {
    SharedPreferences.setMockInitialValues({
      'local.mangaMeta.series': '{}',
      'local.updates.known.series': <String>['1'],
      'theme': 'dark',
    });
    final preferences = await SharedPreferences.getInstance();
    final answer = Completer<http.Response>();
    final asked = Completer<void>();
    final queue = LocalDownloadQueue(
      catalog,
      File('${root.path}/downloads.json'),
      clientFactory: () => MockClient((_) {
        asked.complete();
        return answer.future;
      }),
    );
    final services = LocalCollectionServices.custom(
      catalog: catalog,
      sources: LocalSources(root),
      downloads: queue,
    );
    await queue.enqueue(
      LocalDownloadRequest(
        seriesId: 'series',
        title: 'Series',
        chapterId: 'one',
        chapterTitle: 'Chapter 1',
        pages: [Uri.parse('https://example.com/1.png')],
      ),
    );
    await asked.future;
    await catalog.saveSourceCover('series', _png);

    await eraseLocalData(services, preferences, (
      library: true,
      downloads: true,
      extensions: true,
      coversAndCache: true,
    ));
    expect(queue.value, isEmpty);
    expect(catalog.keptCover('series'), isNull);
    expect(preferences.getKeys(), {'theme'});

    // The page arrives after all; the chapter must not come back.
    answer.complete(
      http.Response.bytes(_png, 200, headers: {'content-type': 'image/png'}),
    );
    await queue.idle;
    expect(await catalog.list(), isEmpty);
  });

  test('refreshing covers gives only the server covers a new key', () {
    const cover = '/api/v1/manga/1/thumbnail';
    expect(refreshedCoverVersion(cover, '5', 0), '5');
    expect(refreshedCoverVersion(cover, '5', 1), isNot('5'));
    expect(
      refreshedCoverVersion(cover, '5', 2),
      isNot(refreshedCoverVersion(cover, '5', 1)),
    );
    expect(refreshedCoverVersion('/api/v1/extension/icon/a', null, 1), isNull);
  });

  test(
    'Updates keeps its list during a check, not after Delete data',
    () async {
      SharedPreferences.setMockInitialValues({});
      const host = 'https://fixture.example';
      const extension =
          '{"format":"kuchie.extension.v1","id":"qa.sample","name":"QA",'
          '"version":"1.0.0","language":"id","catalog":"/catalog.json"}';
      var chapters = ['chapter-1'];
      Completer<void>? hold;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/chapters.json') await hold?.future;
        return http.Response(switch (path) {
          '/index.json' => jsonEncode({
            'format': 'kuchie.repository.v1',
            'name': 'QA Sources',
            'extensions': [
              {
                'id': 'qa.sample',
                'name': 'QA',
                'version': '1.0.0',
                'language': 'id',
                'url': 'extension.json',
                'sha256': SHA256Digest()
                    .process(utf8.encode(extension))
                    .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
                    .join(),
              },
            ],
          }),
          '/extension.json' => extension,
          '/catalog.json' => jsonEncode({
            'manga': [
              {'id': 'one', 'title': 'One', 'chapters': 'chapters.json'},
            ],
          }),
          _ => jsonEncode({
            'chapters': [
              for (final id in chapters)
                {'id': id, 'title': id, 'pages': 'pages.json'},
            ],
          }),
        }, 200);
      });
      final sources = LocalSources(root, client: client);
      final index = await sources.addRepository(Uri.parse('$host/index.json'));
      final source = await sources.install(index.packages.single);
      final manga = (await sources.browse(source.id)).single;
      final series = localSourceSeriesId(source, manga.id);
      await catalog.setInLibrary(
        seriesId: series,
        title: manga.title,
        inLibrary: true,
        source: sources.seriesReference(manga),
      );
      ProviderContainer launch() => ProviderContainer(
        overrides: [
          localLibraryActiveProvider.overrideWithValue(true),
          localCollectionServicesProvider.overrideWith(
            (ref) async => LocalCollectionServices.custom(
              catalog: catalog,
              sources: sources,
              downloads: LocalDownloadQueue(
                catalog,
                File('${root.path}/d.json'),
              ),
            ),
          ),
        ],
      );
      final container = launch();
      addTearDown(container.dispose);
      container.listen(localUpdatesProvider, (_, _) {});
      Future<void> check() =>
          container.read(localUpdatesProvider.notifier).check(force: true);

      await check();
      chapters = ['chapter-2', 'chapter-1'];
      await check();
      List<String> shown() => [
        for (final item in container.read(localUpdatesProvider).items)
          item.name,
      ];
      expect(shown(), ['chapter-2']);
      final found = container.read(localUpdatesProvider).items.single;
      expect(
        DateTime.now().millisecondsSinceEpoch ~/ 1000 -
            int.parse(found.fetchedAt),
        inInclusiveRange(0, 60),
      );

      hold = Completer();
      // The app opened again: the saved list, without asking the source.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final reopened = launch();
      addTearDown(reopened.dispose);
      reopened.listen(localUpdatesProvider, (_, _) {});
      await reopened.read(localUpdatesProvider.notifier).check();
      final restored = reopened.read(localUpdatesProvider);
      expect(restored.items.single.name, 'chapter-2');
      expect(restored.items.single.fetchedAt, found.fetchedAt);
      expect(restored.running, isFalse);
      expect(restored.checkedAt, isNotNull);

      // Without that list: what the chapter lists kept here know, with those
      // that came out lately under their own day.
      await catalog.updatesFile.delete();
      final uploaded = DateTime.now().subtract(const Duration(days: 2));
      List<File> lists() => [
        for (final file in root.listSync(recursive: true).whereType<File>())
          if (file.path.contains('cache/chapters')) file,
      ];
      // A save still running has its .part file beside the list.
      for (var i = 0; i < 100 && lists().length != 1; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final kept = lists().single;
      // Saved compressed; written back plain, as before compression.
      final list =
          jsonDecode(utf8.decode(gzip.decode(kept.readAsBytesSync()))) as Map;
      ((list['chapters'] as List).last as Map)['uploaded'] =
          uploaded.millisecondsSinceEpoch;
      kept.writeAsStringSync(jsonEncode(list));
      final upgraded = launch();
      addTearDown(upgraded.dispose);
      upgraded.listen(localUpdatesProvider, (_, _) {});
      final first = upgraded.read(localUpdatesProvider.notifier).check();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(upgraded.read(localUpdatesProvider).running, isTrue);
      final [newest, recent] = upgraded.read(localUpdatesProvider).items;
      expect((newest.name, recent.name), ('chapter-2', 'chapter-1'));
      expect(recent.fetchedAt, '${uploaded.millisecondsSinceEpoch ~/ 1000}');

      // Read in the meantime: ticked off in the list, which stays as it is.
      await catalog.setChapterMarks(series, {'chapter-2'}, read: true);
      await upgraded.read(localUpdatesProvider.notifier).refreshMarks();
      expect(
        [
          for (final item in upgraded.read(localUpdatesProvider).items)
            item.user.isRead,
        ],
        [true, false],
      );

      // A page bookmarked in the reader is not its chapter's own bookmark.
      (bool, bool, String) bookmarked() {
        final item = upgraded.read(localUpdatesProvider).items.first;
        return (
          item.user.isBookmarked,
          item.isChapterBookmarked,
          item.bookmarkedPages.join(','),
        );
      }

      Future<void> refreshMarks() =>
          upgraded.read(localUpdatesProvider.notifier).refreshMarks();
      await catalog.changeBookmarks(series, 'chapter-2', add: {3});
      await refreshMarks();
      expect(bookmarked(), (true, false, '3'));
      await catalog.setChapterMarks(series, {'chapter-2'}, bookmarked: true);
      await refreshMarks();
      expect(bookmarked(), (true, true, '3'));
      await catalog.changeBookmarks(
        series,
        'chapter-2',
        remove: {wholeChapter, 3},
      );
      await refreshMarks();
      expect(bookmarked(), (false, false, ''));

      final running = check();
      await pumpEventQueue();
      expect(container.read(localUpdatesProvider).running, isTrue);
      expect(shown(), ['chapter-2']);

      // What Delete data does while the source still answers.
      container.invalidate(localUpdatesProvider);
      expect(shown(), isEmpty);
      hold.complete();
      await [first, running].wait;
      expect(shown(), isEmpty);
      expect(container.read(localUpdatesProvider).running, isFalse);
    },
  );

  test('a check of a large library draws and saves its list rarely', () async {
    const titles = 600;
    SharedPreferences.setMockInitialValues({});
    const host = 'https://fixture.example';
    const extension =
        '{"format":"kuchie.extension.v1","id":"qa.sample","name":"QA",'
        '"version":"1.0.0","language":"id","catalog":"/catalog.json"}';
    var chapters = ['chapter-1'];
    final client = MockClient(
      (request) async => http.Response(switch (request.url.path) {
        '/index.json' => jsonEncode({
          'format': 'kuchie.repository.v1',
          'name': 'QA Sources',
          'extensions': [
            {
              'id': 'qa.sample',
              'name': 'QA',
              'version': '1.0.0',
              'language': 'id',
              'url': '/qa.kuchie.json',
              'sha256': SHA256Digest()
                  .process(utf8.encode(extension))
                  .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
                  .join(),
            },
          ],
        }),
        '/qa.kuchie.json' => extension,
        '/catalog.json' => jsonEncode({
          'manga': [
            for (var i = 0; i < titles; i++)
              {'id': 'manga-$i', 'title': 'Manga $i', 'chapters': 'c.json'},
          ],
        }),
        _ => jsonEncode({
          'chapters': [
            for (final id in chapters)
              {'id': id, 'title': id, 'pages': 'pages.json'},
          ],
        }),
      }, 200),
    );
    final sources = LocalSources(root, client: client);
    final index = await sources.addRepository(Uri.parse('$host/index.json'));
    final source = await sources.install(index.packages.single);
    for (final manga in await sources.browse(source.id)) {
      await catalog.setInLibrary(
        seriesId: localSourceSeriesId(source, manga.id),
        title: manga.title,
        inLibrary: true,
        source: sources.seriesReference(manga),
      );
    }
    ProviderContainer launch() => ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(true),
        localCollectionServicesProvider.overrideWith(
          (ref) async => LocalCollectionServices.custom(
            catalog: catalog,
            sources: sources,
            downloads: LocalDownloadQueue(catalog, File('${root.path}/d.json')),
          ),
        ),
      ],
    );
    final container = launch();
    addTearDown(container.dispose);
    var drawn = 0;
    container.listen(
      localUpdatesProvider.select((state) => state.items),
      (_, _) => drawn++,
    );
    Future<void> check() =>
        container.read(localUpdatesProvider.notifier).check(force: true);

    await check();
    expect(container.read(localUpdatesProvider).items, isEmpty);
    chapters = ['chapter-2', 'chapter-1'];
    final time = Stopwatch()..start();
    await check();
    final items = container.read(localUpdatesProvider).items;
    expect({for (final item in items) item.mangaId}, hasLength(titles));
    expect(items, hasLength(titles));
    expect({for (final item in items) item.name}, {'chapter-2'});
    // At first, once a second, and at the end.
    expect(drawn, lessThanOrEqualTo(time.elapsed.inSeconds + 2));

    // All of them were saved, for the next time Kuchie opens.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final reopened = launch();
    addTearDown(reopened.dispose);
    await reopened.read(localUpdatesProvider.notifier).restoreSaved();
    expect(
      [
        for (final item in reopened.read(localUpdatesProvider).items)
          (item.id, item.name, item.fetchedAt),
      ],
      [for (final item in items) (item.id, item.name, item.fetchedAt)],
    );
  });

  test('a row listed before its cover was known gets it once kept', () async {
    // A Mihon backup restores titles without covers; the check lists them
    // first and the covers follow.
    SharedPreferences.setMockInitialValues({});
    const host = 'https://fixture.example';
    const extension =
        '{"format":"kuchie.extension.v1","id":"qa.sample","name":"QA",'
        '"version":"1.0.0","language":"id","catalog":"/catalog.json"}';
    var chapters = ['chapter-1'];
    final client = MockClient(
      (request) async => http.Response(switch (request.url.path) {
        '/index.json' => jsonEncode({
          'format': 'kuchie.repository.v1',
          'name': 'QA Sources',
          'extensions': [
            {
              'id': 'qa.sample',
              'name': 'QA',
              'version': '1.0.0',
              'language': 'id',
              'url': 'extension.json',
              'sha256': SHA256Digest()
                  .process(utf8.encode(extension))
                  .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
                  .join(),
            },
          ],
        }),
        '/extension.json' => extension,
        '/catalog.json' => jsonEncode({
          'manga': [
            {'id': 'one', 'title': 'One', 'chapters': 'chapters.json'},
          ],
        }),
        _ => jsonEncode({
          'chapters': [
            for (final id in chapters)
              {'id': id, 'title': id, 'pages': 'pages.json'},
          ],
        }),
      }, 200),
    );
    final sources = LocalSources(root, client: client);
    final index = await sources.addRepository(Uri.parse('$host/index.json'));
    final source = await sources.install(index.packages.single);
    final manga = (await sources.browse(source.id)).single;
    final series = localSourceSeriesId(source, manga.id);
    await catalog.setInLibrary(
      seriesId: series,
      title: manga.title,
      inLibrary: true,
      source: sources.seriesReference(manga),
    );
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(true),
        localCollectionServicesProvider.overrideWith(
          (ref) async => LocalCollectionServices.custom(
            catalog: catalog,
            sources: sources,
            downloads: LocalDownloadQueue(catalog, File('${root.path}/d.json')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(localUpdatesProvider, (_, _) {});
    Future<void> check() =>
        container.read(localUpdatesProvider.notifier).check(force: true);
    await check();
    chapters = ['chapter-2', 'chapter-1'];
    await check();
    String? cover() =>
        container.read(localUpdatesProvider).items.single.manga.thumbnailUrl;
    expect(cover() ?? '', isEmpty);

    await container.read(localLibraryIndexProvider.future);
    expect(await catalog.saveSourceCover(series, _png), isTrue);
    container.read(localCoverEpochProvider.notifier).state++;
    expect(cover(), catalog.sourceCoverFile(series).uri.toString());
  });
}
