import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/library/presentation/library/category_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/library_sections_view.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Searching a long library kept the old scroll offset, so the first
/// results sat far above the screen.
void main() {
  testWidgets('a new search starts at its first result', (tester) async {
    final container = await _pump(tester);
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position().jumpTo(3000);
    await tester.pump();
    expect(position().pixels, 3000);

    container.read(libraryQueryProvider.notifier).update('a');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(position().pixels, 0);
  });

  testWidgets('unfolding and turning keep the series that was on top', (
    tester,
  ) async {
    const closed = Size(402, 874);
    await _pump(tester);
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(3000);
    await tester.pump();
    final top = _topSeries(tester);
    expect(top, greaterThan(10));

    Future<void> change(Size size) async {
      tester.view.physicalSize = size;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    int columns() {
      final tops = [
        for (final tile in find.byType(MangaCoverGridTile).evaluate())
          (tile.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
      ];
      return tops.where((y) => y == tops.last).length;
    }

    expect(columns(), 2);
    for (final size in const [
      Size(852, 883),
      closed,
      Size(874, 402),
      closed,
      Size(951, 669),
      closed,
    ]) {
      await change(size);
      if (size != closed) expect(columns(), greaterThan(2));
      expect(
        _topSeries(tester),
        closeTo(top, size == closed ? 0 : 5),
        reason: '$size',
      );
    }
  });

  testWidgets('unfolding keeps the series in the category it was read in, '
      'also when an earlier category has it too', (tester) async {
    await _pump(
      tester,
      home: const LibrarySectionsView(
        sections: [(id: 0, name: 'One'), (id: 1, name: 'Two')],
        byCategory: true,
      ),
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    // Both categories hold the same 80 series; stop in the second.
    for (var i = 0; i < 4; i++) {
      position.jumpTo(position.maxScrollExtent * .75);
      await tester.pump();
    }
    final top = _topSeries(tester, below: 40);
    final share = position.pixels / position.maxScrollExtent;
    expect(top, greaterThan(20));
    for (final size in const [Size(852, 883), Size(402, 874)]) {
      tester.view.physicalSize = size;
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final now = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(_topSeries(tester, below: 40), closeTo(top, 5), reason: '$size');
      expect(now.pixels / now.maxScrollExtent, closeTo(share, .08));
    }
  });
}

int _topSeries(WidgetTester tester, {double below = 0}) => [
  for (final tile in find.byType(MangaCoverGridTile).evaluate())
    if ((tile.renderObject! as RenderBox).localToGlobal(Offset.zero).dy >=
        below - 1)
      (tile.widget as MangaCoverGridTile).manga!.id,
].reduce((a, b) => a < b ? a : b);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Widget home = const CategoryMangaList(categoryId: 0),
}) async {
  tester.view.physicalSize = const Size(402, 874);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(const {});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      localLibraryActiveProvider.overrideWithValue(true),
      settledAccountAccessProvider.overrideWithValue(
        AccountAccess(capability: AccountCapability.unsupported),
      ),
      for (final category in [0, 1])
        categoryMangaListWithQueryAndFilterProvider(
          categoryId: category,
        ).overrideWith(_Many.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: home),
      ),
    ),
  );
  await tester.pump();
  return container;
}

class _Many extends CategoryMangaListWithQueryAndFilter {
  @override
  AsyncValue<List<MangaDto>?> build({required int categoryId}) =>
      AsyncData([for (var i = 1; i <= 80; i++) _manga(i)]);
}

Fragment$MangaDto _manga(int id) => Fragment$MangaDto(
  id: id,
  title: 'Series $id',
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
    downloadCount: 0,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 0,
  ),
);
