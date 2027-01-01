import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/widgets/source_manga_display_view.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../manga_book/reader/reader_test_fixtures.dart';

CategoryDto _category(int id, String name) => Fragment$CategoryDto(
  defaultCategory: false,
  id: id,
  includeInDownload: Enum$IncludeOrExclude.UNSET,
  includeInUpdate: Enum$IncludeOrExclude.UNSET,
  name: name,
  order: id,
  mangas: Fragment$CategoryDto$mangas(totalCount: 0),
  meta: const [],
);

class _Categories extends CategoryController {
  @override
  Future<List<CategoryDto>?> build() async => [
    _category(0, 'Default'),
    _category(1, 'Reading'),
    _category(2, 'Later'),
  ];
}

class _Default extends LibraryDefaultCategory {
  _Default(this._value);
  final int _value;
  @override
  int? build() => _value;
}

class _ListMode extends SourceDisplayMode {
  @override
  DisplayMode? build() => DisplayMode.list;
}

class _Repo extends MangaBookRepository {
  _Repo()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final calls = <String>[];

  @override
  Future<List<int>> addMangasToLibrary(List<int> mangaIds) async {
    calls.add('add $mangaIds');
    return mangaIds;
  }

  @override
  Future<void> updateMangasCategories(
    List<int> mangaIds, {
    List<int> addTo = const [],
    List<int> removeFrom = const [],
    bool clearCategories = false,
  }) async => calls.add('file $mangaIds in $addTo not $removeFrom');
}

MangaDto _manga(int id, String title, {bool inLibrary = false}) {
  final manga = testManga();
  return manga.copyWith(
    id: id,
    title: title,
    user: manga.user.copyWith(inLibrary: inLibrary),
  );
}

/// A source's page with two new series and one already in the library, the
/// first and [others] selected.
Future<_Repo> _select(
  WidgetTester tester, {
  required int defaultCategory,
  List<String> others = const ['Birch'],
  Size size = const Size(402, 874),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final repo = _Repo();
  final controller = PagingController<int, MangaDto>(
    getNextPageKey: (state) => state.keys == null ? 1 : null,
    fetchPage: (_) async => [
      _manga(1, 'Aspen'),
      _manga(2, 'Birch'),
      _manga(3, 'Cedar', inLibrary: true),
    ],
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        toastProvider.overrideWithValue(null),
        mangaBookRepositoryProvider.overrideWithValue(repo),
        defaultCategoryIdProvider.overrideWith((ref) async => 0),
        categoryControllerProvider.overrideWith(_Categories.new),
        libraryDefaultCategoryProvider.overrideWith(
          () => _Default(defaultCategory),
        ),
        libraryMangaListProvider.overrideWith((ref) async => const []),
        sourceDisplayModeProvider.overrideWith(_ListMode.new),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SourceMangaDisplayView(
            controller: controller,
            sourceId: '1',
            sourceType: SourceType.POPULAR,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.longPress(find.text('Aspen'));
  await tester.pump();
  // The selection bar comes up from below.
  await tester.pump(const Duration(milliseconds: 300));
  for (final title in others) {
    await tester.tap(find.text(title));
    await tester.pump();
  }
  return repo;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('always ask: one question for the whole selection', (
    tester,
  ) async {
    final repo = await _select(tester, defaultCategory: -1);
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byTooltip('Add to library'));
    await _settle(tester);
    expect(repo.calls, isEmpty, reason: 'nothing before the answer');
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Add to library'),
      ),
    );
    await _settle(tester);
    expect(repo.calls, ['add [1, 2]', 'file [1, 2] in [2] not [1]']);
    expect(find.byTooltip('Add to library'), findsNothing);
  });

  testWidgets('an iPad has the same bar, under the list', (tester) async {
    const size = Size(834, 1194);
    final repo = await _select(tester, defaultCategory: 0, size: size);
    final bar = find.byType(SelectionActionBar);
    expect(bar, findsOneWidget);
    expect(tester.getRect(bar).bottom, size.height);
    expect(find.descendant(of: bar, matching: find.text('2')), findsOneWidget);
    expect(find.text('2 selected'), findsNothing);
    expect(find.text('Add to library'), findsNothing);
    expect(find.byTooltip('Add to library'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(bar, findsNothing);
    expect(repo.calls, isEmpty);
  });

  testWidgets('cancelled: nothing is added and the selection stays', (
    tester,
  ) async {
    final repo = await _select(tester, defaultCategory: -1);
    await tester.tap(find.byTooltip('Add to library'));
    await _settle(tester);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);
    expect(repo.calls, isEmpty);
    expect(find.text('2'), findsOneWidget);
    expect(find.byTooltip('Add to library'), findsOneWidget);
  });

  testWidgets('a chosen category is used without asking', (tester) async {
    final repo = await _select(tester, defaultCategory: 1);
    await tester.tap(find.byTooltip('Add to library'));
    await _settle(tester);
    expect(repo.calls, ['add [1, 2]', 'file [1, 2] in [1] not []']);
  });

  testWidgets('no category: added and left unfiled', (tester) async {
    final repo = await _select(tester, defaultCategory: 0);
    await tester.tap(find.byTooltip('Add to library'));
    await _settle(tester);
    expect(repo.calls, ['add [1, 2]']);
  });

  testWidgets('one already in the library keeps its categories', (
    tester,
  ) async {
    final repo = await _select(
      tester,
      defaultCategory: 1,
      others: ['Birch', 'Cedar'],
    );
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byTooltip('Add to library'));
    await _settle(tester);
    expect(repo.calls, ['add [1, 2]', 'file [1, 2] in [1] not []']);
  });
}
