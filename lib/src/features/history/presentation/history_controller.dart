// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:flutter/scheduler.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../constants/db_keys.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../library/data/server_library_changes.dart';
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

/// What was read, in the Server's library or in this iPhone's ([local]).
/// Each keeps its own rows: after a switch the other one's series are not
/// here, so its rows had no cover and opened a page that never loaded.
@riverpod
class ReadingHistory extends _$ReadingHistory {
  @override
  Future<List<HistoryItemDto>?> build({required bool local}) async {
    // Local mode: this iPhone's history, in the same shape.
    if (local) {
      return (await ref.watch(localHistoryIndexProvider.future)).items;
    }
    // Back on the server: its rows show at once, and are read again.
    ref.listen(localLibraryActiveProvider, (_, away) {
      if (!away) ref.invalidateSelf();
    });
    // What was read on this iPhone reached the server.
    reloadOnServerLibraryChange(ref);
    final repository = ref.watch(historyRepositoryProvider);
    // Reading a file must not ask the server again: its rows join the ones
    // at hand.
    ref.listen(fileHistoryProvider, (_, files) {
      if (_fromServer != null && files.hasValue) state = AsyncData(_merged());
    });
    try {
      _fromServer = await repository.getReadingHistory();
      // The provider may be disposed during fetch; keepAlive requires a mounted ref.
      if (ref.mounted) ref.keepAlive();
      return _merged();
    } catch (_) {
      // Files read on this device show without the server.
      if (ref.mounted && state.value == null) {
        final files = await ref.read(fileHistoryProvider.future);
        if (ref.mounted && files.isNotEmpty) state = AsyncData(files);
      }
      rethrow;
    }
  }

  List<HistoryItemDto>? _fromServer;

  /// The server's rows and the imported files', newest first.
  List<HistoryItemDto> _merged() {
    final items = _fromServer ?? const <HistoryItemDto>[];
    final files = ref.mounted ? ref.read(fileHistoryProvider).value : null;
    if (files == null || files.isEmpty) return items;
    return [...items, ...files]
      ..sort((a, b) => _readTime(b).compareTo(_readTime(a)));
  }

  static int _readTime(HistoryItemDto item) =>
      item.readAt?.millisecondsSinceEpoch ?? 0;

  /// Off the screen at once; the store follows.
  void hide(Set<int> mangaIds) {
    final items = state.value;
    if (items == null) return;
    List<HistoryItemDto> without(List<HistoryItemDto> rows) => [
      for (final item in rows)
        if (!mangaIds.contains(item.mangaId)) item,
    ];
    if (_fromServer case final rows?) _fromServer = without(rows);
    state = AsyncData(without(items));
  }

  Future<void> refresh() async {
    if (local) {
      // The spinner stays until the new history is in and laid out, so the
      // list does not rebuild during the slide back.
      ref.invalidate(localHistoryIndexProvider);
      await future;
      await SchedulerBinding.instance.endOfFrame;
      return;
    }
    // Retain current items while the pull-to-refresh indicator shows progress.
    final result = await AsyncValue.guard(
      ref.read(historyRepositoryProvider).getReadingHistory,
    );
    if (!ref.mounted) return;
    final items = result.asData?.value;
    if (items == null) return;
    _fromServer = items;
    state = AsyncData(_merged());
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
  final history = readingHistoryProvider(
    local: ref.watch(localLibraryActiveProvider),
  );
  final historyItems = _asEntries(
    ref.watch(history).value ?? [],
    ref.watch(sourceGroupsProvider),
    ref.watch(libraryMangaListProvider).value ?? const [],
    ref.watch(combinedSeriesProvider),
  );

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
