import 'dart:async';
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
const _chapters =
    '{"chapters":[{"id":"chapter-1","title":"Chapter 1","pages":"pages.json"}]}';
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

/// An extension answers one request at a time: a series page that asked for
/// its 949 chapters first showed its description half a minute later.
void main() {
  late Directory root;
  late _Sources sources;
  late LocalMangaBookRepository books;
  late int mangaId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('kuchie-details-first');
    final client = MockClient(
      (request) async => switch (request.url.path) {
        '/index.json' => http.Response(_index, 200),
        '/extension.json' => http.Response(_extension, 200),
        '/catalog.json' => http.Response(_catalog, 200),
        '/chapters.json' => http.Response(_chapters, 200),
        _ => http.Response('', 404),
      },
    );
    sources = _Sources(root, client: client);
    final repo = await sources.addRepository(Uri.parse('$_host/index.json'));
    await sources.install(repo.packages.single);
    final extension = (await sources.sources()).single;
    final manga = (await sources.browse('qa.sample')).single;

    final services = fakeLocalCollectionServices(root, sources: sources);
    final seriesId = localSourceSeriesId(extension, manga.id);
    await services.catalog.setInLibrary(
      seriesId: seriesId,
      title: manga.title,
      source: sources.seriesReference(manga),
      inLibrary: true,
    );
    mangaId = localLibraryId(seriesId);

    final container = ProviderContainer(
      overrides: [
        ...localCollectionOverrides(services),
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
    books = container.read(repository);
    addTearDown(() async {
      container.dispose();
      await services.catalog.close();
      // The chapter list is saved for the next visit in the background.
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
  });

  test('an open page asks for the details before the chapters, once', () async {
    books.wantDetails(mangaId);
    final chapters = books.getChapterList(mangaId);
    final details = books.loadDetails(mangaId);
    await sources.asked.future;
    await pumpEventQueue();
    expect(sources.calls, ['details']);

    sources.answer.complete();
    expect(await chapters, hasLength(1));
    expect(await details, isTrue);
    expect(sources.calls, ['details', 'chapters']);
  });

  test('chapters still come when the details do not', () async {
    books.wantDetails(mangaId);
    sources.offline = true;
    expect(await books.getChapterList(mangaId), hasLength(1));
    expect(sources.calls, ['details', 'chapters']);
  });

  test('a chapter check without an open page asks no details', () async {
    expect(await books.getChapterList(mangaId), hasLength(1));
    expect(sources.calls, ['chapters']);
  });
}

class _Sources extends LocalSources {
  _Sources(super.directory, {super.client});

  final calls = <String>[];
  final asked = Completer<void>();
  final answer = Completer<void>();
  bool offline = false;

  @override
  Future<LocalSourceManga> mangaDetails(
    String id,
    LocalSourceManga manga,
  ) async {
    calls.add('details');
    if (!asked.isCompleted) asked.complete();
    if (offline) throw const SocketException('Offline');
    await answer.future;
    return manga;
  }

  @override
  Future<List<LocalSourceChapter>> chapters(
    String id,
    LocalSourceManga manga, {
    void Function(bool fromCache)? onFreshness,
  }) {
    calls.add('chapters');
    return super.chapters(id, manga, onFreshness: onFreshness);
  }
}
