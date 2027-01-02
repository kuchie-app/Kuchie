// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../auth/data/auth_credentials_store.dart';
import '../../../../history/presentation/history_controller.dart';
import '../../../../library/domain/category/category_model.dart';
import '../../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../../local_collection/data/files/files_beside_server.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../offline/data/offline_download_providers.dart';
import '../../../../offline/data/offline_read_fallback.dart';
import '../../../../offline/data/offline_repository.dart';
import '../../../../offline/data/offline_types.dart';
import '../../../../offline/data/server_reachability.dart';
import '../../../../offline/data/webui_chapter_sort_meta.dart';
import '../../../../settings/presentation/library/widgets/refresh_chapters_from_source_tile/refresh_chapters_from_source_tile.dart';
import '../../../../tracking/data/local/local_track_changes.dart';
import '../../../../tracking/data/local/local_tracker_repository.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter/graphql/__generated__/fragment.graphql.dart';
import '../../../domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../../domain/manga/manga_model.dart';
import '../../upcoming/controller/upcoming_controller.dart';
import 'chapter_list_entry.dart';
import 'scanlator_dedup.dart';
import 'scanlator_propagation.dart';
import 'series_chapters.dart';
import 'series_details_loading.dart';
import 'shown_marks.dart';

part 'manga_details_controller.g.dart';

@riverpod
class MangaWithId extends _$MangaWithId {
  // Reject replies from builds superseded by a newer read.
  int _buildId = 0;

  /// Shown while it is being saved, and what to go back to if that fails.
  LibraryPlace? _choosing;
  LibraryPlace? _saved;

  @override
  Future<MangaDto?> build({required int mangaId}) async {
    // A Local track record change shows here at once.
    final trackChanges = ref
        .read(localTrackChangesProvider)
        .stream
        .where((change) => change.mangaId == mangaId)
        .listen((change) => showTrackRecords(change.records));
    ref.onDispose(trackChanges.cancel);
    // Local mode: this iPhone's catalog, no server mirror to fall back on.
    // So are imported files in Server mode.
    final here = pageFillsHere(ref, mangaId);
    if (here is bool ? here : await here) {
      final repository = ref.watch(mangaBookRepositoryProvider);
      final device = repository.onDevice(mangaId);
      if (device != null && !device.hasDetails(mangaId)) {
        device.wantDetails(mangaId);
      }
      // Opened from the Library: its copy fills the page at once.
      if ((device, _knownManga()) case (final local?, final known?)) {
        state = AsyncData(
          _placed(known.copyWith(thumbnailUrl: local.listedCoverUrl(mangaId))),
        );
      }
      final manga = await repository.getManga(mangaId: mangaId);
      if (!ref.mounted) return manga;
      // The server went away and this page closes: it shows its series still,
      // not "No manga found".
      if (manga == null && canBeServerId(mangaId)) return state.value;
      ref.keepAlive();
      // The source's details (author, status, description) follow.
      if (device case final local? when manga != null) {
        final loading = ref.read(localDetailsLoadingProvider.notifier);
        if (local.hasDetails(mangaId)) {
          loading.finish(mangaId);
        } else {
          loading.start(mangaId);
          unawaited(
            local.loadDetails(mangaId).then((loaded) {
              if (!loaded) return loading.finish(mangaId);
              // Placeholders stay until the page is built with the answer.
              if (ref.mounted) ref.invalidateSelf();
            }),
          );
        }
      }
      return _placed(manga);
    }
    // The same for a Local series once the server is back; it can't be asked.
    if (!canBeServerId(mangaId)) return ref.mounted ? state.value : null;
    final buildId = ++_buildId;
    final sessionCurrent = watchAuthSession(ref);
    bool current() => ref.mounted && sessionCurrent();
    if (!current()) return null;
    // Opened from the Library: its copy fills the page while the server
    // answers.
    if (_knownManga() case final known?) state = AsyncData(_placed(known));
    // Capture before await; the provider may be disposed while fetching.
    final sync = ref.read(offlineSyncProvider);
    // Ordered against push acks: captured before the fetch goes out.
    final fetchGen = sync?.syncGeneration ?? 0;
    // Tracking is Kuchie's own: its records replace the server's.
    final trackers = ref.watch(serverTrackerRepositoryProvider);
    final tracksReady = trackers.ready();
    // Mirror only genuine server responses — fallback DTOs already carry the
    // unread correction and must not round-trip back as server counts.
    var fromServer = false;
    final offlineDb = ref.watch(offlineReadDatabaseProvider);
    // Watch before await so endpoint/header changes rebuild with the new repository.
    final repository = ref.watch(mangaBookRepositoryProvider);
    final manga = await mangaWithOfflineFallback(
      fetch: () async {
        await tracksReady;
        final r = await repository.getManga(mangaId: mangaId);
        fromServer = true;
        return r;
      },
      db: offlineDb,
      offlineEnabled: ref.watch(offlineActiveProvider),
      offlineFirst:
          ref.watch(viewOfflineNowProvider) ||
          ref.watch(serverUnreachableProvider),
      mangaId: mangaId,
      // Complete device copies render from the catalog immediately while the server refreshes in background.
      deviceCopyOnDisk: offlineDb == null
          ? null
          : () async {
              final chapters = await offlineDb.chaptersForManga(mangaId);
              return chapters.any(
                (c) => c.deviceState == OfflineDeviceState.downloaded,
              );
            },
      onServerAnswer: (server) {
        if (!current() || buildId != _buildId) return;
        state = AsyncData(_placed(trackers.withOwnRecords(server)));
        if (server.user.inLibrary) {
          unawaited(
            sync?.syncManga(server, fetchedAtGen: fetchGen) ?? Future.value(),
          );
        }
      },
    );
    await tracksReady;
    // Check disposal before keeping this cached across detail-page visits.
    if (!current()) return null;
    ref.keepAlive();
    // Don't mirror browsed (non-library) manga into the offline catalog.
    if (manga != null && manga.user.inLibrary && fromServer) {
      unawaited(
        sync?.syncManga(manga, fetchedAtGen: fetchGen) ?? Future.value(),
      );
    }
    return manga == null ? null : _placed(trackers.withOwnRecords(manga));
  }

