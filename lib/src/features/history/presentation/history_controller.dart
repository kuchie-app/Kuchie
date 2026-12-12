// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../constants/db_keys.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../library/presentation/library/controller/library_manga_list.dart';
import '../../library/presentation/library/controller/source_groups.dart';
import '../../local_collection/data/local_history_bridge.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../manga_book/domain/manga/manga_model.dart';
import '../../manga_book/domain/manga/source_group.dart';
import '../data/graphql/__generated__/query.graphql.dart';
import '../data/history_repository.dart';
import '../domain/history_group.dart';
import '../domain/history_item.dart';

part 'history_controller.g.dart';

@riverpod
class ReadingHistory extends _$ReadingHistory {
  @override
  Future<List<HistoryItemDto>?> build() async {
    final inLibrary = ref.watch(historyFilterInLibraryProvider);
    // Local mode: this iPhone's history, in the same shape.
    if (ref.watch(localLibraryActiveProvider)) {
      final items = (await ref.watch(localHistoryIndexProvider.future)).items;
      return inLibrary == null
          ? items
          : [
              for (final item in items)
                if (item.manga.user.inLibrary == inLibrary) item,
            ];
    }
    final items = await ref
        .watch(historyRepositoryProvider)
        .getReadingHistory(inLibrary: inLibrary);
    // The provider may be disposed during fetch; keepAlive requires a mounted ref.
    if (ref.mounted) ref.keepAlive();
    return items;
  }

  /// Off the screen at once; the store follows.
  void hide(Set<int> mangaIds) {
    final items = state.value;
    if (items == null) return;
    state = AsyncData([
      for (final item in items)
        if (!mangaIds.contains(item.mangaId)) item,
    ]);
  }

  Future<void> refresh() async {
    if (ref.read(localLibraryActiveProvider)) {
      ref.invalidate(localHistoryIndexProvider);
      return;
    }
    // Retain current items while the pull-to-refresh indicator shows progress.
    final inLibrary = ref.read(historyFilterInLibraryProvider);
    final result = await AsyncValue.guard(
      () => ref
          .read(historyRepositoryProvider)
          .getReadingHistory(inLibrary: inLibrary),
    );
    if (!ref.mounted) return;
    final items = result.asData?.value;
    if (items != null) state = AsyncData(items);
  }
}

@riverpod
class MangaReadingHistory extends _$MangaReadingHistory {
  @override
  Future<List<HistoryItemDto>?> build({required int mangaId}) async {
    return ref
        .watch(historyRepositoryProvider)
        .getMangaReadingHistory(mangaId: mangaId);
  }

  Future<void> refresh() async {
    final result = await AsyncValue.guard(
      () => ref
          .read(historyRepositoryProvider)
          .getMangaReadingHistory(mangaId: mangaId),
    );
    if (ref.mounted) state = result;
  }
}

typedef HistoryFilter = ({
  bool? unfinishedSeries,
  bool? unread,
  bool? inLibrary,
});

const HistoryFilter kNoHistoryFilter = (
  unfinishedSeries: null,
  unread: null,
  inLibrary: null,
);

@riverpod
class HistoryFilterUnfinishedSeries extends _$HistoryFilterUnfinishedSeries
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.historyFilterUnfinishedSeries);
}

@riverpod
class HistoryFilterUnread extends _$HistoryFilterUnread
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.historyFilterUnread);
}

@riverpod
class HistoryFilterInLibrary extends _$HistoryFilterInLibrary
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.historyFilterInLibrary);
}

@riverpod
HistoryFilter historyFilter(Ref ref) => (
  unfinishedSeries: ref.watch(historyFilterUnfinishedSeriesProvider),
  unread: ref.watch(historyFilterUnreadProvider),
  inLibrary: ref.watch(historyFilterInLibraryProvider),
);

@riverpod
bool historyHasActiveFilters(Ref ref) =>
    ref.watch(historyFilterProvider) != kNoHistoryFilter;

