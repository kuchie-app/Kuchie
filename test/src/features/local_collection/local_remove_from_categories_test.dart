import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_manga_book_repository.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';

const _host = 'https://fixture.example';
const _extension =
    '{"format":"kuchie.extension.v1","id":"qa.sample","name":"QA Sample",'
    '"version":"1.0.0","language":"id","catalog":"/catalog.json"}';
const _catalog =
    '{"manga":[{"id":"series-1","title":"Lantern","chapters":"chapters.json"}]}';
final _index = jsonEncode({
  'format': 'kuchie.repository.v1',
  'name': 'QA Sources',
  'extensions': [
    {
      'id': 'qa.sample',
      'name': 'QA Sample',
      'version': '1.0.0',
      'language': 'id',
      'url': 'extension.json',
      'sha256': SHA256Digest()
          .process(Uint8List.fromList(utf8.encode(_extension)))
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join(),
    },
  ],
});

/// Library → "Remove from categories when removed" works in Local mode too.
void main() {
  late Directory root;
  late LocalCollectionServices services;
  late String seriesId;

  Future<LocalMangaBookRepository> setUpLibrary({required bool forget}) async {
    SharedPreferences.setMockInitialValues({
      if (forget)
        'localWebUiSettings': jsonEncode({
          'webUI_removeMangaFromCategories': 'true',
        }),
    });
    root = await Directory.systemTemp.createTemp('kuchie-remove-categories');
    final client = MockClient(
      (request) async => switch (request.url.path) {
        '/index.json' => http.Response(_index, 200),
        '/extension.json' => http.Response(_extension, 200),
        '/catalog.json' => http.Response(_catalog, 200),
        _ => http.Response('', 404),
      },
    );
    final sources = LocalSources(root, client: client);
    final repo = await sources.addRepository(Uri.parse('$_host/index.json'));
    await sources.install(repo.packages.single);
    final extension = (await sources.sources()).single;
    final manga = (await sources.browse('qa.sample')).single;

    services = fakeLocalCollectionServices(root, sources: sources);
    seriesId = localSourceSeriesId(extension, manga.id);
    await services.catalog.setInLibrary(
      seriesId: seriesId,
      title: manga.title,
      source: sources.seriesReference(manga),
      inLibrary: true,
    );
    await services.catalog.createCategory('Reading');
    await services.catalog.setCategories(seriesId, ['Reading']);

    final container = ProviderContainer(
      overrides: [
        ...localCollectionOverrides(services),
        localLibraryActiveProvider.overrideWithValue(true),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    final repository = Provider(
      (ref) => LocalMangaBookRepository(
        ref,
        GraphQLClient(
          link: HttpLink('http://127.0.0.1:1'),
          cache: GraphQLCache(),
        ),
      ),
    );
    addTearDown(() async {
      container.dispose();
      await services.catalog.close();
      for (var attempt = 0; ; attempt++) {
        try {
          await root.delete(recursive: true);
          return;
        } on FileSystemException {
          if (attempt == 10) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
    });
    return container.read(repository);
  }

  test('with the setting on, removing clears the categories', () async {
    final books = await setUpLibrary(forget: true);
    await books.removeMangaFromLibrary(localLibraryId(seriesId));
    final series = await services.catalog.find(seriesId);
    expect(series?.inLibrary, isFalse);
    expect(series?.categories, isEmpty);
  });

  test('with the setting off, removing keeps the categories', () async {
    final books = await setUpLibrary(forget: false);
    await books.removeMangaFromLibrary(localLibraryId(seriesId));
    final series = await services.catalog.find(seriesId);
    expect(series?.inLibrary, isFalse);
    expect(series?.categories, ['Reading']);
  });
}