  MangaDto? _knownManga() {
    if (state.value != null || !ref.read(libraryMangaListProvider.exists)) {
      return null;
    }
    // Data only: a list still reloading may be another server's.
    if (!canBeServerId(mangaId) && !ref.read(localLibraryActiveProvider)) {
      return ref
          .read(importedFilesProvider)
          .firstWhereOrNull((manga) => manga.id == mangaId)
          ?.sourceRow;
    }
    return switch (ref.read(libraryMangaListProvider)) {
      AsyncData(:final value?) =>
        value.firstWhereOrNull((manga) => manga.id == mangaId)?.sourceRow,
      _ => null,
    };
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
  }

  /// Shows meta the reader just saved, before the server confirms it: a
  /// value sets its key, null removes it.
  void showMeta(Map<String, String?> values) {
    final manga = state.value;
    if (manga == null || values.isEmpty) return;
    state = AsyncData(manga.withMeta(values));
  }

  /// Shows the series' tracker records after a Local-mode change.
  void showTrackRecords(List<Fragment$MangaDto$trackRecords$nodes> nodes) {
    final manga = state.value;
    // Local mode tells the page twice (repository and Tracking sheet); the
    // same records again would rebuild every reader of the series for nothing.
    if (manga == null ||
        const ListEquality<Fragment$MangaDto$trackRecords$nodes>().equals(
          manga.trackRecords.nodes,
          nodes,
        )) {
      return;
    }
    state = AsyncData(
      manga.copyWith(trackRecords: manga.trackRecords.copyWith(nodes: nodes)),
    );
  }

  /// The categories the series is in, or null while that isn't known.
  Set<int>? get categories => switch ((_choosing, state.value)) {
    (final place?, _) => place.categories,
    (_, final manga?) => {for (final node in manga.categories.nodes) node.id},
    _ => null,
  };

  /// Shows a library change before it is saved. Answers asked for meanwhile
  /// don't know it yet and show it too, until [libraryPlaceSaved].
  void showLibraryPlace(LibraryPlace place) {
    final manga = state.value;
    if (manga == null) return;
    _saved ??= LibraryPlace(
      inLibrary: manga.user.inLibrary,
      categories: categories,
    );
    _choosing = place;
    state = AsyncData(_placed(manga));
  }

  /// [place] was saved, or else not and the page goes back. One chosen after
  /// it stays shown.
  void libraryPlaceSaved(LibraryPlace place, {required bool saved}) {
    if (_choosing == null) return ref.invalidateSelf();
    if (saved) _saved = place;
    if (!identical(_choosing, place)) return;
    final manga = state.value;
    _choosing = _saved;
    if (manga != null) state = AsyncData(_placed(manga));
    _choosing = _saved = null;
    ref.invalidateSelf();
  }

  MangaDto? _placed(MangaDto? manga) {
    final place = _choosing;
    if (manga == null || place == null) return manga;
    return manga.copyWith(
      user: manga.user.copyWith(inLibrary: place.inLibrary),
      categories: switch (place.categories) {
        final ids? => Fragment$MangaDto$categories(
          nodes: [
            for (final id in ids) Fragment$MangaDto$categories$nodes(id: id),
          ],
        ),
        null => manga.categories,
      },
    );
  }
}

/// Whether a series is in the library and in which categories, null when the
/// server may file it by itself. Each one is a choice of its own, so never
/// const.
final class LibraryPlace {
  LibraryPlace({required this.inLibrary, this.categories});

  final bool inLibrary;
  final Set<int>? categories;
}

