// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/library_manga_organizer.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/app_bottom_sheet.dart';
import 'package:kuchie/src/widgets/panel/panel_rows.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/device_screens.dart';

Fragment$CategoryDto _category(int id) => Fragment$CategoryDto(
  defaultCategory: false,
  id: id,
  includeInDownload: Enum$IncludeOrExclude.UNSET,
  includeInUpdate: Enum$IncludeOrExclude.UNSET,
  name: 'Category $id',
  order: id,
  mangas: Fragment$CategoryDto$mangas(totalCount: 0),
  meta: const [],
);

Fragment$MangaDto _manga(int id) => Fragment$MangaDto(
  id: id,
  title: 'Manga $id',
  chapters: Fragment$MangaDto$chapters(totalCount: 0),
  genre: ['Tag ${id % 400}', 'Tag ${id % 37}'],
  initialized: true,
  meta: const [],
  source: Fragment$MangaDto$source(
    displayName: 'Source ${id % 60}',
    iconUrl: '',
    id: '${id % 60}',
    contentWarning: Enum$ContentWarning.SAFE,
    lang: 'en',
    name: 'Source ${id % 60}',
    $extension: Fragment$MangaDto$source$extension(isObsolete: false),
  ),
  sourceId: '${id % 60}',
  status: id.isEven ? Enum$MangaStatus.ONGOING : Enum$MangaStatus.COMPLETED,
  categories: Fragment$MangaDto$categories(nodes: const []),
  trackRecords: Fragment$MangaDto$trackRecords(nodes: const []),
  updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
  url: '/manga/$id',
  user: Fragment$MangaDto$user(
    bookmarkCount: 0,
    downloadCount: 0,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 0,
  ),
);

class _Categories extends CategoryController {
  @override
  Future<List<CategoryDto>?> build() async => [
    for (var i = 1; i <= 200; i++) _category(i),
  ];
}

/// A library as large as one gets: 4,000 titles, 60 sources, 400 tags and 200
/// categories.
final _titles = [for (var i = 0; i < 4000; i++) _manga(i)];

void main() {
  late ProviderContainer container;

  Future<void> openPanel(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Locale locale = const Locale('en'),
    double textScale = 1,
    bool bold = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        loggedInTrackersProvider.overrideWithValue(
          const AsyncData(<Fragment$TrackerDto>[]),
        ),
        categoryControllerProvider.overrideWith(_Categories.new),
        libraryTagListProvider.overrideWithValue(
          AsyncData([for (var i = 0; i < 400; i++) 'Tag $i']),
        ),
        libraryMangaListProvider.overrideWith((ref) async => _titles),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              boldText: bold,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppBottomSheet<void>(
                  context: context,
                  toBottomEdge: true,
                  builder: (_) => const LibraryMangaOrganizer(inSheet: true),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  PanelRow row(WidgetTester tester, String title) => tester.widget<PanelRow>(
    find.byWidgetPredicate((w) => w is PanelRow && w.title == title),
  );

  testWidgets('the same height on every tab and inside a list', (tester) async {
    await openPanel(tester);
    final rect = tester.getRect(find.byType(AppSheetSurface));
    for (final tab in ['Sort', 'Display', 'Group', 'Filter']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(AppSheetSurface)), rect, reason: tab);
    }
    await tester.ensureVisible(find.text('Tags'));
    await tester.tap(find.text('Tags'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(AppSheetSurface)), rect);
  });

  testWidgets('the covers behind stay in sight while filtering', (
    tester,
  ) async {
    for (final MapEntry(key: device, value: size) in deviceScreens.entries) {
      await openPanel(tester, size: size);
      final panel = tester.getRect(find.byType(AppSheetSurface));
      final part = panel.height / size.height;
      // A phone on its side has room for the panel only.
      if (size.height < 500) {
        expect(part, greaterThan(.85), reason: device);
      } else {
        expect(part, lessThan(size.height < 600 ? .76 : .63), reason: device);
        expect(panel.height, greaterThan(400), reason: device);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Reset is there only while a filter is on', (tester) async {
    await openPanel(tester);
    expect(find.text('Reset'), findsNothing);
    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();
    expect(container.read(libraryMangaFilterUnreadProvider), isTrue);
    expect(find.text('Reset'), findsOneWidget);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(container.read(libraryMangaFilterUnreadProvider), isNull);
    expect(find.text('Reset'), findsNothing);
  });

  testWidgets('a tag is shown, hidden and left alone again by taps', (
    tester,
  ) async {
    await openPanel(tester);
    expect(row(tester, 'Tags').active, isFalse);
    await tester.ensureVisible(find.text('Tags'));
    await tester.tap(find.text('Tags'));
    await tester.pumpAndSettle();
    // Only what is on screen is built.
    expect(find.byType(PanelRow).evaluate().length, lessThan(30));

    Future<void> tap(String tag) async {
      await tester.tap(find.text(tag));
      await tester.pumpAndSettle();
    }

    await tap('Tag 1');
    expect(container.read(libraryFilterTagsProvider), isTrue);
    expect(container.read(libraryFilterTagsIncludeProvider), ['Tag 1']);
    await tap('Tag 1');
    expect(container.read(libraryFilterTagsIncludeProvider), isEmpty);
    expect(container.read(libraryFilterTagsExcludeProvider), ['Tag 1']);

    // Back to the filters, which name it.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(row(tester, 'Tags').active, isTrue);
    expect(row(tester, 'Tags').value, contains('Tag 1'));
    await tester.ensureVisible(find.text('Tags'));
    await tester.tap(find.text('Tags'));
    await tester.pumpAndSettle();
    await tap('Tag 1');
    expect(container.read(libraryFilterTagsExcludeProvider), isEmpty);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetSurface), findsNothing);
  });

  testWidgets('every category is one tap away and filters at once', (
    tester,
  ) async {
    await openPanel(tester);
    await tester.ensureVisible(find.text('Categories'));
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Category 2'));
    await tester.pumpAndSettle();
    expect(container.read(libraryFilterCategoriesProvider), isTrue);
    expect(container.read(libraryFilterCategoriesIncludeProvider), ['2']);
    await tester.tap(find.byType(PanelCheckRow).first);
    await tester.pumpAndSettle();
    expect(container.read(libraryFilterCategoriesProvider), isNot(isTrue));
  });

  Future<void> everyTab(WidgetTester tester, String reason) async {
    for (var tab = 0; tab < 4; tab++) {
      await tester.tap(find.byType(Tab).at(tab), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$reason, tab $tab');
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: device, value: size) in deviceScreens.entries) {
    testWidgets('fits $device, also with the largest text', (tester) async {
      for (final scale in const [1.0, 1.6, largestText]) {
        await openPanel(tester, size: size, textScale: scale, bold: scale > 1);
        await everyTab(tester, '$device ×$scale');
      }
    });
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits the smallest iPhone in $locale', (tester) async {
      await openPanel(
        tester,
        size: const Size(320, 568),
        locale: locale,
        textScale: 1.35,
      );
      await everyTab(tester, '$locale');
    });
  }
}
