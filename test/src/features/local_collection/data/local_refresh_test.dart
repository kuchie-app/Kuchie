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
import 'package:kuchie/src/utils/versioned_file_image.dart';
import 'package:kuchie/src/widgets/cover_cache/cover_cache.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    await root.delete(recursive: true);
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
      await catalog.setInLibrary(
        seriesId: localSourceSeriesId(source, manga.id),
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
              downloads: LocalDownloadQueue(
                catalog,
                File('${root.path}/d.json'),
              ),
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
      List<String> shown() => [
        for (final item in container.read(localUpdatesProvider).items)
          item.name,
      ];
      expect(shown(), ['chapter-2']);

      hold = Completer();
      final running = check();
      await pumpEventQueue();
      expect(container.read(localUpdatesProvider).running, isTrue);
      expect(shown(), ['chapter-2']);

      // What Delete data does while the source still answers.
      container.invalidate(localUpdatesProvider);
      expect(shown(), isEmpty);
      hold.complete();
      await running;
      expect(shown(), isEmpty);
      expect(container.read(localUpdatesProvider).running, isFalse);
    },
  );
}