@riverpod
class MangaChapterList extends _$MangaChapterList {
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async {
    final shown = ref.read(shownMarksProvider.notifier);
    final since = shown.now;
    // Local mode: the extension's chapters with this iPhone's marks. An
    // imported file's are here in Server mode too.
    final here = pageFillsHere(ref, mangaId);
    if (here is bool ? here : await here) {
      final repo = ref.watch(mangaBookRepositoryProvider);
      final chapters = shown.over(
        await repo.getStoredChapterList(mangaId),
        since,
      );
      if (!ref.mounted) return chapters;
      if (chapters.isBlank && canBeServerId(mangaId)) {
        return state.value ?? chapters;
      }
      ref.keepAlive();
      // Saved on an earlier visit: shown now, checked with the source behind
      // it, as Server mode does with its stored chapters, unless Library →
      // Automatic refresh is off; pulling down still checks.
      if ((repo.onDevice(mangaId)?.showsSavedChapters(mangaId) ?? false) &&
          ref.read(refreshChaptersFromSourceProvider).ifNull(true)) {
        unawaited(Future.microtask(_checkSavedListing));
      }
      return chapters;
    }
    if (!canBeServerId(mangaId)) return ref.mounted ? state.value : null;
    final sessionCurrent = watchAuthSession(ref);
    bool current() => ref.mounted && sessionCurrent();
    if (!current()) return null;
    final repo = ref.watch(mangaBookRepositoryProvider);
    final refreshFromSource = ref
        .watch(refreshChaptersFromSourceProvider)
        .ifNull();
    // Source fetches refresh metadata too, so refresh MangaWithId afterwards.
    var didSourceFetch = false;
    // Stored chapters render first; the source scrape then runs in background.
    var revalidateFromSource = false;
    // Capture before await; the provider may be disposed while fetching.
    final sync = ref.read(offlineSyncProvider);
    // Mirror only genuine server responses — fallback chapter DTOs carry
    // stub fields (lastReadAt '0') that would clobber real mirrored data.
    var fromServer = false;
    final result = await chaptersWithOfflineFallback(
      fetch: () async {
        final stored = await repo.getStoredChapterList(mangaId);
        if (!current()) return null;
        fromServer = true;
        // With stored chapters, show them now and scrape the source afterwards.
        if (stored != null && stored.isNotEmpty) {
          revalidateFromSource = refreshFromSource;
          return stored;
        }
        try {
          final fetched = await repo.getMangaAndChapterList(mangaId);
          if (fetched != null && fetched.isNotEmpty) {
            didSourceFetch = true;
            return fetched;
          }
        } catch (_) {
          // Keep stored chapters when the source is unavailable.
        }
        return stored;
      },
      db: ref.watch(offlineReadDatabaseProvider),
      offlineEnabled: ref.watch(offlineActiveProvider),
      offlineFirst:
          ref.watch(viewOfflineNowProvider) ||
          ref.watch(serverUnreachableProvider),
      mangaId: mangaId,
    );
    if (!current()) return null;
    ref.keepAlive();
    if (result != null && fromServer) {
      unawaited(
        (sync?.syncChapters(result) ?? Future.value(<int>{})).then((nr) {
          if (current()) {
            reconcileManga(ref, mangaId, newlyReadChapterIds: nr);
          }
        }),
      );
    }
    if (didSourceFetch) {
      // Refresh metadata after scraping; defer invalidation outside the build phase.
      unawaited(
        Future.microtask(() {
          if (current()) ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
        }),
      );
    }
    if (fromServer && !didSourceFetch && (result?.isNotEmpty ?? false)) {
      // refresh() keeps the stored list visible and swaps in the scrape when it lands.
      unawaited(
        Future.microtask(() async {
          final incomplete = await _lacksDetails();
          if (current() && (incomplete || revalidateFromSource)) {
            await refresh(incomplete);
          }
        }),
      );
    }
    return shown.over(result, since);
  }

  /// Whether the open series page shows a series the server never fetched the
  /// details of, or one whose site link only those details hold.
  Future<bool> _lacksDetails() async {
    final provider = mangaWithIdProvider(mangaId: mangaId);
    if (!ref.mounted || !ref.read(provider.exists)) return false;
    try {
      final manga = await ref.read(provider.future);
      if (manga == null || manga.isLocalSource) return false;
      return !manga.initialized ||
          (manga.realUrl.isBlank && !manga.url.startsWith(RegExp('/|https?:')));
    } catch (_) {
      return false;
    }
  }

  /// Swaps the saved chapter list for the source's own once it answers;
  /// on failure the saved list stays.
  Future<void> _checkSavedListing() async {
    if (!ref.mounted) return;
    final shown = ref.read(shownMarksProvider.notifier);
    final since = shown.now;
    final result = await AsyncValue.guard(
      () => ref.read(mangaBookRepositoryProvider).getChapterList(mangaId),
    );
    if (ref.mounted && result.value != null) {
      state = AsyncData(shown.over(result.value, since));
    }
  }

  /// Shows a chapter as saved the moment its download finishes, before the
  /// list reloads; a batch of downloads otherwise ticks off all at once.
  void markDownloaded(int chapterId) {
    final chapters = state.value;
    if (chapters == null) return;
    state = AsyncData([
      for (final chapter in chapters)
        chapter.id == chapterId && !chapter.user.isDownloaded
            ? chapter.copyWith(user: chapter.user.copyWith(isDownloaded: true))
            : chapter,
    ]);
  }

