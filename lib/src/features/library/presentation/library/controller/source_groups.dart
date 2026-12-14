// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../../../manga_book/domain/chapter/chapter_model.dart';
import '../../../../manga_book/domain/chapter/merged_chapters.dart';
import '../../../../manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../../../manga_book/domain/manga/manga_edits.dart';
import '../../../../manga_book/domain/manga/manga_model.dart';
import '../../../../manga_book/domain/manga/source_group.dart';
import '../../../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../../../offline/data/offline_read_fallback.dart';
import '../../../../offline/data/offline_repository.dart';
import '../../../../offline/data/server_reachability.dart';
import 'library_manga_list.dart';

/// Links changed here and not yet in the library list, so combining and
/// splitting show at once.
class SourceLinkChanges extends Notifier<Map<int, SourceLink?>> {
  @override
  Map<int, SourceLink?> build() {
    // The other mode numbers its series differently.
    ref.watch(localLibraryActiveProvider);
    return const {};
  }

  /// Shows [links] now and saves them; false puts everything back.
  Future<bool> save(Map<int, SourceLink?> links) async {
    final container = ref.container;
    final repository = ref.read(mangaBookRepositoryProvider);
    final library =
        ref.read(libraryMangaListProvider).value ?? const <MangaDto>[];
    final before = {
      for (final manga in library)
        if (links.containsKey(manga.id))
          manga.id: state.containsKey(manga.id)
              ? state[manga.id]
              : sourceLinkOf(manga),
    };
    Map<String, String?> meta(SourceLink? link) => {
      sourceGroupMetaKey: link?.encode(),
    };
    void show(Map<int, SourceLink?> shown) {
      if (!ref.mounted) return;
      state = {...state, ...shown};
      for (final MapEntry(key: id, value: link) in shown.entries) {
        final page = mangaWithIdProvider(mangaId: id);
        if (container.read(page.exists)) {
          container.read(page.notifier).showMeta(meta(link));
        }
      }
    }

    show(links);
    final written = <int>[];
    var saved = true;
    try {
      for (final MapEntry(key: id, value: link) in links.entries) {
        written.add(id);
        await repository.saveMangaMeta(mangaId: id, values: meta(link));
      }
    } on Object {
      saved = false;
      show(before);
      for (final id in written) {
        try {
          await repository.saveMangaMeta(mangaId: id, values: meta(before[id]));
        } on Object {
          // As unreachable as the first time; the next reload shows the truth.
        }
      }
    }
    final shown = saved ? links : before;
    container.invalidate(libraryMangaListProvider);
    // Offline: the links stay as shown until the library loads again.
    if (await loadLibraryMangaList(container) == null) return saved;
    if (ref.mounted) {
      state = {
        for (final MapEntry(:key, :value) in state.entries)
          if (!shown.containsKey(key) || shown[key] != value) key: value,
      };
    }
    return saved;
  }
}

final sourceLinkChangesProvider =
    NotifierProvider<SourceLinkChanges, Map<int, SourceLink?>>(
      SourceLinkChanges.new,
    );

/// The library's combined series, by the number of each of their sources'.
final sourceGroupsProvider = Provider.autoDispose<Map<int, SourceGroup>>(
  (ref) => sourceGroupsOf(
    ref.watch(libraryMangaListProvider).value ?? const [],
    changes: ref.watch(sourceLinkChangesProvider),
  ),
);

/// The group series [mangaId] is in. Groups are made from the library, so
/// the library's copy says whether it is combined: a History row asking
/// must not load the whole series (in Local mode that asked its source for
/// the details, for every row scrolled past). Only a combined series
/// rebuilds with the groups.
final sourceGroupProvider = Provider.autoDispose.family<SourceGroup?, int>((
  ref,
  mangaId,
) {
  final changes = ref.watch(sourceLinkChangesProvider);
  final linked = changes.containsKey(mangaId)
      ? changes[mangaId] != null
      : ref.watch(
          libraryMangaListProvider.select(
            (library) =>
                library.value?.any(
                  (manga) => manga.id == mangaId && sourceLinkOf(manga) != null,
                ) ??
                false,
          ),
        );
  return linked ? ref.watch(sourceGroupsProvider)[mangaId] : null;
});

