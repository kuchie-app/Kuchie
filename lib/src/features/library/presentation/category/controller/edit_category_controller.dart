// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../l10n/local_text.dart';
import '../../../../../l10n/shown_names.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/network/graphql_errors.dart';
import '../../../../local_collection/data/local_catalog.dart';
import '../../../../local_collection/data/local_collection_platform.dart';
import '../../../../local_collection/data/local_collection_providers.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/data/local_preferences.dart';
import '../../../../offline/data/offline_read_fallback.dart';
import '../../../../offline/data/offline_repository.dart';
import '../../../../offline/data/server_reachability.dart';
import '../../../../sync/data/sync_state_store.dart';
import '../../../data/category_repository.dart';
import '../../../data/default_category.dart';
import '../../../data/server_library_changes.dart';
import '../../../domain/category/category_model.dart';
import '../../../domain/category/graphql/__generated__/fragment.graphql.dart';
import '../../library/controller/category_library_options.dart';
import '../../library/controller/library_controller.dart';
import '../../library/controller/library_grouping.dart';
import '../../library/controller/library_manga_list.dart';

part 'edit_category_controller.g.dart';

@riverpod
class CategoryController extends _$CategoryController {
  @override
  Future<List<CategoryDto>?> build() async {
    // Local mode: this iPhone's categories, in the same shape.
    if (ref.watch(localLibraryActiveProvider)) {
      // The category new titles go to, ticked as "Default category" in the
      // edit dialog like a server's.
      final chosen = ref.watch(libraryDefaultCategoryProvider);
      final categories = (await ref.watch(
        localLibraryIndexProvider.future,
      )).categories;
      final list = [
        for (final category in categories)
          category.id == localDefaultCategoryId
              ? category
              : category.copyWith(defaultCategory: category.id == chosen),
      ];
      markLibrarySide(list, local: true);
      return list;
    }
    reloadOnServerLibraryChange(ref);
    // Capture dependencies before awaiting: this provider may auto-dispose mid-build.
    final offlineDb = ref.watch(offlineReadDatabaseProvider);
    final viewOffline =
        ref.watch(viewOfflineNowProvider) ||
        ref.watch(serverUnreachableProvider);
    final categoryRepository = ref.watch(categoryRepositoryProvider);
    var sync = ref.read(offlineSyncProvider);
    int? defaultId;
    List<CategoryDto>? result;
    var servedFromCatalog = false;
    void mirrorCategories() {
      // Catalog responses are echoes and must not be mirrored back.
      if (sync != null &&
          result != null &&
          defaultId != null &&
          !servedFromCatalog) {
        unawaited(sync!.syncCategories(result, defaultCategoryId: defaultId));
      }
    }

    ref.listen(offlineSyncProvider, (_, next) {
      sync = next;
      mirrorCategories();
    });
    final defaultIdFuture = ref.watch(defaultCategoryIdProvider.future);
    defaultId = await defaultIdFuture.catchError((Object _) => null);
    result = await categoriesWithOfflineFallback(
      fetch: () => categoryRepository.getCategoryList(),
      db: offlineDb,
      offlineEnabled: offlineDb != null,
      offlineFirst: viewOffline,
      defaultCategoryId: defaultId,
      onCatalogServe: () => servedFromCatalog = true,
    );
    mirrorCategories();
    if (!servedFromCatalog && ref.mounted) _followServer(result, defaultId);
    if (result != null) markLibrarySide(result, local: false);
    return result;
  }

  /// This iPhone's copy of the library shows its tabs as the server does.
  void _followServer(List<CategoryDto>? categories, int? defaultId) {
    if (categories == null ||
        defaultId == null ||
        !ref.read(localCopyStandsByProvider) ||
        !ref.read(syncStateStoreProvider).keeps(KeepOnIphone.library)) {
      return;
    }
    unawaited(
      LocalPreferences.instance.followServerCategories(
        order: [
          for (final category in categories)
            if (category.id != defaultId) category.name,
        ],
        hidden: {
          for (final category in categories)
            if (category.isHidden)
              category.id == defaultId
                  ? LocalPreferences.defaultCategoryKey
                  : category.name,
        },
      ),
    );
  }

  /// This iPhone's categories go by name; the screen hands over numbers.
  String? _localName(int categoryId) => state.value
      ?.where((category) => category.id == categoryId)
      .firstOrNull
      ?.name;

