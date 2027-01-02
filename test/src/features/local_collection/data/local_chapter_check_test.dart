import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/delete_once_saved.dart';
import '../../../../helpers/local_collection_fakes.dart';

const _host = 'https://fixture.example';
const _extension =
    '{"format":"kuchie.extension.v1","id":"qa.sample","name":"QA",'
    '"version":"1.0.0","language":"id","catalog":"/catalog.json"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late LocalCatalog catalog;
  late LocalSources sources;
  late List<String> chapters;
  late bool online;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-chapter-check-test');
    chapters = ['chapter-1', 'chapter-2'];
    online = true;
    sources = LocalSources(
      root,
      client: MockClient((request) async {
        if (!online) throw http.ClientException('offline');
        return http.Response(switch (request.url.path) {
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
                    .process(utf8.encode(_extension))
                    .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
                    .join(),
              },
            ],
          }),
          '/extension.json' => _extension,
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
      }),
    );
  });

  tearDown(() async {
    await catalog.close();
    await deleteOnceSaved(root);
  });

  /// Opens the page of [mangaId] and answers with what a pull shows.
  Future<Future<(ChapterCheckState?, int, int?)> Function()> open(
    int mangaId,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final services = fakeLocalCollectionServices(root, sources: sources);
    catalog = services.catalog;
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(true),
        sharedPreferencesProvider.overrideWithValue(preferences),
        graphQlClientProvider.overrideWithValue(
          GraphQLClient(
            link: HttpLink('http://127.0.0.1:1'),
            cache: GraphQLCache(),
          ),
        ),
        ...localCollectionOverrides(services),
      ],
    );
    addTearDown(container.dispose);
    final list = mangaChapterListProvider(mangaId: mangaId);
    final check = mangaChapterCheckProvider(mangaId: mangaId);
    container
      ..listen(list, (_, _) {})
      ..listen(check, (_, _) {});
    await container.read(list.future);
    return () async {
      await container.read(list.notifier).refresh(true);
      final status = container.read(check);
      return (
        status?.state,
        status?.count ?? 0,
        container.read(list).value?.length,
      );
    };
  }

  /// A library series of the fixture's source, by its number.
  Future<int> addSeries() async {
    final index = await sources.addRepository(Uri.parse('$_host/index.json'));
    final source = await sources.install(index.packages.single);
    final manga = (await sources.browse(source.id)).single;
    final seriesId = localSourceSeriesId(source, manga.id);
    final saved = LocalCatalog(Directory('${root.path}/catalog'));
    await saved.setInLibrary(
      seriesId: seriesId,
      title: manga.title,
      inLibrary: true,
      source: sources.seriesReference(manga),
    );
    await saved.close();
    return localLibraryId(seriesId);
  }

  test('a source that answers is up to date or has new chapters', () async {
    final pull = await open(await addSeries());
    expect(await pull(), (ChapterCheckState.upToDate, 0, 2));
    chapters.add('chapter-3');
    expect(await pull(), (ChapterCheckState.newChapters, 1, 3));
  });

  test('a source that gives no answer failed, and the list stays', () async {
    final pull = await open(await addSeries());
    online = false;
    expect(await pull(), (ChapterCheckState.failed, 0, 2));
    online = true;
    expect(await pull(), (ChapterCheckState.upToDate, 0, 2));
  });

  test('a source that suddenly lists nothing keeps the list', () async {
    final mangaId = await addSeries();
    final pull = await open(mangaId);
    final before = [...chapters];
    chapters.clear();
    expect(await pull(), (ChapterCheckState.failed, 0, 2));
    chapters.addAll([...before, 'chapter-3']);
    expect(await pull(), (ChapterCheckState.newChapters, 1, 3));
  });

  test('a source no longer here failed, too', () async {
    final mangaId = await addSeries();
    await sources.uninstall('qa.sample');
    final pull = await open(mangaId);
    expect((await pull()).$1, ChapterCheckState.failed);
  });

  test('a series only on this device has no source to fail', () async {
    final saved = LocalCatalog(Directory('${root.path}/catalog'));
    await saved.setInLibrary(
      seriesId: 'file',
      title: 'From Files',
      inLibrary: true,
    );
    await saved.close();
    final pull = await open(localLibraryId('file'));
    expect(await pull(), (ChapterCheckState.upToDate, 0, 0));
  });
}
