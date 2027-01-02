import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/library_manga_grid_view.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:kuchie/src/widgets/manga_cover/list/manga_cover_list_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The library opens as Compact grid until a Display mode is chosen, the
/// same mode the setting shows as chosen.
void main() {
  Future<void> pump(WidgetTester tester, Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryActiveProvider.overrideWithValue(false),
          libraryRowsLocalProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                LibraryMangaSliver(items: [_manga(1)], onOpen: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('no saved display mode draws the compact grid', (tester) async {
    await pump(tester, {});
    final tile = tester.widget<MangaCoverGridTile>(
      find.byType(MangaCoverGridTile),
    );
    expect(tile.titleBelow, isFalse);
    expect(tile.showTitle, isTrue);
    expect(find.byType(MangaCoverListTile), findsNothing);
  });

  testWidgets('a saved List still draws the list', (tester) async {
    await pump(tester, {'flutter.libraryDisplayMode': DisplayMode.list.index});
    expect(find.byType(MangaCoverListTile), findsOneWidget);
    expect(find.byType(MangaCoverGridTile), findsNothing);
  });

  test('the library default is Compact grid', () {
    expect(DBKeys.libraryDisplayMode.initial, DisplayMode.grid);
  });
}

Fragment$MangaDto _manga(int id) => Fragment$MangaDto(
  id: id,
  title: 'Manga $id',
  chapters: Fragment$MangaDto$chapters(totalCount: 0),
  genre: const [],
  initialized: true,
  meta: const [],
  sourceId: '1',
  status: Enum$MangaStatus.ONGOING,
  categories: Fragment$MangaDto$categories(nodes: const []),
  trackRecords: Fragment$MangaDto$trackRecords(nodes: const []),
  updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
  url: 'https://example.com/manga/$id',
  user: Fragment$MangaDto$user(
    bookmarkCount: 0,
    downloadCount: 0,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 0,
  ),
);
