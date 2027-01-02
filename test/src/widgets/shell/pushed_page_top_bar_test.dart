// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/presentation/library/combine_picker_screen.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_edit_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_notes_screen.dart';
import 'package:kuchie/src/features/settings/presentation/downloads/widgets/downloads_overview.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MangaDto _manga(int id, String title) => MangaDto.fromJson(
  localMangaJson(
    LocalSeries(id: 's$id', title: title, chapters: const []),
    id: id,
    categoryIds: const [],
  ),
);

class _Series extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async =>
      _manga(mangaId, 'Night Ferry');
}

void main() {
  /// Opens [page] on top of a series page, in the frame an iPad has.
  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(834, 1194);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final series = GlobalKey();
    final router = GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) => Scaffold(
            body: Column(
              children: [
                const DesktopTopBar(),
                Expanded(child: child),
              ],
            ),
          ),
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => TopBarSlot(
                key: series,
                minWidth: 500,
                content: const Text('Series page'),
                child: const Scaffold(),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          combinedChaptersProvider.overrideWith((ref) async => const {}),
          localLibraryActiveProvider.overrideWithValue(false),
          mangaWithIdProvider(mangaId: 1).overrideWith(_Series.new),
          libraryMangaListProvider.overrideWith(
            (ref) async => [_manga(1, 'Night Ferry'), _manga(2, 'Lantern')],
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Series page'), findsOneWidget);
    Navigator.of(
      series.currentContext!,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    await tester.pumpAndSettle();
  }

  Finder inBar(Finder finder) =>
      find.descendant(of: find.byType(DesktopTopBar), matching: finder);

  final iPad = TargetPlatformVariant.only(TargetPlatform.iOS);
  for (final (title, page, close) in [
    ('Edit info', const MangaEditScreen(mangaId: 1), find.byTooltip('Close')),
    (
      'Edit notes',
      const MangaNotesScreen(
        mangaId: 1,
        seriesTitle: 'Night Ferry',
        initialNotes: 'Kept',
        existingMetas: {},
      ),
      find.byType(IconButton),
    ),
    (
      'Combine with',
      const CombinePickerScreen(mangaId: 1, title: 'Night Ferry'),
      find.byTooltip('Back'),
    ),
    (
      'Recently Downloaded',
      RecentlyDownloadedPage(load: () async => const []),
      find.byTooltip('Back'),
    ),
  ]) {
    testWidgets('"$title" has one bar on an iPad, and closes from it', (
      tester,
    ) async {
      await open(tester, page);

      expect(inBar(find.text(title)), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Series page'), findsNothing);

      await tester.tap(inBar(close).first);
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(inBar(find.text('Series page')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: iPad);
  }

  testWidgets('the search of "Combine with" opens in that bar', (tester) async {
    await open(
      tester,
      const CombinePickerScreen(mangaId: 1, title: 'Night Ferry'),
    );
    await tester.tap(inBar(find.byTooltip('Search your library')));
    await tester.pumpAndSettle();
    final field = inBar(find.byType(EditableText));
    expect(field, findsOneWidget);
    expect(inBar(find.text('Combine with')), findsNothing);
    await tester.enterText(field, 'nothing like it');
    await tester.pumpAndSettle();
    expect(find.text('Lantern'), findsNothing);
    await tester.enterText(field, 'lan');
    await tester.pumpAndSettle();
    expect(find.text('Lantern'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: iPad);
}
