import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/category_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../manga_book/reader/reader_test_fixtures.dart';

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

class _Local extends Notifier<bool> {
  @override
  bool build() => false;

  void show({required bool local}) => state = local;
}

final _local = NotifierProvider<_Local, bool>(_Local.new);

class _Two extends CategoryMangaListWithQueryAndFilter {
  @override
  AsyncValue<List<MangaDto>?> build({required int categoryId}) => AsyncData([
    for (final id in [1, 2])
      testManga().copyWith.call(id: id, title: 'Series $id'),
  ]);
}

class _Repo extends Fake implements MangaBookRepository {
  final moved = <List<int>>[];

  @override
  Future<void> updateMangasCategories(
    List<int> mangaIds, {
    List<int> addTo = const [],
    List<int> removeFrom = const [],
    bool clearCategories = false,
  }) async => moved.add(mangaIds);
}

/// The other side numbers its series otherwise: what was picked before the
/// switch would act on nothing, or say "2 selected" with none marked.
void main() {
  testWidgets('a selection ends when the server falls silent', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWith((ref) => ref.watch(_local)),
        settledAccountAccessProvider.overrideWithValue(
          AccountAccess(capability: AccountCapability.unsupported),
        ),
        categoryMangaListWithQueryAndFilterProvider(
          categoryId: 0,
        ).overrideWith(_Two.new),
      ],
    );
    addTearDown(container.dispose);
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
    await tester.longPress(find.text('Series 1'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SelectionActionBar), findsOneWidget);

    container.read(_local.notifier).show(local: true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SelectionActionBar), findsNothing);
    expect(selectionBarsShown.value, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a selection outlives a cancelled question', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final repo = _Repo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryActiveProvider.overrideWithValue(false),
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: AccountCapability.unsupported),
          ),
          settledDefaultCategoryIdProvider.overrideWithValue(0),
          mangaBookRepositoryProvider.overrideWithValue(repo),
          categoryControllerProvider.overrideWithBuild(
            (ref, _) => [_category(0, 'Default'), _category(1, 'Later')],
          ),
          categoryMangaListWithQueryAndFilterProvider(
            categoryId: 0,
          ).overrideWith(_Two.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CategoryMangaList(categoryId: 0)),
        ),
      ),
    );
    await tester.pump();
    await tester.longPress(find.text('Series 1'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Series 2'));
    await tester.pump(const Duration(seconds: 1));

    Future<void> ask() async {
      await tester.tap(find.byTooltip('Set categories'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2 series'), findsOneWidget);
    }

    await ask();
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 1));
    expect(repo.moved, isEmpty);
    expect(find.byType(SelectionActionBar), findsOneWidget);

    await ask();
    await tester.tap(find.text('Later'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(repo.moved, [
      [1, 2],
    ]);
    expect(find.byType(SelectionActionBar), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