  /// The edit dialog's "Default category" tick for this iPhone: the one
  /// category new titles go to. Unticking it goes back to asking.
  void _localDefault(int categoryId, {required bool? chosen, int? previousId}) {
    final notifier = ref.read(libraryDefaultCategoryProvider.notifier);
    final current = ref.read(libraryDefaultCategoryProvider);
    if (chosen ?? false) {
      notifier.update(categoryId);
    } else if (current != null &&
        (current == categoryId || current == previousId)) {
      notifier.update(
        chosen == null ? categoryId : DBKeys.libraryDefaultCategory.initial,
      );
    }
  }

  /// Applies a change to this iPhone's categories, then redraws every
  /// screen that lists them.
  Future<AsyncValue<void>> _localChange(
    Future<void> Function(LocalCatalog catalog) change,
  ) async {
    final link = ref.keepAlive();
    final response = await AsyncValue.guard(() async {
      final services = await ref.read(localCollectionServicesProvider.future);
      await change(services.catalog);
    });
    if (ref.mounted) {
      ref.invalidate(localLibraryIndexProvider);
      ref.invalidateSelf();
    }
    link.close();
    return response;
  }

  /// Draws [change] before it is saved, so a tap shows at once.
  void _show(List<CategoryDto> Function(List<CategoryDto> now) change) {
    final now = state.value;
    if (now == null) return;
    final next = change(now);
    markLibrarySide(next, local: ref.read(localLibraryActiveProvider));
    state = AsyncData(next);
  }

  Future<void> _sent = Future.value();
  int _sending = 0;

  /// Sends one change to the server after the ones before it. Their answers
  /// redraw the list once, when no later change is on its way: a quick second
  /// tap would jump back.
  Future<AsyncValue<T>> _send<T>(Future<T> Function() request) async {
    final link = ref.keepAlive();
    final before = _sent;
    _sending++;
    final answer = AsyncValue.guard(() async {
      await before;
      return request();
    });
    _sent = answer;
    final response = await answer;
    if (--_sending == 0 && ref.mounted) ref.invalidateSelf();
    link.close();
    return response;
  }

  Future<AsyncValue<void>> deleteCategory(int categoryId) async {
    final defaultId = ref.read(settledDefaultCategoryIdProvider);
    if (defaultId == null || categoryId == defaultId) {
      return AsyncError(
        StateError('Category cannot be modified'),
        StackTrace.current,
      );
    }
    if (ref.read(localLibraryActiveProvider)) {
      final name = _localName(categoryId);
      if (name == null) return const AsyncData(null);
      if (ref.read(libraryDefaultCategoryProvider) == categoryId) {
        ref
            .read(libraryDefaultCategoryProvider.notifier)
            .update(DBKeys.libraryDefaultCategory.initial);
      }
      _show(_without(categoryId));
      return _localChange((catalog) async {
        await catalog.deleteCategory(name);
        await LocalPreferences.instance.forgetCategory(name);
      });
    }
    final repository = ref.read(categoryRepositoryProvider);
    _show(_without(categoryId));
    return _send(() => repository.deleteCategory(categoryId: categoryId));
  }

  static List<CategoryDto> Function(List<CategoryDto>) _without(int id) =>
      (now) => [
        for (final category in now)
          if (category.id != id) category,
      ];

