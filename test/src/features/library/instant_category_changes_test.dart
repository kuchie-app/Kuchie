import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/data/category_repository.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/offline/data/server_reachability.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/update_categories_dialog.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';

CategoryDto _category(int id, {int? order}) => CategoryDto(
  id: id,
  name: id == 0 ? 'Default' : 'Shelf $id',
  order: order ?? id,
  defaultCategory: false,
  includeInDownload: Enum$IncludeOrExclude.UNSET,
  includeInUpdate: Enum$IncludeOrExclude.UNSET,
  mangas: Fragment$CategoryDto$mangas(totalCount: 1),
  meta: const [],
);

/// A server that answers when told to.
class _SlowServer implements CategoryRepository {
  List<CategoryDto> categories = [for (var i = 0; i < 40; i++) _category(i)];
  final asked = <String>[];
  var answers = Completer<void>();
  var refuses = false;
  var reads = 0;

  Future<void> _take(String what, void Function() change) async {
    asked.add(what);
    await answers.future;
    if (refuses) throw StateError('refused');
    change();
  }

  void _edit(int id, CategoryDto Function(CategoryDto) edit) => categories = [
    for (final row in categories) row.id == id ? edit(row) : row,
  ];

  @override
  Future<List<CategoryDto>?> getCategoryList() async {
    reads++;
    return categories;
  }

  @override
  Future<void> setCategoryMeta({
    required int categoryId,
    required String key,
    required String value,
  }) => _take(
    'hide $categoryId',
    () => _edit(categoryId, (row) => row.withHidden(true)),
  );

  @override
  Future<void> deleteCategoryMeta({
    required int categoryId,
    required String key,
  }) => _take(
    'show $categoryId',
    () => _edit(categoryId, (row) => row.withHidden(false)),
  );

  @override
  Future<void> deleteCategory({required int categoryId}) => _take(
    'delete $categoryId',
    () => categories = [
      for (final row in categories)
        if (row.id != categoryId) row,
    ],
  );

  @override
  Future<void> editCategory({
    required int categoryId,
    required CategoryUpdate category,
  }) => _take(
    'edit $categoryId',
    () => _edit(
      categoryId,
      (row) => row.copyWith(
        name: category.name ?? row.name,
        includeInUpdate: category.includeInUpdate ?? row.includeInUpdate,
      ),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _SlowServer server;
  late ProviderContainer container;

  setUp(() async {
    server = _SlowServer();
    container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(false),
        settledDefaultCategoryIdProvider.overrideWithValue(0),
        defaultCategoryIdProvider.overrideWith((ref) async => 0),
        viewOfflineNowProvider.overrideWithValue(false),
        serverUnreachableProvider.overrideWithValue(false),
        offlineReadDatabaseProvider.overrideWithValue(null),
        offlineSyncProvider.overrideWithValue(null),
        categoryRepositoryProvider.overrideWithValue(server),
        toastProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
  });

  List<CategoryDto> shown() =>
      container.read(categoryControllerProvider).value ?? const [];
  CategoryDto row(int id) => shown().singleWhere((row) => row.id == id);
  Future<CategoryController> open() async {
    container.listen(categoryControllerProvider, (_, _) {});
    await container.read(categoryControllerProvider.future);
    return container.read(categoryControllerProvider.notifier);
  }

  test('hiding, deleting and editing show before the server answers', () async {
    final controller = await open();
    final done = [
      controller.setHidden(3, true),
      controller.deleteCategory(4),
      controller.editCategory(5, CategoryUpdate(name: 'Renamed')),
    ];
    expect(row(3).isHidden, isTrue);
    expect(shown().map((row) => row.id), isNot(contains(4)));
    expect(row(5).name, 'Renamed');

    server.answers.complete();
    await Future.wait(done);
    await container.read(categoryControllerProvider.future);
    expect(server.asked, ['hide 3', 'delete 4', 'edit 5']);
    // One new list for all three.
    expect(server.reads, 2);
    expect(row(3).isHidden, isTrue);
    expect(row(5).name, 'Renamed');
  });

  test('two quick taps end where the second one left it', () async {
    final controller = await open();
    final done = [
      controller.setHidden(3, true),
      controller.setHidden(3, false),
    ];
    final seen = <bool>[];
    container.listen(
      categoryControllerProvider,
      (_, _) => seen.add(row(3).isHidden),
    );
    expect(row(3).isHidden, isFalse);
    server.answers.complete();
    await Future.wait(done);
    await container.read(categoryControllerProvider.future);
    expect(server.asked, ['hide 3', 'show 3']);
    expect(seen, everyElement(isFalse));
  });

  test('a refused change goes back and says so', () async {
    final controller = await open();
    server.refuses = true;
    final done = controller.deleteCategory(4);
    expect(shown().map((row) => row.id), isNot(contains(4)));
    server.answers.complete();
    expect(await done, isA<AsyncError<void>>());
    await container.read(categoryControllerProvider.future);
    expect(shown().map((row) => row.id), contains(4));
  });

  testWidgets('the update categories close at once and save every one', (
    tester,
  ) async {
    await tester.runAsync(open);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const UpdateCategoriesDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Default too: the server lets updates skip it.
    for (final name in ['Default', 'Shelf 1', 'Shelf 2']) {
      await tester.tap(find.text(name));
    }
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateCategoriesDialog), findsNothing);
    for (final id in [0, 1, 2]) {
      expect(row(id).includeInUpdate, Enum$IncludeOrExclude.INCLUDE);
    }
    await tester.runAsync(() async {
      server.answers.complete();
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
    expect(server.asked, ['edit 0', 'edit 1', 'edit 2']);
    for (final id in [0, 1, 2]) {
      expect(row(id).includeInUpdate, Enum$IncludeOrExclude.INCLUDE);
    }
  });
}
