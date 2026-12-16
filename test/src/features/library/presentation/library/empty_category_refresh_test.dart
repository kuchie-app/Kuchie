import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/category_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';

/// A category made in the web UI never showed: the empty category's
/// Refresh only sorted the list the app already had.
void main() {
  testWidgets('Refresh on an empty category asks the server again', (
    tester,
  ) async {
    var categoryAsks = 0;
    var libraryAsks = 0;
    _onCategoryAsk = () => categoryAsks++;
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(false),
        settledAccountAccessProvider.overrideWithValue(
          AccountAccess(capability: AccountCapability.unsupported),
        ),
        categoryControllerProvider.overrideWith(_CountedCategories.new),
        libraryMangaListProvider.overrideWith((ref) async {
          libraryAsks++;
          return const <MangaDto>[];
        }),
        categoryMangaListWithQueryAndFilterProvider(
          categoryId: 0,
        ).overrideWith(_EmptyCategory.new),
      ],
    );
    addTearDown(container.dispose);
    container.listen(categoryControllerProvider, (_, _) {});
    container.listen(libraryMangaListProvider, (_, _) {});
    await container.read(categoryControllerProvider.future);
    await container.read(libraryMangaListProvider.future);
    categoryAsks = 0;
    libraryAsks = 0;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CategoryMangaList(categoryId: 0)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No entries found in this category'), findsOneWidget);

    await tester.tap(find.text('Refresh'));
    await tester.pump();
    expect(categoryAsks, 1);
    expect(libraryAsks, 1);
  });

  testWidgets('an empty library points at Browse', (tester) async {
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(true),
        settledAccountAccessProvider.overrideWithValue(
          AccountAccess(capability: AccountCapability.unsupported),
        ),
        categoryMangaListWithQueryAndFilterProvider(
          categoryId: 0,
        ).overrideWith(_EmptyCategory.new),
      ],
    );
    addTearDown(container.dispose);
    final browse = const BrowseSourceRoute().location;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: CategoryMangaList(categoryId: 0)),
        ),
        GoRoute(path: browse, builder: (_, _) => const Text('Browse page')),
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
    await tester.pump();
    expect(find.text('Refresh'), findsOneWidget);
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();
    expect(find.text('Browse page'), findsOneWidget);
  });
}

void Function()? _onCategoryAsk;

class _CountedCategories extends CategoryController {
  @override
  Future<List<Fragment$CategoryDto>?> build() async {
    _onCategoryAsk?.call();
    return const [];
  }
}

class _EmptyCategory extends CategoryMangaListWithQueryAndFilter {
  @override
  AsyncValue<List<MangaDto>?> build({required int categoryId}) =>
      const AsyncData(<MangaDto>[]);
}