  /// Shows [marks] on this series' chapters before they are saved.
  void showMarks(Map<int, ChapterMarks> marks) {
    final chapters = state.value;
    if (chapters == null) return;
    final next = allWithMarks(chapters, marks);
    if (!identical(next, chapters)) state = AsyncData(next);
  }

  Future<void> refresh([bool onlineFetch = false]) async {
    final shown = ref.read(shownMarksProvider.notifier);
    final since = shown.now;
    if (answeredHere(ref.read, mangaId)) {
      final repo = ref.read(mangaBookRepositoryProvider);
      final before = state.value?.length;
      if (onlineFetch) {
        _reportCheck((state: ChapterCheckState.checking, count: 0));
      }
      final result = await AsyncValue.guard(
        () => onlineFetch
            ? repo.getChapterList(mangaId)
            : repo.getStoredChapterList(mangaId),
      );
      if (!ref.mounted) return;
      final now = result.value?.length;
      final failed =
          result.hasError ||
          onlineFetch &&
              (repo.onDevice(mangaId)?.chapterCheckFailed(mangaId) ?? false);
      if (onlineFetch) {
        _reportCheck(switch ((failed, before, now)) {
          (true, _, _) => (state: ChapterCheckState.failed, count: 0),
          (_, final b?, final n?) when n > b => (
            state: ChapterCheckState.newChapters,
            count: n - b,
          ),
          _ => (state: ChapterCheckState.upToDate, count: 0),
        });
      }
      // Without the source fewer chapters may be known than are shown.
      if (!result.hasError && !(failed && (now ?? 0) < (before ?? 0))) {
        state = AsyncData(shown.over(result.value, since));
      }
      return;
    }
    final auth = ref.read(authCredentialsStoreProvider.notifier);
    final epoch = auth.sessionEpoch;
    bool current() =>
        ref.mounted && !auth.sessionChanging && auth.sessionEpoch == epoch;
    if (!current()) return;
    final sync = ref.read(offlineSyncProvider);
    final repo = ref.read(mangaBookRepositoryProvider);
    // Scrape only on explicit request or when source refresh is enabled.
    final refreshFromSource =
        onlineFetch || ref.read(refreshChaptersFromSourceProvider).ifNull();
    // offlineDatabaseProvider throws on web; only touch it when offline is on.
    final offlineDb = ref.read(offlineReadDatabaseProvider);
    // Explicit retry still respects the pinned offline view.
    final viewOffline =
        ref.read(viewOfflineNowProvider) || ref.read(serverUnreachableProvider);
    var didSourceFetch = false;
    // Offline refreshes use the catalog; mirror only genuine server responses.
    var fromServer = false;
    // Chapters the server had before the scrape, to count the new ones.
    Set<int>? storedIds;
    var newChapters = 0;
    final checking = refreshFromSource && !viewOffline;
    if (checking) _reportCheck((state: ChapterCheckState.checking, count: 0));
    final result = await AsyncValue.guard(
      () => chaptersWithOfflineFallback(
        fetch: () async {
          final stored = await repo.getStoredChapterList(mangaId);
          if (!current()) return null;
          fromServer = true;
          if (!refreshFromSource && stored != null && stored.isNotEmpty) {
            return stored;
          }
          try {
            // The automatic check asks only for chapters: re-fetching the
            // series details bumps the cover's version, which re-downloads
            // and flashes the cover on every visit. A manual refresh, or a
            // series with nothing stored yet, fetches the details too.
            final fetched = onlineFetch || stored == null || stored.isEmpty
                ? await repo.getMangaAndChapterList(mangaId)
                : await repo.getChapterList(mangaId);
            if (fetched != null && fetched.isNotEmpty) {
              didSourceFetch = true;
              if (stored != null && stored.isNotEmpty) {
                final known = {for (final c in stored) c.id};
                storedIds = known;
                newChapters = fetched
                    .where((c) => !known.contains(c.id))
                    .length;
              }
              return fetched;
            }
          } catch (_) {}
          return stored;
        },
        db: offlineDb,
        offlineEnabled: offlineDb != null,
        offlineFirst: viewOffline,
        // An explicit source scrape can outlast the offline timeout; allow 60 seconds.
        fetchTimeout: const Duration(seconds: 60),
        mangaId: mangaId,
      ),
    );
    if (!current()) return;
    ref.keepAlive();
    if (checking) {
      _reportCheck(switch ((didSourceFetch, storedIds)) {
        // A first scrape has nothing to compare with.
        (true, null) => null,
        (true, _) when newChapters > 0 => (
          state: ChapterCheckState.newChapters,
          count: newChapters,
        ),
        (true, _) => (state: ChapterCheckState.upToDate, count: 0),
        (false, _) => (state: ChapterCheckState.failed, count: 0),
      });
    }
    // Source scraping also changes metadata, so refresh it alongside chapters.
    if (didSourceFetch && ref.mounted) {
      ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    }
    // Keep current chapters visible when a refresh fails.
    if (result.hasError) return;
    state = AsyncData(shown.over(result.value, since));
    final chapters = result.value;
    if (chapters != null && fromServer) {
      // Mirror genuine server lists and reconcile chapters removed on the server; never mirror catalog echoes.
      unawaited(
        (sync?.syncChapters(chapters) ?? Future.value(<int>{})).then((nr) {
          if (current()) {
            reconcileManga(ref, mangaId, newlyReadChapterIds: nr);
          }
        }),
      );
    }
  }

