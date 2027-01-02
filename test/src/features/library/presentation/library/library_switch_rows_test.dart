import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/domain/library_group.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/library_screen.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/offline/presentation/offline_view_loading.dart';
import 'package:kuchie/src/features/settings/presentation/syncyomi/data/syncyomi_settings_provider.dart';
import 'package:kuchie/src/features/sync/controller/series_sides.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../manga_book/reader/reader_test_fixtures.dart';

const _here = 200000000000001, _there = 7;

final _cover = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
    'WjR9awAAAABJRU5ErkJggg==',
  ),
);

late bool _byAnswer, _renamed;
late Completer<void> _series, _categories, _defaultId;

/// Whether the server's screens show.
class _Mode extends ServerMode {
  @override
  bool build() => false;

  @override
  bool get byAnswer => _byAnswer;

  void show({required bool server}) => state = server;
}

class _Categories extends CategoryController {
  @override
  Future<List<CategoryDto>?> build() async {
    final local = ref.watch(localLibraryActiveProvider);
    if (!local) await _categories.future;
    final list = [
      Fragment$CategoryDto(
        defaultCategory: false,
        id: 0,
        includeInDownload: Enum$IncludeOrExclude.UNSET,
        includeInUpdate: Enum$IncludeOrExclude.UNSET,
        name: _renamed && !local ? 'Tab there' : 'First',
        order: 0,
        mangas: Fragment$CategoryDto$mangas(totalCount: 1),
        meta: const [],
      ),
      Fragment$CategoryDto(
        defaultCategory: false,
        id: local ? 100000000000003 : 3,
        includeInDownload: Enum$IncludeOrExclude.UNSET,
        includeInUpdate: Enum$IncludeOrExclude.UNSET,
        name: 'Second',
        order: 1,
        mangas: Fragment$CategoryDto$mangas(totalCount: 1),
        meta: const [],
      ),
    ];
    markLibrarySide(list, local: local);
    return list;
  }
}

class _Sides extends Fake implements SeriesSides {
  @override
  Future<int> current(int mangaId) async => mangaId == _here ? _there : mangaId;
}