  Future<AsyncValue<void>> editCategory(
    int categoryId,
    CategoryUpdate category,
  ) async {
    final defaultId = ref.read(settledDefaultCategoryIdProvider);
    // Default keeps its name and place; updates and downloads can still skip
    // it.
    final named = category.name != null || category.$default != null;
    if (defaultId == null || named && categoryId == defaultId) {
      return AsyncError(
        StateError('Category cannot be modified'),
        StackTrace.current,
      );
    }
    if (ref.read(localLibraryActiveProvider)) {
      final from = _localName(categoryId);
      final to = category.name?.trim();
      if (from == null) return const AsyncData(null);
      if (to == null || to.isEmpty || to == from) {
        _localDefault(categoryId, chosen: category.$default);
        return const AsyncData(null);
      }
      // The new name is a new number; the default follows it.
      _localDefault(
        localCategoryId(to),
        chosen: category.$default,
        previousId: categoryId,
      );
      // A rename moves every member to the new name before the old one goes,
      // so sync records each step.
      return _localChange((catalog) async {
        await catalog.createCategory(to);
        await catalog.setCategoriesOf({
          for (final series in await catalog.list())
            if (series.categories.contains(from))
              series.id: [
                for (final name in series.categories) name == from ? to : name,
              ],
        });
        await catalog.deleteCategory(from);
        await LocalPreferences.instance.renameCategory(from, to);
      });
    }
    final categoryRepository = ref.read(categoryRepositoryProvider);
    _show(
      (now) => [
        for (final row in now)
          row.id == categoryId
              ? row.copyWith(
                  name: category.name ?? row.name,
                  defaultCategory: category.$default ?? row.defaultCategory,
                  includeInUpdate:
                      category.includeInUpdate ?? row.includeInUpdate,
                  includeInDownload:
                      category.includeInDownload ?? row.includeInDownload,
                )
              : row,
      ],
    );
    return _send(
      () => categoryRepository.editCategory(
        categoryId: categoryId,
        category: category,
      ),
    );
  }

  Future<AsyncValue<void>> createCategory(CategoryCreate category) async {
    if (ref.read(localLibraryActiveProvider)) {
      final response = await _localChange(
        (catalog) => catalog.createCategory(category.name),
      );
      if (response is! AsyncError) {
        _localDefault(
          localCategoryId(category.name.trim()),
          chosen: category.$default,
        );
      }
      return response;
    }
    final categoryRepository = ref.read(categoryRepositoryProvider);
    return _send(() => categoryRepository.createCategory(category: category));
  }

  Future<AsyncValue<void>> reorderCategory(int categoryId, int position) async {
    final defaultId = ref.read(settledDefaultCategoryIdProvider);
    if (defaultId == null || categoryId == defaultId) {
      return AsyncError(
        StateError('Category cannot be modified'),
        StackTrace.current,
      );
    }
    if (ref.read(localLibraryActiveProvider)) {
      // Default sits first at order 0, so a category's order is its place
      // among the others plus one.
      final names = [
        for (final category in state.value ?? const <CategoryDto>[])
          if (category.id != defaultId) category.name,
      ];
      final name = _localName(categoryId);
      if (name == null) return const AsyncData(null);
      names
        ..remove(name)
        ..insert((position - 1).clamp(0, names.length), name);
      return _localChange(
        (_) => LocalPreferences.instance.setCategoryOrder(names, dragged: true),
      );
    }
    final repository = ref.read(categoryRepositoryProvider);
    return _send(
      () => repository.reorderCategory(
        categoryId: categoryId,
        position: position,
      ),
    );
  }

  /// Sets server visibility online; offline changes affect only the device mirror until reconnect.
  Future<AsyncValue<CategoryVisibilityOutcome>> setHidden(
    int categoryId,
    bool hidden,
  ) async {
    _show(
      (now) => [
        for (final row in now)
          row.id == categoryId ? row.withHidden(hidden) : row,
      ],
    );
    if (ref.read(localLibraryActiveProvider)) {
      final name = categoryId == ref.read(settledDefaultCategoryIdProvider)
          ? LocalPreferences.defaultCategoryKey
          : _localName(categoryId);
      if (name == null) {
        return const AsyncData(CategoryVisibilityOutcome.synced);
      }
      final response = await _localChange(
        (_) => LocalPreferences.instance.setCategoryHidden(name, hidden),
      );
      return response.whenData((_) => CategoryVisibilityOutcome.synced);
    }
    // Capture dependencies before awaits because this provider auto-disposes.
    final repo = ref.read(categoryRepositoryProvider);
    final offlineDb = ref.read(offlineReadDatabaseProvider);
    return _send(() async {
      try {
        hidden
            ? await repo.setCategoryMeta(
                categoryId: categoryId,
                key: kCategoryHiddenMetaKey,
                value: 'true',
              )
            : await repo.deleteCategoryMeta(
                categoryId: categoryId,
                key: kCategoryHiddenMetaKey,
              );
        return CategoryVisibilityOutcome.synced;
      } catch (error) {
        // Unwrap OperationMessageException before classifying connection
        // errors. An unsynced category has no mirror row; report failure if
        // the change cannot persist.
        if (isConnectionError(
              error is OperationMessageException ? error.exception : error,
            ) &&
            offlineDb != null &&
            await offlineDb.setCategoryHidden(categoryId, hidden)) {
          return CategoryVisibilityOutcome.deviceOnly;
        }
        rethrow;
      }
    });
  }
}