/// The links that make [mangaIds] one series, the first leading. Series
/// already combined with one of them come along, right behind it.
Map<int, SourceLink?> combinedLinks(
  List<int> mangaIds,
  Map<int, SourceGroup> groups, {
  Map<int, bool?> inAll = const {},
}) {
  final all = <int>{
    for (final id in mangaIds) ...[
      id,
      ...?groups[id]?.mangaIds.whereNot(mangaIds.contains),
    ],
  };
  final group =
      mangaIds.map((id) => groups[id]?.id).nonNulls.firstOrNull ??
      const Uuid().v4();
  return {
    for (final (position, id) in all.indexed)
      id: SourceLink(
        group: group,
        position: position,
        inAll: inAll.containsKey(id)
            ? inAll[id]
            : groups[id]?.member(id)?.inAll,
      ),
  };
}

/// The present links of [mangaIds], to undo a change with.
Map<int, SourceLink?> currentLinks(
  Iterable<int> mangaIds,
  Map<int, SourceGroup> groups,
) => {
  for (final id in mangaIds)
    id: switch (groups[id]) {
      null => null,
      final group => SourceLink(
        group: group.id,
        position: group.mangaIds.toList().indexOf(id),
        inAll: group.member(id)!.inAll,
      ),
    },
};

/// What the sources of combined series list, as far as it is known without
/// asking them. Read with the library; costs nothing without combined series.
final combinedChaptersProvider =
    FutureProvider.autoDispose<Map<int, List<ChapterDto>>>((ref) async {
      final ids = ref
          .watch(
            sourceGroupsProvider.select(
              (groups) => (groups.keys.toList()..sort()).join(','),
            ),
          )
          .split(',')
          .map(int.tryParse)
          .nonNulls
          .toList();
      if (ids.isEmpty) return const {};
      // Marks may have changed with it.
      ref.watch(libraryMangaListProvider);
      final repository = ref.watch(mangaBookRepositoryProvider);
      if (ref.watch(localLibraryActiveProvider)) {
        return repository.getKnownChapters(ids);
      }
      final db = ref.watch(offlineReadDatabaseProvider);
      final offline =
          ref.watch(viewOfflineNowProvider) ||
          ref.watch(serverUnreachableProvider);
      Map<int, List<ChapterDto>>? fetched;
      return {
        for (final id in ids)
          id:
              await chaptersWithOfflineFallback(
                fetch: () async =>
                    (fetched ??= await repository.getKnownChapters(ids))[id],
                db: db,
                offlineEnabled: db != null,
                offlineFirst: offline,
                mangaId: id,
              ) ??
              const [],
      };
    });

/// The library's rows of the series listed in `ids`, joined by commas.
final librarySeriesProvider = Provider.autoDispose
    .family<Map<int, MangaDto>, String>((ref, ids) {
      final wanted = ids.split(',').map(int.tryParse).toSet();
      return {
        for (final manga
            in ref.watch(libraryMangaListProvider).value ?? const <MangaDto>[])
          if (wanted.contains(manga.id)) manga.id: manga,
      };
    });

/// What the sources of the series listed in `ids` are known to have, for
/// series about to be combined.
final knownChaptersProvider = FutureProvider.autoDispose
    .family<Map<int, List<ChapterDto>>, String>(
      (ref, ids) => ref.watch(mangaBookRepositoryProvider).getKnownChapters([
        for (final id in ids.split(',')) ?int.tryParse(id),
      ]),
    );

/// A combined series as the Library counts it.
class CombinedSeries {
  CombinedSeries(this.group, Map<int, List<ChapterDto>> known, {bool? saved})
    : mixed = sourcesInAll(group, known) {
    chapters = mergeChapters([
      for (final id in mixed) (mangaId: id, chapters: known[id]!),
    ]);
    // Local mode counts what is saved on the device, for every series.
    final counted = saved ?? false
        ? chapters.chapters.where(
            (chapter) => chapters.versions[chapter.id]!.any(
              (version) => version.user.isDownloaded,
            ),
          )
        : chapters.chapters;
    total = counted.length;
    unread = counted.where((chapter) => !chapter.user.isRead).length;
    firstUnread = counted.firstWhereOrNull((chapter) => !chapter.user.isRead);
  }

