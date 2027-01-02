import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/manga_page.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/source_manga_list_screen.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/kuchie_app.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../manga_book/reader/reader_test_fixtures.dart';

/// The page of a source is built differently on a phone and unfolded, and its
/// list started at the top again after each change.
void main() {
  for (final (name, glass, closed, others) in [
    ('Android foldable', false, const Size(443, 994), const [Size(852, 883)]),
    (
      'iPhone Duo',
      true,
      const Size(466, 678),
      const [Size(669, 951), Size(951, 669)],
    ),
    ('iPhone turned', true, const Size(402, 874), const [Size(874, 402)]),
  ]) {
    testWidgets('$name: the source page keeps its place', (tester) async {
      tester.view.physicalSize = closed;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      // In the frame the app gives it, which changes with the width.
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => detailNavigationPage(
              context,
              state,
              const SourceMangaListScreen(
                sourceId: '1',
                sourceType: SourceType.POPULAR,
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            toastProvider.overrideWithValue(null),
            sourceRepositoryProvider.overrideWithValue(_Sources()),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            scrollBehavior: const AppScrollBehavior(),
            builder: (_, child) =>
                AppleGlassScope(available: glass, child: child!),
            routerConfig: router,
          ),
        ),
      );
      await _frames(tester, 30);
      await tester.drag(
        find.byType(MangaCoverGridTile).first,
        const Offset(0, -500),
      );
      await _frames(tester, 30);
      await tester.dragFrom(
        Offset(closed.width / 2, closed.height * .8),
        const Offset(0, -400),
      );
      await _frames(tester, 30);
      final before = _shown(tester);
      expect(before.first, greaterThan(4));
      // The first one that is clear of the bars on top.
      final read = before[2];

      for (final size in [...others, closed, ...others, closed]) {
        tester.view.physicalSize = size;
        await _frames(tester, 20);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(_shown(tester), contains(read), reason: '$size');
        if (size == closed) expect(_shown(tester), before);
      }
    });
  }
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// The series with the middle of their cover on the screen, in order.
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

class _Sources extends Fake implements SourceRepository {
  @override
  Future<SourceDto?> getSource(String sourceId) async => null;

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) async => null;

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) async => Fragment$SourceMangaPage(
    hasNextPage: page < 4,
    mangas: [
      for (var id = page * 30 - 29; id <= page * 30; id++)
        testManga().copyWith(id: id, title: 'Series $id'),
    ],
  );
}