  /// Feeds the status line above the series page's chapter list.
  void _reportCheck(ChapterCheck? check) {
    if (!ref.mounted) return;
    ref.read(mangaChapterCheckProvider(mangaId: mangaId).notifier).set(check);
  }

  void updateChapter(int index, ChapterDto chapter) {
    final current = state.value;
    if (current == null || index < 0 || index >= current.length) return;
    final newList = [...current];
    newList[index] = chapter;
    state = AsyncData<List<ChapterDto>?>(newList);
  }
}

enum ChapterCheckState { checking, upToDate, newChapters, failed }

/// Outcome of checking the source for new chapters; [count] is set for
/// [ChapterCheckState.newChapters].
typedef ChapterCheck = ({ChapterCheckState state, int count});

/// The latest check for new chapters of a series, for the line above its
/// chapter list; null when there is nothing to say. Cleared once the series
/// page is closed.
@riverpod
class MangaChapterCheck extends _$MangaChapterCheck {
  @override
  ChapterCheck? build({required int mangaId}) => null;

  void set(ChapterCheck? check) => state = check;
}

@riverpod
Set<String> mangaScanlatorList(Ref ref, {required int mangaId}) {
  final chapterList = ref.watch(mangaChapterListProvider(mangaId: mangaId));
  final scanlatorList = <String>{};
  chapterList.whenData((data) {
    if (data == null) return;
    for (final chapter in data) {
      scanlatorList.add(scanlatorGroupOf(chapter));
    }
  });
  return scanlatorList;
}

/// Read the JSON-list preference, falling back to the legacy single group without writing on read.
@riverpod
class MangaPreferredScanlators extends _$MangaPreferredScanlators {
  @override
  List<String> build({required int mangaId}) {
    final meta = ref
        .watch(mangaWithIdProvider(mangaId: mangaId))
        .value
        ?.metaData;
    return meta?.effectivePreferredScanlators ?? const [];
  }

  /// Shows [groups] at once. False when saving failed; the list then reads as
  /// it was.
  Future<bool> setPreference(List<String> groups) async {
    final before = state;
    state = groups;
    final repo = ref.read(mangaBookRepositoryProvider);
    final result = await AsyncValue.guard(() async {
      await repo.patchMangaMeta(
        mangaId: mangaId,
        key: MangaMetaKeys.preferredScanlators.key,
        value: jsonEncode(groups),
      );
      // Mirror rank-1 into the legacy key so older installs keep a sane filter.
      await repo.patchMangaMeta(
        mangaId: mangaId,
        key: MangaMetaKeys.scanlator.key,
        value: groups.isNotEmpty ? groups.first : MangaMetaKeys.scanlator.key,
      );
    });
    if (result.hasError) {
      if (ref.mounted) state = before;
      return false;
    }
    try {
      if (ref.mounted) {
        state = groups;
        ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
        if (groups.isEmpty) {
          // Stale ON would silently resume show-all on the next preference.
          ref.invalidate(
            mangaShowAllScanlatorVersionsProvider(mangaId: mangaId),
          );
        } else {
          unawaited(
            AsyncValue.guard(
              () => reconcileReadAcrossScanlators(ref, mangaId: mangaId),
            ),
          );
        }
      }
    } catch (_) {}
    return true;
  }
}

/// Resets after the series screen and its readers stop watching.
@riverpod
class MangaShowAllScanlatorVersions extends _$MangaShowAllScanlatorVersions {
  @override
  bool build({required int mangaId}) => false;
  void update(bool value) => state = value;
}

@riverpod
class MangaChapterListMode extends _$MangaChapterListMode {
  @override
  ChapterListMode build({required int mangaId}) {
    final manga = ref.watch(mangaWithIdProvider(mangaId: mangaId));
    return manga.value?.metaData.chapterListMode ?? ChapterListMode.list;
  }

  Future<void> update(ChapterListMode mode) async {
    await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .patchMangaMeta(
            mangaId: mangaId,
            key: MangaMetaKeys.chapterListMode.key,
            value: mode.name,
          ),
    );
    if (!ref.mounted) return;
    ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    state = mode;
  }
}

/// Uses per-manga webUI_sortBy meta, falling back to the app-wide sort.
@riverpod
class MangaChapterSortPreference extends _$MangaChapterSortPreference {
  @override
  ChapterSort? build({required int mangaId}) {
    final meta = ref.watch(mangaWithIdProvider(mangaId: mangaId)).value?.meta;
    final axis = chapterSortAxisFromMeta(
      (key) => meta?.firstWhereOrNull((m) => m.key == key)?.value,
    );
    if (axis != null) return chapterSortFromAxis(axis);
    return ref.watch(mangaChapterSortProvider);
  }

