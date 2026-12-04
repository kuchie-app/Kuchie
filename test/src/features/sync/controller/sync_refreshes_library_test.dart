import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/sync/controller/sync_controller.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine_provider.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The first sync makes the server's categories (Manhua, Manhwa) after the
/// library asked for them; it kept showing an empty Default with no tabs.
void main() {
  late ProviderContainer container;
  var categoryBuilds = 0;
  var libraryBuilds = 0;

  setUp(() async {
    _onCategoryBuild = () => categoryBuilds++;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        categoryControllerProvider.overrideWith(_CountedCategories.new),
        libraryMangaListProvider.overrideWith((ref) async {
          libraryBuilds++;
          return const [];
        }),
      ],
    );
    addTearDown(container.dispose);
    container.listen(syncControllerProvider, (_, _) {});
    container.listen(categoryControllerProvider, (_, _) {});
    container.listen(libraryMangaListProvider, (_, _) {});
    await container.read(categoryControllerProvider.future);
    await container.read(libraryMangaListProvider.future);
    // Only the asks after a cycle count.
    categoryBuilds = 0;
    libraryBuilds = 0;
  });

  Future<void> endCycle(SyncReport report) async {
    container.read(syncEngineProvider).onCycleEnd!(report);
    await container.read(categoryControllerProvider.future);
    await container.read(libraryMangaListProvider.future);
  }

  test('a cycle that sent changes asks the library again', () async {
    await endCycle(const SyncReport(SyncOutcome.synced, pushed: 3));
    expect(categoryBuilds, 1);
    expect(libraryBuilds, 1);
  });

  test('a cycle that sent nothing leaves the library alone', () async {
    await endCycle(const SyncReport(SyncOutcome.synced, pulled: 5));
    await endCycle(const SyncReport(SyncOutcome.unreachable));
    expect(categoryBuilds, 0);
    expect(libraryBuilds, 0);
  });
}

void Function()? _onCategoryBuild;

class _CountedCategories extends CategoryController {
  @override
  Future<List<Fragment$CategoryDto>?> build() async {
    _onCategoryBuild?.call();
    return const [];
  }
}