  final SourceGroup group;

  /// The sources whose chapters are mixed, the leading one first.
  final List<int> mixed;
  late final MergedChapters chapters;
  late final int unread;
  late final ChapterDto? firstUnread;
  late final int total;
}

/// The combined series whose chapters are known, by group.
final combinedSeriesProvider =
    Provider.autoDispose<Map<String, CombinedSeries>>((ref) {
      final known = ref.watch(combinedChaptersProvider).value;
      if (known == null || known.isEmpty) return const {};
      final saved = ref.watch(localLibraryActiveProvider);
      return {
        for (final group in ref.watch(sourceGroupsProvider).values.toSet())
          if (group.mangaIds.any((id) => known[id]?.isNotEmpty ?? false))
            group.id: CombinedSeries(group, known, saved: saved),
      };
    });

typedef LibraryEntries = List<MangaDto> Function(List<MangaDto> library);

List<MangaDto> _asTheyAre(List<MangaDto> library) => library;

/// Turns the library's series into the entries its screens list: combined
/// ones show as their first source, counted as one.
final libraryEntriesProvider = Provider.autoDispose<LibraryEntries>((ref) {
  final groups = ref.watch(sourceGroupsProvider);
  if (groups.isEmpty) return _asTheyAre;
  final combined = ref.watch(combinedSeriesProvider);
  final entries = Expando<MangaDto>();
  return (library) {
    final rows = {for (final manga in library) manga.id: manga};
    return [
      for (final manga in library)
        switch (groups[manga.id]) {
          null => manga,
          final group when group.main.mangaId != manga.id => null,
          final group => entries[manga] ??= _entry(
            manga,
            [for (final id in group.mangaIds.skip(1)) ?rows[id]],
            group.id,
            combined[group.id],
          ),
        },
    ].nonNulls.toList();
  };
});

MangaDto _entry(
  MangaDto main,
  List<MangaDto> others,
  String groupId,
  CombinedSeries? combined,
) {
  final all = [main, ...others];
  int at(String? time) => int.tryParse(time ?? '') ?? 0;
  MangaDto latest(int Function(MangaDto manga) time) =>
      all.reduce((a, b) => time(b) > time(a) ? b : a);
  final titles = {...main.altTitles, for (final manga in others) manga.title}
    ..remove(main.title);
  return main
      .copyWith(
        user: main.user.copyWith(
          unreadCount: combined?.unread ?? main.user.unreadCount,
          // Null unless the Library shows a button for it.
          firstUnreadChapter: switch (combined?.firstUnread) {
            final chapter?
                when all.any(
                  (manga) => manga.user.firstUnreadChapter != null,
                ) =>
              Fragment$MangaDto$user$firstUnreadChapter(id: chapter.id),
            _ => main.user.firstUnreadChapter,
          },
          downloadCount: all.map((manga) => manga.user.downloadCount).sum,
          bookmarkCount: all.map((manga) => manga.user.bookmarkCount).sum,
          lastReadChapter: latest(
            (manga) => at(manga.user.lastReadChapter?.user.lastReadAt),
          ).user.lastReadChapter,
        ),
        chapters: combined == null
            ? main.chapters
            : main.chapters.copyWith(totalCount: combined.total),
        latestFetchedChapter: latest(
          (manga) => at(manga.latestFetchedChapter?.fetchedAt),
        ).latestFetchedChapter,
        latestUploadedChapter: latest(
          (manga) => at(manga.latestUploadedChapter?.uploadDate),
        ).latestUploadedChapter,
      )
      // Searching finds it by any source's title.
      .withMeta({
        sourceGroupMetaKey: SourceLink(group: groupId, position: 0).encode(),
        if (titles.isNotEmpty)
          MangaEditKey.altTitles.key: jsonEncode([...titles]),
      });
}
