import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/book_reader/data/book_server.dart';
import 'package:kuchie/src/features/book_reader/data/books.dart';
import 'package:kuchie/src/features/book_reader/domain/book_spot.dart';
import 'package:kuchie/src/features/local_collection/data/files/local_document.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';
import '../local_collection/files/sample_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late LocalCollectionServices services;
  late ProviderContainer container;

  /// What reached the server.
  late List<Map<String, dynamic>> calls;

  Future<void> start({required bool local}) async {
    calls = [];
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('kuchie-books-test');
    final sources = MockLocalSources();
    when(() => sources.savedDetails(any())).thenAnswer((_) async => null);
    when(sources.sources).thenAnswer((_) async => const []);
    services = fakeLocalCollectionServices(root, sources: sources);
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        localLibraryActiveProvider.overrideWithValue(local),
        ...localCollectionOverrides(services),
        graphQlClientProvider.overrideWithValue(
          GraphQLClient(
            link: Link.function((request, [_]) {
              calls.add(request.variables);
              return Stream.error(const SocketException('no server'));
            }),
            cache: GraphQLCache(),
          ),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await services.catalog.close();
      await root.delete(recursive: true);
    });
  }

  Future<(int, int)> import(String path) async {
    final result = await services.catalog.importFiles([
      path,
    ], support: FakeSupport());
    expect(result.failed, isEmpty);
    container.invalidate(localLibraryIndexProvider);
    final series = (await services.catalog.find(
      result.imported.single.seriesId,
    ))!;
    return (
      localLibraryId(series.id),
      localChapterNumber(series.id, series.chapters.first.id),
    );
  }

  for (final local in [true, false]) {
    group(local ? 'Local mode' : 'Server mode', () {
      test('goes on where the book was left', () async {
        await start(local: local);
        final (mangaId, chapterId) = await import(
          epub(p.join(root.path, 'Book.epub')).path,
        );
        final books = container.read(booksProvider);
        final book = (await books.open(mangaId, chapterId))!;
        expect(book.document.kind, DocumentKind.epub);
        expect((book.place, book.percent, book.read), (null, 0, false));

        await books.save(book, const BookSpot(place: 'cfi', percent: 42));
        final again = (await books.open(mangaId, chapterId))!;
        expect((again.place, again.percent, again.read), ('cfi', 42, false));
        final chapter = await container
            .read(mangaBookRepositoryProvider)
            .getChapter(chapterId: chapterId);
        expect(chapter?.isBook, isTrue);
        expect(chapter?.user.lastPageRead, 42);
        expect(calls, isEmpty);
      });

      test('a finished book is read, and starts over', () async {
        await start(local: local);
        final (mangaId, chapterId) = await import(
          epub(p.join(root.path, 'Book.epub')).path,
        );
        final books = container.read(booksProvider);
        final book = (await books.open(mangaId, chapterId))!;
        await books.save(book, const BookSpot(place: 'end', percent: 99));
        final chapter = await container
            .read(mangaBookRepositoryProvider)
            .getChapter(chapterId: chapterId);
        expect(chapter?.user.isRead, isTrue);
        final again = (await books.open(mangaId, chapterId))!;
        expect((again.place, again.percent, again.read), (null, 0, true));

        // Part-way through again, it goes on there and stays read.
        await books.save(again, const BookSpot(place: 'mid', percent: 50));
        final third = (await books.open(mangaId, chapterId))!;
        expect((third.place, third.percent, third.read), ('mid', 50, true));
        expect(calls, isEmpty);
      });

      test('keeps bookmarks in the order of the book', () async {
        await start(local: local);
        final (mangaId, chapterId) = await import(
          epub(p.join(root.path, 'Book.epub')).path,
        );
        final books = container.read(booksProvider);
        final book = (await books.open(mangaId, chapterId))!;
        for (final percent in [60, 20]) {
          await books.addBookmark(book, (
            place: 'p$percent',
            label: 'at $percent',
            percent: percent,
            createdAt: DateTime(2026),
          ));
        }
        expect(
          [for (final mark in await books.bookmarks(book)) mark.place],
          ['p20', 'p60'],
        );
        await books.removeBookmark(book, 'p20');
        expect((await books.bookmarks(book)).single.label, 'at 60');
        expect(calls, isEmpty);
      });
    });
  }

  test('a comic is not a book', () async {
    await start(local: true);
    final (mangaId, chapterId) = await import(
      zip(p.join(root.path, 'Hero.cbz'), {'1.png': picture(1)}).path,
    );
    final books = container.read(booksProvider);
    expect(await books.open(mangaId, chapterId), isNull);
    expect(await books.open(mangaId, 12), isNull);
    expect(await books.open(12, chapterId), isNull);
  });

  test('documents open as books, with their text', () async {
    await start(local: true);
    String text(String name, String content) =>
        (File(p.join(root.path, name))..writeAsStringSync(content)).path;
    final files = {
      docx(
        p.join(root.path, 'Word.docx'),
        body: '<w:p><w:r><w:t>Isi dokumen</w:t></w:r></w:p>',
      ).path: 'Isi dokumen',
      odt(p.join(root.path, 'Open.odt')).path: null,
      text('Rich.rtf', r'{\rtf1\ansi Isi {\b tebal} di sini}'): 'tebal',
      text('Plain.txt', 'Baris satu\n\nBaris dua'): 'Baris dua',
      text('Notes.md', '# Judul\n\nIsi *miring*'): 'miring',
      text('Page.html', '<h1>Judul</h1><p>Isi halaman</p>'): 'Isi halaman',
      text(
        'Story.fb2',
        '<?xml version="1.0"?><FictionBook '
            'xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">'
            '<description><title-info><book-title>Story</book-title>'
            '</title-info></description><body><section>'
            '<title><p>Satu</p></title><p>Isi cerita</p></section></body>'
            '</FictionBook>',
      ): 'Isi cerita',
    };
    for (final MapEntry(key: path, value: words) in files.entries) {
      final name = p.basename(path);
      final (mangaId, chapterId) = await import(path);
      final book = await container.read(booksProvider).open(mangaId, chapterId);
      expect(book?.document.kind, DocumentKind.epub, reason: name);
      final server = BookServer(
        document: book!.document,
        loadAsset: (_) => throw UnimplementedError(),
      );
      Future<String> read(String path) async => utf8.decode(
        (await server.answer(
          Uri(scheme: 'kuchie-book', host: 'book.invalid', path: path),
        )).bytes,
        allowMalformed: true,
      );
      final names = (jsonDecode(await read('book/names')) as Map).keys;
      expect(names, contains('META-INF/container.xml'), reason: name);
      final pages = [
        for (final entry in names.cast<String>())
          if (entry.endsWith('html')) await read('book/entry/$entry'),
      ].join();
      expect(pages, isNotEmpty, reason: name);
      if (words != null) expect(pages, contains(words), reason: name);
    }
  });
}