  /// On write failure, retain the displayed sort and return the error.
  Future<AsyncValue<void>> update(ChapterSort sort) async {
    final repo = ref.read(mangaBookRepositoryProvider);
    final axis = chapterSortAxisFromChapterSort(sort);
    final alphabeticalKey = MangaMetaKeys.chapterSortAlphabetical.key;
    final result = await AsyncValue.guard(() async {
      if (axis == ChapterSortAxis.alphabetical) {
        // Kuchie-only flag; webUI_sortBy stays for WebUI and for a later
        // switch back to a real axis.
        await repo.patchMangaMeta(
          mangaId: mangaId,
          key: alphabeticalKey,
          value: 'true',
        );
      } else {
        final meta = ref
            .read(mangaWithIdProvider(mangaId: mangaId))
            .value
            ?.meta;
        if (meta?.any((m) => m.key == alphabeticalKey) ?? false) {
          await repo.deleteMangaMeta(mangaId: mangaId, key: alphabeticalKey);
        }
        await repo.patchMangaMeta(
          mangaId: mangaId,
          key: kWebUiSortByMetaKey,
          value: axis.name,
        );
      }
    });
    if (!ref.mounted) return result;
    ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    if (!result.hasError) state = sort;
    return result;
  }
}

/// webUI_reverse true means descending; this display preference does not reverse offline retention.
@riverpod
class MangaChapterSortDirectionPreference
    extends _$MangaChapterSortDirectionPreference {
  @override
  bool? build({required int mangaId}) {
    final meta = ref.watch(mangaWithIdProvider(mangaId: mangaId)).value?.meta;
    final raw = meta
        ?.firstWhereOrNull((m) => m.key == kWebUiReverseMetaKey)
        ?.value;
    return chapterSortAscendingFromMetaValue(raw) ??
        ref.watch(mangaChapterSortDirectionProvider);
  }

  Future<AsyncValue<void>> update(bool ascending) async {
    final result = await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .patchMangaMeta(
            mangaId: mangaId,
            key: kWebUiReverseMetaKey,
            value: chapterSortAscendingToMetaValue(ascending),
          ),
    );
    if (!ref.mounted) return result;
    ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    if (!result.hasError) state = ascending;
    return result;
  }
}

/// Personal rating in manga meta: 0 means unrated, 1..5 are stars.
@riverpod
class MangaRating extends _$MangaRating {
  @override
  int build({required int mangaId}) {
    final manga = ref.watch(mangaWithIdProvider(mangaId: mangaId));
    return (manga.value?.metaData.rating ?? 0).clamp(0, 5);
  }

  Future<void> update(int rating) async {
    final next = rating.clamp(0, 5);
    await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .patchMangaMeta(
            mangaId: mangaId,
            key: MangaMetaKeys.rating.key,
            // MangaMetaTypeInput.value is String!; numeric values fail the mutation.
            value: '$next',
          ),
    );
    if (!ref.mounted) return;
    ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    ref.invalidate(libraryMangaListProvider);
    state = next;
  }
}

/// User tags are a JSON string array in manga meta, distinct from source genres.
@riverpod
class MangaUserTags extends _$MangaUserTags {
  @override
  List<String> build({required int mangaId}) {
    final manga = ref.watch(mangaWithIdProvider(mangaId: mangaId));
    return manga.value?.metaData.userTags ?? const [];
  }

  Future<void> _persist(List<String> tags) async {
    await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .patchMangaMeta(
            mangaId: mangaId,
            key: MangaMetaKeys.tags.key,
            value: jsonEncode(tags),
          ),
    );
    if (!ref.mounted) return;
    ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    ref.invalidate(libraryMangaListProvider);
    state = tags;
  }

  Future<void> add(String tag) {
    final t = tag.trim();
    if (t.isEmpty || state.contains(t)) return Future.value();
    return _persist([...state, t]);
  }

  Future<void> remove(String tag) =>
      _persist(state.where((t) => t != tag).toList());
}

/// Mounted lists refetch their rows when this changes; the updates list keeps
/// a local paging controller no provider invalidation can reach.
@riverpod
class CustomCoverRevision extends _$CustomCoverRevision {
  @override
  int build() => 0;

  void bump() => state++;
}

@riverpod
class MangaCustomCover extends _$MangaCustomCover {
  @override
  String? build({required int mangaId}) {
    final meta = ref.watch(mangaWithIdProvider(mangaId: mangaId)).value?.meta;
    return meta
        ?.where((m) => m.key == MangaMetaKeys.customCover.key)
        .firstOrNull
        ?.value;
  }

