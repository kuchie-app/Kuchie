import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/next_update_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/series_details_loading.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/manga_description.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/series_details_skeleton.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../reader/reader_test_fixtures.dart';

class _LibraryManga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => testManga();
}

class _NewManga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async =>
      testManga().copyWith(initialized: false);
}

class _NoChapters extends MangaChapterList {
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => const [];
}

void main() {
  testWidgets('In library opens the category editor instead of removing', (
    tester,
  ) async {
    var edits = 0;
    var adds = 0;
    var refreshes = 0;
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          mangaNextUpdateProvider(mangaId: 1).overrideWith((ref) => null),
          mangaWithIdProvider(mangaId: 1).overrideWith(_LibraryManga.new),
          offlineEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: MangaDescription(
                manga: testManga(),
                editLibraryCategories: () async {
                  edits++;
                },
                addMangaToLibrary: () async {
                  adds++;
                },
                onMigrate: () async {},
                refresh: () async {
                  refreshes++;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('In library'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(edits, 1);
    expect(adds, 0);
    expect(refreshes, 1);
    expect(find.text('In library'), findsOneWidget);
  });

  testWidgets('a long title stops at two lines', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const longTitle =
        'Taida na Akujo Kizoku ni Tensei Shita Ore, Shinario o Bukko wa '
        'Shitara Kikaku-gai no Maryoku de Saikyou ni Natta';
    final manga = testManga().copyWith(title: longTitle);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          mangaNextUpdateProvider(mangaId: 1).overrideWith((ref) => null),
          mangaWithIdProvider(mangaId: 1).overrideWith(_LibraryManga.new),
          offlineEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: MangaDescription(
                manga: manga,
                editLibraryCategories: () async {},
                addMangaToLibrary: () async {},
                onMigrate: () async {},
                refresh: () async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text(longTitle);
    expect(title, findsOneWidget);
    final text = tester.widget<Text>(title);
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
    final lineHeight = tester.getSize(find.text('In library')).height;
    expect(
      tester.getSize(title).height,
      lessThan(lineHeight * 4),
      reason: 'two lines of the larger title style, not five',
    );
  });

  testWidgets('placeholders stand in for details still being fetched', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final manga = testManga().copyWith(description: '', genre: const []);
    Future<void> pump(MangaDto manga, {required bool loading}) async {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey((manga.description, loading)),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            mangaNextUpdateProvider(mangaId: 1).overrideWith((ref) => null),
            mangaWithIdProvider(mangaId: 1).overrideWith(_LibraryManga.new),
            offlineEnabledProvider.overrideWithValue(false),
            seriesDetailsLoadingProvider(1).overrideWithValue(loading),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: MangaDescription(
                  manga: manga,
                  editLibraryCategories: () async {},
                  addMangaToLibrary: () async {},
                  onMigrate: () async {},
                  refresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pump(manga, loading: true);
    expect(find.byType(SeriesDescriptionSkeleton), findsOneWidget);
    expect(find.byType(SeriesTagsSkeleton), findsOneWidget);

    // What is known already shows; only the rest waits.
    await pump(manga.copyWith(genre: ['Action']), loading: true);
    expect(find.byType(SeriesDescriptionSkeleton), findsOneWidget);
    expect(find.byType(SeriesTagsSkeleton), findsNothing);

    // A source without a description leaves no placeholder behind.
    await pump(manga, loading: false);
    expect(find.byType(SeriesDescriptionSkeleton), findsNothing);
    expect(find.byType(SeriesTagsSkeleton), findsNothing);
    // The library's connection check runs on a zero timer; let it fire.
    await tester.pump(Duration.zero);
  });

  test('a server series waits only while its details are fetched', () async {
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(false),
        mangaWithIdProvider(mangaId: 1).overrideWith(_NewManga.new),
        mangaChapterListProvider(mangaId: 1).overrideWith(_NoChapters.new),
      ],
    );
    addTearDown(container.dispose);
    final loading = seriesDetailsLoadingProvider(1);
    container.listen(loading, (_, _) {});
    final check = mangaChapterCheckProvider(mangaId: 1);
    container.listen(check, (_, _) {});
    await container.read(mangaWithIdProvider(mangaId: 1).future);
    expect(container.read(loading), isTrue);

    await container.read(mangaChapterListProvider(mangaId: 1).future);
    expect(container.read(loading), isFalse);
    container.read(check.notifier).set((
      state: ChapterCheckState.checking,
      count: 0,
    ));
    expect(container.read(loading), isTrue);
    container.read(check.notifier).set((
      state: ChapterCheckState.failed,
      count: 0,
    ));
    expect(container.read(loading), isFalse);
  });
}
