import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/data/category_repository.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/offline/data/offline_cover_warmer.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/sync/controller/sync_controller.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine_provider.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The first sync makes the server's categories (Manhua, Manhwa) after the
/// library asked for them; it kept showing an empty Default with no tabs.
void main() {
  late ProviderContainer container;
  late _CountingRepository server;

  Future<void> open({required bool local}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    server = _CountingRepository();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWithValue(local),
        localLibraryIndexProvider.overrideWith(
          (ref) async => LocalLibraryIndex(
            mangas: const [],
            categories: const [],
            series: const {},
            fallbackCovers: const {},
            saved: const {},
          ),
        ),
        categoryRepositoryProvider.overrideWithValue(server),
        defaultCategoryIdProvider.overrideWith((ref) async => 0),
        offlineReadDatabaseProvider.overrideWithValue(null),
        offlineSyncProvider.overrideWithValue(null),
        offlineCoverWarmerProvider.overrideWith(_NoCovers.new),
      ],
    );
    addTearDown(container.dispose);
    container.listen(syncControllerProvider, (_, _) {});
    container.listen(categoryControllerProvider, (_, _) {});
    container.listen(libraryMangaListProvider, (_, _) {});
    await container.read(categoryControllerProvider.future);
    await container.read(libraryMangaListProvider.future);
    // Only the asks after a cycle count.
    server
      ..categoryAsks = 0
      ..libraryAsks = 0;
  }

  void cycleEnds(SyncReport report) {
    // The engine is made again once the credentials are read; the controller
    // follows it.
    container.read(syncControllerProvider);
    container.read(syncEngineProvider).onCycleEnd!(report);
  }

  Future<void> endCycle(SyncReport report) async {
    cycleEnds(report);
    await container.read(categoryControllerProvider.future);
    await container.read(libraryMangaListProvider.future);
  }

  test('a cycle that sent changes asks the library again', () async {
    await open(local: false);
    cycleEnds(const SyncReport(SyncOutcome.synced, pushed: 3));
    // What was on screen stays until the answers come.
    final categories = container.read(categoryControllerProvider);
    final library = container.read(libraryMangaListProvider);
    expect(categories.isRefreshing && categories.hasValue, isTrue);
    expect(library.isRefreshing && library.hasValue, isTrue);
    await container.read(categoryControllerProvider.future);
    await container.read(libraryMangaListProvider.future);
    expect(server.categoryAsks, 1);
    expect(server.libraryAsks, 1);
  });

  test('a cycle that sent nothing leaves the library alone', () async {
    await open(local: false);
    await endCycle(const SyncReport(SyncOutcome.synced, pulled: 5));
    await endCycle(const SyncReport(SyncOutcome.unreachable));
    expect(server.categoryAsks, 0);
    expect(server.libraryAsks, 0);
  });

  test('Local mode never asks the server', () async {
    await open(local: true);
    await endCycle(const SyncReport(SyncOutcome.synced, pushed: 3));
    expect(server.categoryAsks, 0);
    expect(server.libraryAsks, 0);
  });
}

class _CountingRepository extends Fake implements CategoryRepository {
  int categoryAsks = 0;
  int libraryAsks = 0;

  @override
  Future<List<CategoryDto>?> getCategoryList() async {
    categoryAsks++;
    return const [];
  }

  @override
  Future<List<MangaDto>?> getAllLibraryMangas({
    bool withFirstUnread = true,
  }) async {
    libraryAsks++;
    return const [];
  }
}

class _NoCovers extends OfflineCoverWarmer {
  @override
  Future<void> warmLibraryCovers(List<MangaDto> mangas) async {}
}