  Future<bool> setCover(String coverUrl) async {
    final result = await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .setCustomCover(mangaId: mangaId, coverUrl: coverUrl),
    );
    if (!ref.mounted || result.hasError) return false;
    state = coverUrl;
    _refreshCovers();
    return true;
  }

  Future<bool> clear() async {
    final result = await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .clearCustomCover(mangaId: mangaId),
    );
    if (!ref.mounted || result.hasError) return false;
    state = null;
    _refreshCovers();
    return true;
  }

  void _refreshCovers() {
    ref.invalidate(mangaWithIdProvider(mangaId: mangaId));
    ref.invalidate(libraryMangaListProvider);
    ref.invalidate(upcomingLibraryMangasProvider);
    ref.invalidate(upcomingPastReleasesProvider);
    ref.invalidate(readingHistoryProvider);
    ref.invalidate(mangaReadingHistoryProvider);
    ref.read(customCoverRevisionProvider.notifier).bump();
  }
}

@riverpod
AsyncValue<List<ChapterDto>?> mangaChapterListWithFilter(
  Ref ref, {
  required int mangaId,
  int? keepChapterId,
  String? readerScanlatorGroup,
}) {
  final chapterList = ref
      .watch(
        seriesChaptersProvider(
          chapterListOf(
            mangaId,
            keepChapterId: keepChapterId,
            readerScanlatorGroup: readerScanlatorGroup,
          ),
        ),
      )
      .chapters;
  final chapterFilterUnread = ref.watch(mangaChapterFilterUnreadProvider);
  final chapterFilterDownloaded = ref.watch(
    mangaChapterFilterDownloadedProvider,
  );
  final chapterFilterBookmark = ref.watch(mangaChapterFilterBookmarkedProvider);
  final pageId = ref.watch(seriesPageIdProvider(mangaId));
  final ChapterSort sortedBy =
      ref.watch(mangaChapterSortPreferenceProvider(mangaId: pageId)) ??
      DBKeys.chapterSort.initial;
  final sortedDirection = ref
      .watch(mangaChapterSortDirectionPreferenceProvider(mangaId: pageId))
      .ifNull(true);

  bool applyChapterFilter(ChapterDto chapter) {
    if (chapter.id == keepChapterId) return true;

    if (chapterFilterUnread != null &&
        (chapterFilterUnread ^ !(chapter.user.isRead.ifNull()))) {
      return false;
    }

    if (chapterFilterDownloaded != null &&
        (chapterFilterDownloaded ^ (chapter.user.isDownloaded.ifNull()))) {
      return false;
    }

    if (chapterFilterBookmark != null &&
        (chapterFilterBookmark ^ (chapter.user.isBookmarked.ifNull()))) {
      return false;
    }

    return true;
  }

  return chapterList.copyWithData((data) {
    return [...?data?.where(applyChapterFilter)]..sort(
      (first, second) => _compareChapters(
        first,
        second,
        sortedBy: sortedBy,
        ascending: sortedDirection,
      ),
    );
  });
}

int _compareChapters(
  ChapterDto first,
  ChapterDto second, {
  required ChapterSort sortedBy,
  required bool ascending,
}) {
  final key = switch (sortedBy) {
    ChapterSort.fetchedDate => (int.tryParse(first.fetchedAt) ?? 0).compareTo(
      int.tryParse(second.fetchedAt) ?? 0,
    ),
    ChapterSort.source => first.index.compareTo(second.index),
    ChapterSort.uploadDate => (int.tryParse(first.uploadDate) ?? 0).compareTo(
      int.tryParse(second.uploadDate) ?? 0,
    ),
    ChapterSort.chapterNumber => first.chapterNumber.compareTo(
      second.chapterNumber,
    ),
    ChapterSort.alphabetical => first.name.toLowerCase().compareTo(
      second.name.toLowerCase(),
    ),
  };
  // List.sort is unstable; break ties by source order and reverse ties when descending.
  return (key != 0 ? key : first.index.compareTo(second.index)) *
      (ascending ? 1 : -1);
}

/// Details-only entries; reader navigation and bulk actions consume plain chapters.
@riverpod
AsyncValue<List<MangaChapterListEntry>?> mangaChapterListEntries(
  Ref ref, {
  required int mangaId,
}) {
  final allChapters = ref
      .watch(
        seriesChaptersProvider(chapterListOf(mangaId, everyScanlator: true)),
      )
      .chapters;
  final pageId = ref.watch(seriesPageIdProvider(mangaId));
  final visibleChapters = ref.watch(
    mangaChapterListWithFilterProvider(mangaId: mangaId),
  );
  final sortedBy =
      ref.watch(mangaChapterSortPreferenceProvider(mangaId: pageId)) ??
      DBKeys.chapterSort.initial;
  final ascending =
      ref.watch(mangaChapterSortDirectionPreferenceProvider(mangaId: pageId)) ??
      DBKeys.chapterSortDirection.initial;

  return visibleChapters.copyWithData((visible) {
    if (visible == null) return null;
    final sortedAll = [...?allChapters.value]
      ..sort(
        (first, second) => _compareChapters(
          first,
          second,
          sortedBy: sortedBy,
          ascending: ascending,
        ),
      );
    return buildMangaChapterListEntries(
      sortedChapters: sortedAll,
      visibleChapterIds: visible.map((chapter) => chapter.id).toSet(),
      ascending: ascending,
    );
  });
}