/// Device-only changes last until the next server sync.
enum CategoryVisibilityOutcome { synced, deviceOnly }

@riverpod
List<CategoryDto>? categoryListQuery(Ref ref, {required String query}) {
  final categoryList = ref.watch(categoryControllerProvider).value;
  return categoryList
      ?.where((element) => (element.name.query(query)).ifNull())
      .toList();
}

@riverpod
AsyncValue<List<CategoryDto>?> nonZeroCategoryList(Ref ref) {
  final categoryList = ref.watch(categoryControllerProvider);
  // Offline counts measure downloads, so zero does not mean an empty category.
  final offline =
      ref.watch(viewOfflineNowProvider) || ref.watch(serverUnreachableProvider);
  if (offline) return categoryList;
  final defaultLookup = ref.watch(defaultCategoryIdProvider);
  // Unknown default (session expired) would filter out the empty Default category.
  if (!defaultLookup.isLoading && defaultLookup.value == null) {
    return categoryList;
  }
  final defaultId = defaultLookup.value;
  return categoryList.copyWithData(
    (_) => categoryList.value
        ?.where(
          (element) => element.id == defaultId || element.mangas.totalCount > 0,
        )
        .toList(),
  );
}

/// Non-empty library tabs, including hidden categories only when showHiddenCategories is enabled.
/// The edit screen uses the full category list so hidden categories can still be restored.
@riverpod
AsyncValue<List<CategoryDto>?> visibleCategoryList(Ref ref) {
  final categoryList = ref.watch(nonZeroCategoryListProvider);
  final showHidden = ref.watch(showHiddenCategoriesProvider).ifNull(false);
  return categoryList.copyWithData(
    (_) => categoryList.value
        ?.where((element) => showHidden || !element.isHidden)
        .toList(),
  );
}

/// Shown tabs; while filtering or searching, empty categories are dropped.
@riverpod
AsyncValue<List<CategoryDto>?> libraryShownCategoryList(Ref ref) {
  final base = _withFilesTab(ref, ref.watch(visibleCategoryListProvider));
  if (ref.watch(showEmptyCategoriesSearchProvider).ifNull(true)) return base;
  final searching =
      (ref.watch(libraryQueryDebouncedProvider)?.trim()).isNotBlank;
  if (!searching &&
      (ref.watch(useCategoryLibraryOptionsProvider) ||
          ref.watch(libraryFilterActiveCountProvider) == 0)) {
    return base;
  }
  final activeId = !searching
      ? null
      : libraryShowsAllCategorySections(ref)
      ? ref.watch(libraryVisibleSectionProvider)
      : ref.watch(libraryActiveCategoryProvider);
  return base.copyWithData((list) {
    if (list.isBlank) return list;
    final shown = list!.where((category) {
      if (activeId != null && category.id == activeId) return true;
      final filtered = ref
          .watch(
            categoryMangaListWithQueryAndFilterProvider(
              categoryId: category.id,
            ),
          )
          .value;
      return filtered == null || filtered.isNotEmpty;
    }).toList();
    if (shown.isNotEmpty) return shown;
    final defaultId = ref.watch(settledDefaultCategoryIdProvider);
    final fallback = list.where((category) => category.id == defaultId);
    return fallback.isNotEmpty ? fallback.toList() : list.sublist(0, 1);
  });
}

/// [categories] with the File tab last, once anything was imported. A
/// library of only files needs no empty Default tab before it.
AsyncValue<List<CategoryDto>?> _withFilesTab(
  Ref ref,
  AsyncValue<List<CategoryDto>?> categories,
) {
  final files = ref.watch(importedFilesProvider);
  if (files.isEmpty) return categories;
  final tab = filesTab(
    localTextIn(ref.watch(appTextsProvider).localeName, 'Files', 'File'),
    files.length,
  );
  return categories.copyWithData(
    (list) => list == null
        ? null
        : [
            if (list.length > 1 ||
                list.any((category) => category.mangas.totalCount > 0))
              ...list,
            tab,
          ],
  );
}
