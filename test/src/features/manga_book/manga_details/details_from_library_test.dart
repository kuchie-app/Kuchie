import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/utils/source_page_url.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../reader/reader_test_fixtures.dart';
import 'chapter_test_helpers.dart';

class _SessionStore extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async => const AuthCredentialsState();
}

class _SlowServer extends MangaBookRepository {
  _SlowServer()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final answer = Completer<MangaDto?>();
  int detailFetches = 0;

  @override
  Future<MangaDto?> getManga({required int mangaId}) => answer.future;

  @override
  Future<List<ChapterDto>?> getStoredChapterList(int mangaId) async => [
    ch(id: 1, number: 1),
  ];

  @override
  Future<List<ChapterDto>?> getChapterList(int mangaId) =>
      getStoredChapterList(mangaId);

  @override
  Future<List<ChapterDto>?> getMangaAndChapterList(int mangaId) {
    detailFetches++;
    return getStoredChapterList(mangaId);
  }
}

void main() {
  MangaDto manga({String title = 'Library copy', bool initialized = true}) =>
      testManga().copyWith(
        id: 1,
        title: title,
        sourceId: '42',
        url: '/manga/one',
        initialized: initialized,
      );

  Future<(ProviderContainer, _SlowServer)> open(MangaDto inLibrary) async {
    SharedPreferences.setMockInitialValues({});
    final server = _SlowServer();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        authCredentialsStoreProvider.overrideWith(_SessionStore.new),
        mangaBookRepositoryProvider.overrideWithValue(server),
        offlineSyncProvider.overrideWithValue(null),
        offlineReadDatabaseProvider.overrideWithValue(null),
        libraryMangaListProvider.overrideWith((ref) async => [inLibrary]),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authCredentialsStoreProvider.future);
    container.listen(libraryMangaListProvider, (_, _) {});
    await container.read(libraryMangaListProvider.future);
    return (container, server);
  }

  test('a library series shows before the server answers', () async {
    final (container, server) = await open(manga());
    final provider = mangaWithIdProvider(mangaId: 1);
    container.listen(provider, (_, _) {});
    expect(container.read(provider).value?.title, 'Library copy');

    server.answer.complete(manga(title: 'Server answer'));
    await pumpEventQueue();
    expect(container.read(provider).value?.title, 'Server answer');
  });

  for (final initialized in [true, false]) {
    test('details the server never fetched are fetched on opening '
        '(initialized: $initialized)', () async {
      final series = manga(initialized: initialized);
      final (container, server) = await open(series);
      container
        ..listen(mangaWithIdProvider(mangaId: 1), (_, _) {})
        ..listen(mangaChapterListProvider(mangaId: 1), (_, _) {});
      server.answer.complete(series);
      await pumpEventQueue();
      expect(server.detailFetches, initialized ? 0 : 1);
    });
  }

  test('a series opens on the site of its own extension', () {
    String? page(String? real, String url) => sourcePageUrl(
      realUrl: real,
      url: url,
      homeUrl: 'https://source.example/',
    );
    expect(page('https://real.example/a', '/b'), 'https://real.example/a');
    expect(page(null, '/manga/one'), 'https://source.example/manga/one');
    expect(page('', 'https://other.example/x'), 'https://other.example/x');
    // An id says nothing about the page.
    expect(page(null, '2e457a7c'), isNull);
    expect(sourcePageUrl(url: '/manga/one'), isNull);
  });
}