/// Each return of the server emptied the Library until its list was here.
void main() {
  late ProviderContainer container;

  Future<void> open(
    WidgetTester tester, {
    int groupType = LibraryGroup.byDefault,
  }) async {
    _byAnswer = true;
    _renamed = false;
    _series = Completer();
    _categories = Completer();
    _defaultId = Completer();
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      DBKeys.libraryGroupType.name: groupType,
    });
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        serverModeProvider.overrideWith(_Mode.new),
        localLibraryActiveProvider.overrideWith(
          (ref) => !ref.watch(serverModeProvider),
        ),
        seriesSidesProvider.overrideWithValue(_Sides()),
        localLibraryIndexProvider.overrideWith(
          (ref) async => LocalLibraryIndex(
            mangas: const [],
            categories: const [],
            series: const {},
            fallbackCovers: {_here: _cover},
            saved: const {},
          ),
        ),
        loggedInTrackersProvider.overrideWithValue(
          const AsyncData(<Fragment$TrackerDto>[]),
        ),
        updateRunningSocketProvider.overrideWithValue(
          const AsyncData<bool?>(null),
        ),
        failedUpdateCountProvider.overrideWithValue(const AsyncData(0)),
        syncYomiSettingsProvider.overrideWithValue(const AsyncData(null)),
        categoryControllerProvider.overrideWith(_Categories.new),
        defaultCategoryIdProvider.overrideWith((ref) async {
          if (!ref.watch(localLibraryActiveProvider)) await _defaultId.future;
          return 0;
        }),
        libraryMangaListProvider.overrideWith((ref) async {
          final local = ref.watch(localLibraryActiveProvider);
          if (!local) await _series.future;
          final second = Fragment$MangaDto$categories(
            nodes: [
              Fragment$MangaDto$categories$nodes(
                id: local ? 100000000000003 : 3,
              ),
            ],
          );
          final list = [
            testManga().copyWith(
              id: local ? _here : _there,
              title: local ? 'Harbor here' : 'Harbor there',
            ),
            for (var i = 1; i <= 40; i++)
              testManga().copyWith(
                id: (local ? _here : _there) + i,
                title: '${local ? 'Pier here' : 'Pier there'} $i',
                categories: second,
              ),
          ];
          markLibrarySide(list, local: local);
          return list;
        }),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const LibraryScreen(categoryId: 0),
          routes: [
            GoRoute(
              path: 'manga/:id',
              builder: (_, state) =>
                  Text('series ${state.pathParameters['id']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(' here'), findsWidgets);
  }

  List<String> piers(WidgetTester tester, String side) => [
    for (final text in tester.widgetList<Text>(
      find.textContaining('Pier $side'),
    ))
      text.data!.split(' ').last,
  ];

  Future<void> answers(WidgetTester tester) async {
    (container.read(serverModeProvider.notifier) as _Mode).show(server: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Not one frame without rows.
  Future<void> changes(WidgetTester tester) async {
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(OfflineViewLoading), findsNothing);
      expect(find.byType(MangaCoverGridTile), findsWidgets);
    }
  }

  void stays(WidgetTester tester) {
    expect(find.text('Harbor here'), findsOneWidget);
    expect(find.textContaining('First'), findsOneWidget);
    expect(find.byType(OfflineViewLoading), findsNothing);
    // The cover too: the server has none under this number.
    expect(
      tester
          .widget<MangaCoverGridTile>(
            find.ancestor(
              of: find.text('Harbor here'),
              matching: find.byType(MangaCoverGridTile),
            ),
          )
          .coverImage,
      _cover,
    );
  }

  for (final (first, then) in [
    ('the categories', 'the series'),
    ('the series', 'the categories'),
  ]) {
    testWidgets('its rows stay until $then follow $first', (tester) async {
      await open(tester);
      _renamed = true;
      _defaultId.complete();
      await answers(tester);
      stays(tester);
      (first == 'the series' ? _series : _categories).complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      stays(tester);
      (first == 'the series' ? _categories : _series).complete();
      await changes(tester);
      expect(find.text('Harbor there'), findsOneWidget);
      expect(find.textContaining('Tab there'), findsOneWidget);
      expect(find.text('Harbor here'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('the open category and its place stay, however numbered', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.textContaining('Second'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Its series are here already.
    expect(find.byType(OfflineViewLoading), findsNothing);
    final top = piers(tester, 'here');
    expect(top, isNotEmpty);
    await tester.drag(
      find.textContaining('Pier here').first,
      const Offset(0, -900),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final seen = piers(tester, 'here');
    expect(seen, isNotEmpty);
    expect(seen, isNot(contains(top.first)));

    await answers(tester);
    // In the same order.
    expect(piers(tester, 'here'), seen);
    _series.complete();
    _categories.complete();
    await changes(tester);
    expect(piers(tester, 'there'), isEmpty);
    _defaultId.complete();
    await changes(tester);
    expect(piers(tester, 'there'), seen);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('grouped by source, its rows stay in order too', (tester) async {
    await open(tester, groupType: LibraryGroup.bySource);
    final seen = piers(tester, 'here');
    expect(seen.length, greaterThan(2));
    // Not the order they came in.
    expect(seen.take(2), ['1', '10']);
    await answers(tester);
    expect(piers(tester, 'here'), seen);
    _series.complete();
    _categories.complete();
    _defaultId.complete();
    await changes(tester);
    expect(piers(tester, 'there'), seen);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('one tapped meanwhile opens as the server numbers it', (
    tester,
  ) async {
    await open(tester);
    await answers(tester);
    await tester.tap(find.text('Harbor here'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('series $_there'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the bar picks all, and its menu marks unread', (tester) async {
    await open(tester);
    await tester.tap(find.textContaining('Second'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.longPress(find.textContaining('Pier here').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    Finder inBar(Finder matching) => find.descendant(
      of: find.byType(SelectionActionBar),
      matching: matching,
    );
    expect(inBar(find.text('1')), findsOneWidget);
    await tester.tap(inBar(find.byTooltip('Select all')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(inBar(find.text('40')), findsOneWidget);
    expect(inBar(find.byTooltip('Mark as read')), findsOneWidget);
    expect(inBar(find.byTooltip('Mark as unread')), findsNothing);
    await tester.tap(inBar(find.byTooltip('More')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Mark as unread'), findsOneWidget);
    expect(find.text('Select all'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('none can be picked meanwhile', (tester) async {
    await open(tester);
    await answers(tester);
    await tester.longPress(find.text('Harbor here'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SelectionActionBar), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a server just connected may hold another library', (
    tester,
  ) async {
    await open(tester);
    _byAnswer = false;
    await answers(tester);
    expect(find.text('Harbor here'), findsNothing);
    expect(find.byType(OfflineViewLoading), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
