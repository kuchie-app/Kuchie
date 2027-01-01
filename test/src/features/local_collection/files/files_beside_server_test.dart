import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/history/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/history/data/history_repository.dart';
import 'package:kuchie/src/features/history/domain/history_item.dart';
import 'package:kuchie/src/features/history/presentation/history_controller.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/category_library_options.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/files/files_beside_server.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_history_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/offline/data/offline_download_providers.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/local_collection_fakes.dart';
import 'sample_files.dart';

class _History extends Mock implements HistoryRepository {}

CategoryDto _category(int id, {required int count}) => Fragment$CategoryDto(
  defaultCategory: false,
  id: id,
  includeInDownload: Enum$IncludeOrExclude.UNSET,
  includeInUpdate: Enum$IncludeOrExclude.UNSET,
  name: id == 0 ? 'Default' : 'Category $id',
  order: id,
  mangas: Fragment$CategoryDto$mangas(totalCount: count),
  meta: const [],
);

HistoryItemDto _onServer(int mangaId, int readAt) => HistoryItemDto(
  id: mangaId * 10,
  chapterNumber: 1,
  fetchedAt: '0',
  mangaId: mangaId,
  name: 'Chapter',
  pageCount: 10,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/c',
  meta: const [],
  manga: Fragment$HistoryChapterDto$manga(
    id: mangaId,
    title: 'Series $mangaId',
    meta: const [],
    user: Fragment$HistoryChapterDto$manga$user(
      inLibrary: true,
      unreadCount: 0,
    ),
  ),
  user: Fragment$HistoryChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: false,
    lastPageRead: 4,
    lastReadAt: '$readAt',
  ),
);

