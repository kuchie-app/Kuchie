// Local mode keeps the pages of online chapters until Kuchie closes: one
// opened again asks the source for nothing. The oldest make room for others.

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

void main() {
  late LocalMangaBookRepository books;
  late List<int> chapters;
  late List<String> asked;

  /// Thirty chapters of [pages] pages each.
  Future<void> open(int pages) async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('kuchie-reopened');
    asked = [];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.startsWith('/pages')) asked.add(path);
      return switch (path) {
        '/index.json' => http.Response(_index, 200),
        '/extension.json' => http.Response(_extension, 200),
        '/catalog.json' => http.Response(_catalog, 200),
        '/chapters.json' => http.Response(
          jsonEncode({
            'chapters': [
              for (var i = 0; i < 30; i++)
                {
                  'id': 'chapter-$i',
                  'title': 'Chapter $i',
                  'pages': 'pages$i.json',
                },
            ],
          }),
          200,
        ),
        _ when path.startsWith('/pages') => http.Response(
          jsonEncode({
            'pages': [for (var i = 0; i < pages; i++) '$path-$i.jpg'],
          }),
          200,
        ),
        _ => http.Response('', 404),
      };
    });
    final sources = LocalSources(root, client: client);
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
    final container = ProviderContainer(
      overrides: [
        ...localCollectionOverrides(services),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    books = container.read(
      Provider(
        (ref) => LocalMangaBookRepository(
          ref,
          GraphQLClient(
            link: HttpLink('http://127.0.0.1:1'),
            cache: GraphQLCache(),
          ),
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
    chapters = [
      for (final row in (await books.getChapterList(localLibraryId(seriesId)))!)
        row.id,
    ];
    expect(chapters, hasLength(30));
  }

  Future<bool> asksAgain(int index) async {
    final before = asked.length;
    final pages = await books.getChapterPages(chapterId: chapters[index]);
    expect(pages?.pages, isNotEmpty);
    return asked.length > before;
  }

  test('the chapters read in one sitting are all still there', () async {
    await open(20);
    // Twenty chapters: what fits in the room for 400 pages.
    for (var i = 0; i < 20; i++) {
      expect(await asksAgain(i), isTrue);
    }
    for (var i = 0; i < 20; i++) {
      expect(await asksAgain(i), isFalse, reason: 'chapter $i');
    }
  });

  test('the one read longest ago makes room', () async {
    await open(20);
    for (var i = 0; i < 20; i++) {
      await asksAgain(i);
    }
    // Chapter 0 was read again, so 1 is the oldest now.
    await asksAgain(0);
    await asksAgain(20);
    expect(await asksAgain(0), isFalse);
    expect(await asksAgain(1), isTrue);
  });

  test('of very long chapters six stay', () async {
    await open(300);
    for (var i = 0; i < 8; i++) {
      await asksAgain(i);
    }
    for (var i = 2; i < 8; i++) {
      expect(await asksAgain(i), isFalse, reason: 'chapter $i');
    }
    expect(await asksAgain(1), isTrue);
  });
}
