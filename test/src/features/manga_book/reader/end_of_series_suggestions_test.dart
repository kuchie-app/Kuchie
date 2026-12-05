import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/data/recommendations/recommendation_provider.dart';
import 'package:kuchie/src/features/manga_book/data/recommendations/recommendation_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/chapter_page_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/reader_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/paged_reader_viewport.dart';
import 'package:kuchie/src/features/manga_book/presentation/recommends/similar_manga_controller.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_test_fixtures.dart';

const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII=';

class _Manga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => testManga();
}

class _Trackers extends TrackerRepository {
  _Trackers()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );
  @override
  Future<void> trackProgress(int mangaId) async {}
}

class _Repo extends Fake implements MangaBookRepository {
  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) async {}
}

Future<void> _open(
  WidgetTester tester,
  ReaderMode mode, {
  bool enabled = true,
  List<MangaDto>? similar,
  List<String> elsewhere = const ['From elsewhere'],
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    DBKeys.readerMode.name: mode.index,
    DBKeys.recommendAfterLastChapter.name: enabled,
    DBKeys.pagedNavigationLayout.name:
        ReaderNavigationLayout.rightAndLeft.index,
  });
  final prefs = await SharedPreferences.getInstance();
  final dir = Directory.systemTemp.createTempSync('kuchie-suggestions-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final page = File('${dir.path}/0.png')
    ..writeAsBytesSync(base64Decode(_png1x1));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const ReaderScreen(mangaId: 1, chapterId: 1),
      ),
      GoRoute(
        path: '/manga/:id',
        builder: (_, state) =>
            Scaffold(body: Text('MANGA ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        mangaBookRepositoryProvider.overrideWithValue(_Repo()),
        libraryMangaListProvider.overrideWith((ref) async => const []),
        mangaWithIdProvider(mangaId: 1).overrideWith(_Manga.new),
        chapterProvider(
          chapterId: 1,
        ).overrideWithBuild((ref, _) => testChapter()),
        chapterPagesProvider(chapterId: 1).overrideWith(
          (ref) => ChapterPagesDto(
            chapter: ChapterPagesChapterDto(id: 1, pageCount: 1),
            pages: [page.uri.toString()],
          ),
        ),
        getNextAndPreviousChaptersProvider(
          mangaId: 1,
          chapterId: 1,
          readerScanlatorGroup: '',
        ).overrideWithValue((first: null, second: null)),
        trackerRepositoryProvider.overrideWithValue(_Trackers()),
        similarMangaProvider(1).overrideWith(
          (ref) async => (
            related: true,
            mangas:
                similar ??
                [testManga().copyWith(id: 7, title: 'From this source')],
          ),
        ),
        mangaRecommendationsProvider(1).overrideWithValue(
          AsyncData([
            for (final title in elsewhere)
              Recommendation(title: title, category: ''),
          ]),
        ),
      ],
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _turnPage(WidgetTester tester) async {
  await tester.timedDrag(
    find.byType(PagedReaderViewport),
    const Offset(-300, 0),
    const Duration(milliseconds: 80),
  );
  await _settle(tester);
}

void main() {
  testWidgets('the strip ends with the same source first, then the rest', (
    tester,
  ) async {
    await _open(tester, ReaderMode.webtoon);
    final source = find.text('From this source');
    final elsewhere = find.text('From elsewhere');
    expect(
      tester.getTopLeft(find.text("There's no next chapter")).dy,
      lessThan(tester.getTopLeft(source).dy),
    );
    expect(
      tester.getTopLeft(source).dy,
      lessThan(tester.getTopLeft(elsewhere).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a source that finds nothing leaves no empty list', (
    tester,
  ) async {
    await _open(tester, ReaderMode.webtoon, similar: const []);
    expect(find.text('More like this'), findsOneWidget);
    expect(find.text('From elsewhere'), findsOneWidget);
  });

  testWidgets('a title in both lists comes last in the second', (tester) async {
    await _open(
      tester,
      ReaderMode.webtoon,
      elsewhere: const ['From This Source!', 'From elsewhere'],
    );
    expect(
      tester.getTopLeft(find.text('From elsewhere')).dx,
      lessThan(tester.getTopLeft(find.text('From This Source!')).dx),
    );
  });

  testWidgets('landscape: the strip keeps its covers out of the notch', (
    tester,
  ) async {
    const notch = FakeViewPadding(left: 62, right: 62);
    tester.view
      ..padding = notch
      ..viewPadding = notch;
    await _open(tester, ReaderMode.webtoon, size: const Size(874, 402));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await _settle(tester);
    expect(
      tester.getTopLeft(find.text('From this source')).dx,
      greaterThanOrEqualTo(62),
    );
  });

  testWidgets('paged: one more page suggests, and a tap on it only opens it', (
    tester,
  ) async {
    await _open(tester, ReaderMode.singleHorizontalLTR);
    expect(find.text('From this source').hitTestable(), findsNothing);
    await _turnPage(tester);
    final card = find.text('From this source');
    expect(card.hitTestable(), findsOneWidget);
    // The card sits in the zone that otherwise turns back a page.
    await tester.tap(card);
    await _settle(tester);
    expect(find.text('MANGA 7'), findsOneWidget);
    GoRouter.of(tester.element(find.text('MANGA 7'))).pop();
    await _settle(tester);
    expect(card.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape: the lists sit under each other', (tester) async {
    await _open(
      tester,
      ReaderMode.singleHorizontalLTR,
      size: const Size(874, 402),
    );
    await _turnPage(tester);
    final source = tester.getTopLeft(find.text('From this source'));
    final elsewhere = tester.getTopLeft(find.text('From elsewhere'));
    expect(elsewhere.dx, source.dx);
    expect(elsewhere.dy, greaterThan(source.dy));
  });

  testWidgets('turned off, nothing follows the last page', (tester) async {
    await _open(tester, ReaderMode.webtoon, enabled: false);
    expect(find.text("There's no next chapter"), findsOneWidget);
    expect(find.text('From this source'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    await _open(tester, ReaderMode.singleHorizontalLTR, enabled: false);
    await _turnPage(tester);
    expect(find.text('From this source'), findsNothing);
  });
}
