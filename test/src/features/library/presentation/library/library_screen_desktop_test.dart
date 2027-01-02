// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/domain/library_group.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_grouping.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/library_screen.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/desktop_library_toolbar.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/persistent_search_bar/persistent_search_bar.dart';
import 'package:kuchie/src/features/settings/presentation/syncyomi/data/syncyomi_settings_provider.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/kuchie_app.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Fragment$CategoryDto _category(int id, String name) => Fragment$CategoryDto(
  defaultCategory: false,
  id: id,
  includeInDownload: Enum$IncludeOrExclude.UNSET,
  includeInUpdate: Enum$IncludeOrExclude.UNSET,
  name: name,
  order: id,
  mangas: Fragment$CategoryDto$mangas(totalCount: 0),
  meta: const [],
);

Fragment$MangaDto _manga(int id, String title) => Fragment$MangaDto(
  id: id,
  title: title,
  thumbnailUrl: null,
  chapters: Fragment$MangaDto$chapters(totalCount: 4),
  genre: const [],
  initialized: true,
  meta: const [],
  sourceId: '1',
  status: Enum$MangaStatus.ONGOING,
  categories: Fragment$MangaDto$categories(nodes: const []),
  trackRecords: Fragment$MangaDto$trackRecords(nodes: const []),
  updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
  url: '/manga/$id',
  user: Fragment$MangaDto$user(
    bookmarkCount: 0,
    downloadCount: 1,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 2,
  ),
);

/// Pumps the real [LibraryScreen] with two empty categories by default. Phone
/// widths take the legacy app bar; desktop widths take the toolbar + tab strip.
Future<ProviderContainer> _pumpLibrary(
  WidgetTester tester, {
  required Size surface,
  bool withManga = false,
  bool glass = false,
  List<Fragment$CategoryDto>? categories,
}) async {
  final visibleCategories =
      categories ?? [_category(1, 'One'), _category(2, 'Two')];
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      // Never hit the network in widget tests.
      loggedInTrackersProvider.overrideWithValue(
        const AsyncData(<Fragment$TrackerDto>[]),
      ),
      updateRunningSocketProvider.overrideWithValue(
        const AsyncData<bool?>(null),
      ),
      failedUpdateCountProvider.overrideWithValue(const AsyncData(0)),
      syncYomiSettingsProvider.overrideWithValue(const AsyncData(null)),
      settledDefaultCategoryIdProvider.overrideWithValue(1),
      nonZeroCategoryListProvider.overrideWithValue(
        AsyncData(visibleCategories),
      ),
      visibleCategoryListProvider.overrideWithValue(
        AsyncData(visibleCategories),
      ),
      categoryMangaListProvider.overrideWith(
        (ref, categoryId) async => <Fragment$MangaDto>[],
      ),
      // The sticky search bar gates on the whole-library list being loaded.
      libraryMangaListProvider.overrideWith(
        (ref) async => [
          for (var i = 1; i <= 30; i++)
            if (withManga) _manga(i, 'Alpha $i'),
        ],
      ),
      categoryMangaListWithQueryAndFilterProvider(
        categoryId: 1,
      ).overrideWithValue(
        AsyncData([
          for (var i = 1; i <= 30; i++)
            if (withManga) _manga(i, 'Alpha $i'),
        ]),
      ),
      categoryMangaListWithQueryAndFilterProvider(
        categoryId: 2,
      ).overrideWithValue(
        AsyncData([
          for (var i = 1; i <= 30; i++)
            if (withManga) _manga(100 + i, 'Beta $i'),
        ]),
      ),
    ],
  );
  addTearDown(container.dispose);
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('window_manager'), (
        call,
      ) async {
        if (call.method == 'isMaximized') return false;
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
  );
  // As the tab's own navigator does in the app, the page outlives its frame.
  final page = LibraryScreen(key: GlobalKey(), categoryId: 1);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        scrollBehavior: const AppScrollBehavior(),
        builder: (_, child) => AppleGlassScope(available: glass, child: child!),
        // Native desktop draws the toolbar in the shell bar above the
        // page; narrower surfaces keep the page on its own.
        home: Builder(
          builder: (context) => showsMergedTopBar(context)
              ? Scaffold(
                  body: Column(
                    children: [
                      const DesktopTopBar(),
                      Expanded(child: page),
                    ],
                  ),
                )
              : page,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 32));
  }
}