/// Preferred-scanlator-filtered but otherwise unfiltered list for bulk actions.
@riverpod
AsyncValue<List<ChapterDto>?> mangaChapterListForBulkActions(
  Ref ref, {
  required int mangaId,
}) => ref.watch(seriesChaptersProvider(chapterListOf(mangaId))).chapters;

@riverpod
ChapterDto? firstUnreadInFilteredChapterList(Ref ref, {required int mangaId}) {
  final isAscSorted =
      ref.watch(
        mangaChapterSortDirectionPreferenceProvider(
          mangaId: ref.watch(seriesPageIdProvider(mangaId)),
        ),
      ) ??
      DBKeys.chapterSortDirection.initial;
  final filteredList = ref
      .watch(mangaChapterListWithFilterProvider(mangaId: mangaId))
      .value;
  if (filteredList == null) {
    return null;
  } else {
    if (isAscSorted) {
      return filteredList.firstWhereOrNull(
        (element) => !element.user.isRead.ifNull(true),
      );
    } else {
      return filteredList.lastWhereOrNull(
        (element) => !element.user.isRead.ifNull(true),
      );
    }
  }
}

@riverpod
({ChapterDto? first, ChapterDto? second})? getNextAndPreviousChapters(
  Ref ref, {
  required int mangaId,
  required int chapterId,
  bool shouldAscSort = true,
  String? readerScanlatorGroup,
}) {
  final isAscSorted =
      ref.watch(
        mangaChapterSortDirectionPreferenceProvider(
          mangaId: ref.watch(seriesPageIdProvider(mangaId)),
        ),
      ) ??
      DBKeys.chapterSortDirection.initial;
  final filteredList = ref
      .watch(
        mangaChapterListWithFilterProvider(
          mangaId: mangaId,
          keepChapterId: chapterId,
          readerScanlatorGroup: readerScanlatorGroup,
        ),
      )
      .value;
  if (filteredList == null) {
    return null;
  } else {
    final current = filteredList.indexWhere(
      (element) => element.id == chapterId,
    );
    // Not in the filtered list (e.g. unread-only filter while re-reading):
    // otherwise current == -1 would resolve nextChapter to filteredList[0].
    if (current == -1) return (first: null, second: null);
    final prevChapter = current > 0 ? filteredList[current - 1] : null;
    final nextChapter = current < (filteredList.length - 1)
        ? filteredList[current + 1]
        : null;
    return (
      first: shouldAscSort && isAscSorted ? nextChapter : prevChapter,
      second: shouldAscSort && isAscSorted ? prevChapter : nextChapter,
    );
  }
}

@riverpod
class MangaChapterSort extends _$MangaChapterSort
    with SharedPreferenceEnumClientMixin<ChapterSort> {
  @override
  ChapterSort? build() =>
      initialize(DBKeys.chapterSort, enumList: ChapterSort.values);
}

@riverpod
class MangaChapterSortDirection extends _$MangaChapterSortDirection
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.chapterSortDirection);
}

@riverpod
class MangaChapterDisplayMode extends _$MangaChapterDisplayMode
    with SharedPreferenceEnumClientMixin<ChapterDisplay> {
  @override
  ChapterDisplay? build() =>
      initialize(DBKeys.chapterDisplay, enumList: ChapterDisplay.values);
}

@riverpod
class ChapterSwipeToLeft extends _$ChapterSwipeToLeft
    with SharedPreferenceEnumClientMixin<ChapterSwipeAction> {
  @override
  ChapterSwipeAction? build() => initialize(
    DBKeys.chapterSwipeToLeft,
    enumList: ChapterSwipeAction.values,
  );
}

@riverpod
class ChapterSwipeToRight extends _$ChapterSwipeToRight
    with SharedPreferenceEnumClientMixin<ChapterSwipeAction> {
  @override
  ChapterSwipeAction? build() => initialize(
    DBKeys.chapterSwipeToRight,
    enumList: ChapterSwipeAction.values,
  );
}

@riverpod
class MangaChapterFilterDownloaded extends _$MangaChapterFilterDownloaded
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.chapterFilterDownloaded);
}

@riverpod
class MangaChapterFilterUnread extends _$MangaChapterFilterUnread
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.chapterFilterUnread);
}

@riverpod
class MangaChapterFilterBookmarked extends _$MangaChapterFilterBookmarked
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.chapterFilterBookmarked);
}

@riverpod
class MangaCategoryList extends _$MangaCategoryList {
  @override
  FutureOr<Map<String, CategoryDto>?> build(int mangaId) async {
    final result = await ref
        .watch(mangaBookRepositoryProvider)
        .getMangaCategoryList(mangaId: mangaId);
    return {for (CategoryDto i in (result ?? <CategoryDto>[])) "${i.id}": i};
  }

  Future<void> refresh() async {
    final result = await AsyncValue.guard(
      () => ref
          .read(mangaBookRepositoryProvider)
          .getMangaCategoryList(mangaId: mangaId),
    );
    state = result.copyWithData(
      (data) => {for (CategoryDto i in (data ?? <CategoryDto>[])) "${i.id}": i},
    );
  }
}