/// Server mode with files imported on this device beside the server's series.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late LocalCollectionServices services;
  late ProviderContainer container;
  late _History history;

  /// Every call that reached the server, by its variables.
  late List<Map<String, dynamic>> calls;
  late List<CategoryDto> categories;
  late LocalSeries comic;
  late LocalSeries book;

  int numberOf(LocalSeries series) => localLibraryId(series.id);
  int chapterOf(LocalSeries series) =>
      localChapterNumber(series.id, series.chapters.first.id);
  MangaBookRepository repository() =>
      container.read(mangaBookRepositoryProvider);

  setUp(() async {
    calls = [];
    categories = [_category(0, count: 0), _category(3, count: 2)];
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('kuchie-files-server-test');
    final sources = MockLocalSources();
    when(() => sources.savedDetails(any())).thenAnswer((_) async => null);
    services = fakeLocalCollectionServices(root, sources: sources);
    final result = await services.catalog.importFiles([
      zip(p.join(root.path, 'Hero.cbz'), {
        for (var page = 1; page <= 4; page++) '$page.png': picture(page),
      }).path,
      epub(p.join(root.path, 'Book.epub')).path,
    ], support: FakeSupport());
    expect(result.failed, isEmpty);
    comic = (await services.catalog.find(result.imported.first.seriesId))!;
    book = (await services.catalog.find(result.imported.last.seriesId))!;
    history = _History();
    when(
      history.getReadingHistory,
    ).thenAnswer((_) async => [_onServer(7, 1700000000)]);
    final client = GraphQLClient(
      link: Link.function((request, [_]) {
        calls.add(request.variables);
        return Stream.error(const SocketException('no server'));
      }),
      cache: GraphQLCache(),
    );
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        localLibraryActiveProvider.overrideWithValue(false),
        ...localCollectionOverrides(services),
        mangaBookRepositoryProvider.overrideWith(
          (ref) => FilesBesideServerRepository(
            client,
            files: LocalMangaBookRepository(ref, client),
          ),
        ),
        historyRepositoryProvider.overrideWithValue(history),
        visibleCategoryListProvider.overrideWith(
          (ref) => AsyncData(categories),
        ),
        libraryMangaListProvider.overrideWith((ref) async => const []),
        sourceGroupsProvider.overrideWithValue(const {}),
      ],
    );
    container.listen(importedFilesProvider, (_, _) {});
    await container.read(localLibraryIndexProvider.future);
    await pumpEventQueue();
  });

  tearDown(() async {
    container.dispose();
    await services.catalog.close();
    await root.delete(recursive: true);
  });

  group('the File tab', () {
    List<int> tabs() => [
      for (final tab in container.read(libraryShownCategoryListProvider).value!)
        tab.id,
    ];

    test('comes last, and holds every file', () async {
      container.listen(libraryShownCategoryListProvider, (_, _) {});
      expect(tabs(), [0, 3, filesTabId]);
      final tab = container.read(libraryShownCategoryListProvider).value!.last;
      expect(tab.mangas.totalCount, 2);
      final files = await container.read(
        categoryMangaListProvider(filesTabId).future,
      );
      expect(
        {for (final file in files!) file.id},
        {numberOf(comic), numberOf(book)},
      );
      expect(calls, isEmpty);
    });

    test('stands alone when the library has nothing else', () {
      categories = [_category(0, count: 0)];
      container.invalidate(visibleCategoryListProvider);
      expect(tabs(), [filesTabId]);
      categories = [_category(0, count: 1)];
      container.invalidate(visibleCategoryListProvider);
      expect(tabs(), [0, filesTabId]);
    });

    test('goes away with the last file', () async {
      container.listen(libraryShownCategoryListProvider, (_, _) {});
      for (final series in [comic, book]) {
        await services.catalog.removeChapter(
          series.id,
          series.chapters.single.id,
        );
      }
      reloadImportedFiles(container.invalidate);
      await container.read(hasImportedFilesProvider.future);
      await pumpEventQueue();
      expect(tabs(), [0, 3]);
    });

    test('keeps no options of its own', () {
      container.read(libraryActiveCategoryProvider.notifier).update(filesTabId);
      expect(container.read(libraryOptionsCategoryIdProvider), isNull);
    });
  });

  group('a file never asks the server', () {
    test('its page, chapters and pages', () async {
      final manga = await repository().getManga(mangaId: numberOf(comic));
      expect(manga?.title, 'Hero');
      final chapters = await repository().getMangaAndChapterList(
        numberOf(comic),
      );
      expect(chapters!.single.pageCount, 4);
      expect(chapters.single.isBook, isFalse);
      final pages = await repository().getChapterPages(
        chapterId: chapterOf(comic),
      );
      expect(pages!.pages, hasLength(4));
      final text = await repository().getChapterList(numberOf(book));
      expect(text!.single.isBook, isTrue);
      expect(calls, isEmpty);
    });

    test('progress, marks and details are kept here', () async {
      await repository().putChapter(
        chapterId: chapterOf(comic),
        patch: ChapterChange(lastPageRead: 2),
      );
      await repository().modifyBulkChapters(
        ChapterBatch(
          ids: [chapterOf(comic)],
          patch: ChapterChange(isBookmarked: true),
        ),
      );
      await repository().saveMangaMeta(
        mangaId: numberOf(comic),
        values: {'kuchie_title': 'Renamed'},
      );
      final kept = (await services.catalog.find(comic.id))!;
      expect(kept.chapters.single.progress, 2);
      expect(
        (await services.catalog.seriesMeta(comic.id)).edits['kuchie_title'],
        'Renamed',
      );
      expect(calls, isEmpty);
    });

    test('a mixed selection sends the server only its own', () async {
      await expectLater(
        repository().modifyBulkChapters(
          ChapterBatch(
            ids: [chapterOf(comic), 41],
            patch: ChapterChange(isRead: true),
          ),
        ),
        throwsA(anything),
      );
      expect(calls, hasLength(1));
      expect('${calls.single}', contains('41'));
      expect('${calls.single}', isNot(contains('${chapterOf(comic)}')));
    });
  });

  test('"Delete after reading" on the server never takes a file', () async {
    final pending = container.read(pendingReadDeletesProvider.notifier);
    for (final series in [comic, book]) {
      pending.enqueue((
        mangaId: numberOf(series),
        chapterId: chapterOf(series),
        server: true,
      ));
    }
    await flushPendingReadDeletes(container);
    expect(await services.catalog.list(), hasLength(2));
    expect(calls, isEmpty);
  });

  group('History', () {
    late ProviderSubscription<AsyncValue<List<HistoryItemDto>?>> shown;
    List<int> rows() => [
      for (final item in shown.read().value ?? const <HistoryItemDto>[])
        item.mangaId,
    ];
    void open() => shown = container.listen(
      readingHistoryProvider(local: false),
      (_, _) {},
    );

    test("a file read joins the server's rows, asked once", () async {
      open();
      await pumpEventQueue(times: 50);
      expect(rows(), [7]);
      await repository().putChapter(
        chapterId: chapterOf(book),
        patch: ChapterChange(lastPageRead: 40),
      );
      container.invalidate(localHistoryIndexProvider);
      await container.read(fileHistoryProvider.future);
      await pumpEventQueue();
      expect(rows(), [numberOf(book), 7]);
      expect(shown.read().value!.first.user.lastPageRead, 40);
      expect(shown.read().value!.first.meta.single.key, bookChapterMetaKey);
      verify(history.getReadingHistory).called(1);
    });

    test('shows the files while the server is away', () async {
      await services.catalog.setProgress(comic.id, comic.chapters.single.id, 1);
      when(
        history.getReadingHistory,
      ).thenAnswer((_) async => throw const SocketException('no server'));
      open();
      await pumpEventQueue(times: 100);
      expect(shown.read().hasError, isTrue);
      expect(rows(), [numberOf(comic)]);
    });
  });

  test('removing a file asks no server and leaves nothing behind', () async {
    await repository().deleteChapters([chapterOf(book)]);
    expect(await services.catalog.find(book.id), isNull);
    expect(await services.catalog.find(comic.id), isNotNull);
    expect(calls, isEmpty);
  });
}