/// The numbers of the series with the middle of their cover on the screen.
List<int> _shown(WidgetTester tester) {
  final screen = Offset.zero & tester.view.physicalSize;
  return [
    for (final tile in find.byType(MangaCoverGridTile).evaluate())
      if (screen.contains(
        (tile.renderObject! as RenderBox).localToGlobal(
          tile.size!.center(Offset.zero),
        ),
      ))
        (tile.widget as MangaCoverGridTile).manga!.id,
  ]..sort();
}

void main() {
  group('LibraryScreen responsive header', () {
    testWidgets('desktop shows the toolbar, phone keeps the AppBar', (
      tester,
    ) async {
      await _pumpLibrary(tester, surface: const Size(1400, 980));

      expect(tester.takeException(), isNull);
      expect(find.byType(DesktopLibraryToolbar), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Library'), findsNothing);
      // Both categories fit: the strip shows them, no More control.
      expect(find.text('One', findRichText: true), findsOneWidget);
      expect(find.text('Two', findRichText: true), findsOneWidget);
      expect(find.textContaining('More (', findRichText: true), findsNothing);

      // Crossing the breakpoint re-renders the same screen as the phone
      // layout, so both branches are checked without remounting the tree.
      tester.view.physicalSize = const Size(412, 800);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(DesktopLibraryToolbar), findsNothing);
      expect(find.widgetWithText(AppBar, 'Library'), findsOneWidget);
    });

    // On its way open or closed a foldable swaps the frame around the lists.
    for (final (device, glass, closed, open) in [
      ('Android', false, const Size(443, 994), const [Size(852, 883)]),
      (
        'iPhone Duo',
        true,
        const Size(466, 678),
        const [Size(669, 951), Size(951, 669)],
      ),
    ]) {
      for (final (name, style, group, searchField) in const [
        ('tabs', LibraryGroupStyle.tabs, LibraryGroup.byDefault, false),
        ('headers', LibraryGroupStyle.headers, LibraryGroup.byDefault, false),
        ('one group', LibraryGroupStyle.tabs, LibraryGroup.ungrouped, false),
        ('search field', LibraryGroupStyle.tabs, LibraryGroup.byDefault, true),
        ('both', LibraryGroupStyle.tabs, LibraryGroup.ungrouped, true),
      ]) {
        testWidgets(
          '$device: folding keeps the place in the library ($name)',
          (tester) async {
            final container = await _pumpLibrary(
              tester,
              surface: closed,
              withManga: true,
              glass: glass,
            );
            container.read(libraryGroupStyleKeyProvider.notifier).update(style);
            container.read(libraryGroupTypeProvider.notifier).update(group);
            container
                .read(libraryPersistentSearchBarProvider.notifier)
                .update(searchField);
            await _frames(tester);
            final start = _shown(tester);
            // Far enough that even the open screen would not show it from the top.
            for (var i = 0; i < 5; i++) {
              await tester.dragFrom(
                Offset(closed.width / 2, closed.height * .75),
                const Offset(0, -400),
              );
              await _frames(tester);
            }
            final before = _shown(tester);
            expect(before.where(start.contains), isEmpty);
            // One that is clear of the bars on top.
            final read = before[before.length ~/ 2];
            for (final size in [...open, closed, ...open, closed]) {
              tester.view.physicalSize = size;
              await _frames(tester);
              expect(tester.takeException(), isNull, reason: '$size');
              expect(_shown(tester), contains(read), reason: '$size');
            }
          },
          variant: TargetPlatformVariant.only(
            glass ? TargetPlatform.iOS : TargetPlatform.android,
          ),
        );
      }
    }

    testWidgets('desktop keeps the top bar search with no visible categories', (
      tester,
    ) async {
      await _pumpLibrary(
        tester,
        surface: const Size(1400, 980),
        categories: const [],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('No visible categories'), findsOneWidget);
      expect(find.text('Search title or author...'), findsOneWidget);
    });
  });
}