/// null passes all rows, true keeps matches, false keeps non-matches.
bool historyItemMatchesFilter(HistoryItemDto item, HistoryFilter filter) {
  final unfinishedSeries = filter.unfinishedSeries;
  if (unfinishedSeries != null &&
      unfinishedSeries != (item.manga.user.unreadCount > 0)) {
    return false;
  }
  final unread = filter.unread;
  if (unread != null && unread != !item.user.isRead) return false;
  final inLibrary = filter.inLibrary;
  if (inLibrary != null && inLibrary != item.manga.user.inLibrary) return false;
  return true;
}

/// A combined series once, as its first source, with the chapter read last in
/// any of them. [items] come newest first.
List<HistoryItemDto> _asEntries(
  List<HistoryItemDto> items,
  Map<int, SourceGroup> groups,
  List<MangaDto> library,
  Map<String, CombinedSeries> combined,
) {
  if (groups.isEmpty) return items;
  final seen = <String>{};
  return [
    for (final item in items)
      if (groups[item.mangaId] case final group?) ...[
        if (seen.add(group.id))
          if (library.firstWhereOrNull(
                (manga) => manga.id == group.main.mangaId,
              )
              case final main?)
            item.copyWith(
              manga: item.manga.copyWith(
                title: main.title,
                thumbnailUrl: main.thumbnailUrl,
                thumbnailUrlLastFetched: main.thumbnailUrlLastFetched,
                meta: [
                  for (final meta in main.meta)
                    Fragment$HistoryChapterDto$manga$meta(
                      key: meta.key,
                      value: meta.value,
                    ),
                ],
                user: item.manga.user.copyWith(
                  unreadCount:
                      combined[group.id]?.unread ?? main.user.unreadCount,
                ),
              ),
            )
          else
            item,
      ] else
        item,
  ];
}

@riverpod
List<HistoryGroup> historyGroupedByDate(Ref ref) {
  final allItems = _asEntries(
    ref.watch(readingHistoryProvider).value ?? [],
    ref.watch(sourceGroupsProvider),
    ref.watch(libraryMangaListProvider).value ?? const [],
    ref.watch(combinedSeriesProvider),
  );
  final filter = ref.watch(historyFilterProvider);
  final historyItems = filter == kNoHistoryFilter
      ? allItems
      : allItems
            .where((item) => historyItemMatchesFilter(item, filter))
            .toList();

  if (historyItems.isEmpty) return [];

  final Map<String, List<HistoryItemDto>> groupedItems = {};

  for (final item in historyItems) {
    final groupKey = item.readDateGroupKey;
    groupedItems.putIfAbsent(groupKey, () => []).add(item);
  }

  final groups = groupedItems.entries.map((entry) {
    return HistoryGroup(title: entry.key, items: entry.value);
  }).toList();

  groups.sort((a, b) {
    final aDate = a.mostRecentReadDate;
    final bDate = b.mostRecentReadDate;

    if (aDate == null && bDate == null) return 0;
    if (aDate == null) return 1;
    if (bDate == null) return -1;

    return bDate.compareTo(aDate); // Most recent first
  });

  return groups;
}

@riverpod
List<HistoryGroup> filteredHistoryGroups(Ref ref) {
  final groups = ref.watch(historyGroupedByDateProvider);
  final searchQuery = ref.watch(historySearchQueryProvider);

  if (searchQuery.isBlank) return groups;

  final filteredGroups = groups
      .map((group) => group.filterByQuery(searchQuery))
      .where((group) => group.isNotEmpty)
      .toList();

  return filteredGroups;
}

@Riverpod(keepAlive: true)
class HistorySearchQuery extends _$HistorySearchQuery {
  @override
  String build() => '';

  void updateQuery(String query) {
    state = query;
  }

  void clearQuery() {
    state = '';
  }
}

@riverpod
class HistoryRetentionDays extends _$HistoryRetentionDays
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.historyRetentionDays);
}

@riverpod
class HistoryEnabled extends _$HistoryEnabled
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.historyEnabled);
}
