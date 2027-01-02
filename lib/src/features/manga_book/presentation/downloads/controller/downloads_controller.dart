import 'package:flutter/foundation.dart' show mapEquals;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../account/data/account_providers.dart';
import '../../../../account/domain/account_access.dart';
import '../../../../auth/data/auth_credentials_store.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../data/downloads/downloads_repository.dart';
import '../../../data/downloads/server_downloaded_titles.dart';
import '../../../domain/downloads/downloads_model.dart';
import '../../../domain/downloads/graphql/__generated__/fragment.graphql.dart';
import '../../../domain/downloads_queue/downloads_queue_model.dart';

part 'downloads_controller.g.dart';

@riverpod
Stream<DownloadUpdatesDto?> downloadUpdates(Ref ref) =>
    ref.watch(downloadsRepositoryProvider).downloadStatusSubscription();

@riverpod
Future<DownloadStatusDto?> downloadStatus(Ref ref) =>
    ref.watch(downloadsRepositoryProvider).getDownloadStatus();

@riverpod
class DownloadsMap extends _$DownloadsMap {
  void updateDownloadStatus(Fragment$DownloadUpdatesDto? downloadStatusDto) {
    final previous = stateOrNull;
    if (previous == null || downloadStatusDto == null) return;
    Map<int, DownloadDto>? changes;
    final initial = downloadStatusDto.initial;
    if (initial != null) {
      // The first message on each connection contains the entire queue.
      final snapshot = {
        for (final download in initial) download.chapter.id: download,
      };
      if (!mapEquals(snapshot, previous)) changes = snapshot;
    }
    DownloadDto? current(int id) => (changes ?? previous)[id];
    void put(DownloadDto download) {
      final id = download.chapter.id;
      if (_moving > 0) {
        // The list shows where the move ends, not each step of it.
        download = download.copyWith(
          position: current(id)?.position ?? download.position,
        );
      }
      if (current(id) != download) {
        (changes ??= {...previous})[id] = download;
      }
    }

    // Only structural queue changes supersede a re-read; percentage ticks must not starve it.
    var structural = initial != null;
    final finishedTitles = <int>{};
    for (final element in downloadStatusDto.updates) {
      final chapterId = element.download.chapter.id;
      if (element.type == DownloadUpdateType.FINISHED) {
        finishedTitles.add(element.download.manga.id);
      }
      switch (element.type) {
        case DownloadUpdateType.DEQUEUED:
        case DownloadUpdateType.FINISHED:
          structural = true;
          if (current(chapterId) != null) {
            (changes ??= {...previous}).remove(chapterId);
          }
          break;
        case DownloadUpdateType.PROGRESS:
          final existing = current(chapterId);
          if (existing == null ||
              existing.position != element.download.position) {
            structural = true;
          }
          put(element.download);
          break;
        case DownloadUpdateType.QUEUED:
        case DownloadUpdateType.POSITION:
        case DownloadUpdateType.PAUSED:
        case DownloadUpdateType.ERROR:
        case DownloadUpdateType.STOPPED:
          structural = true;
          put(element.download);
          break;
        case DownloadUpdateType.$unknown:
          throw UnimplementedError();
      }
    }
    _recordFinished(finishedTitles);
    if (changes case final queue?) {
      _publish(queue, structural: structural);
    } else if (structural) {
      // A duplicate structural event can still supersede an in-flight query.
      _generation++;
    }
  }

  /// Remembers when titles finished, for the Downloaded list's order.
  void _recordFinished(Set<int> mangaIds) {
    if (mangaIds.isEmpty) return;
    try {
      ref.read(serverDownloadHistoryProvider.notifier).recordFinished(mangaIds);
    } catch (_) {
      // Ordering is best effort; the list falls back to fetch times.
    }
  }

  bool _reconciling = false;
  bool _restartRequested = false;

  /// Keep reconciliation pending until a full re-read lands; ordinary deltas cannot recover lost updates.
  bool _reconcileNeeded = false;

  /// Structural writes invalidate snapshots captured by an earlier generation.
  int _generation = 0;

  /// Moves the server is still working through.
  int _moving = 0;

  void _publish(Map<int, DownloadDto> queue, {bool structural = true}) {
    state = queue;
    if (structural) _generation++;
  }

  static const _maxReconcileAttempts = 3;
  static const _maxReconcileFailures = 3;

  /// Back off failed reads; retrying a superseded snapshot is safe.
  int _consecutiveFailures = 0;

  /// Single-flight re-read after dropped deltas; reject stale snapshots and repeat if [moreDropped].
  Future<void> _reconcileQueue({bool moreDropped = false}) async {
    // Dropped deltas do not imply server recovery, so preserve failure backoff.
    if (_consecutiveFailures >= _maxReconcileFailures) return;
    if (_reconciling) {
      if (moreDropped) _restartRequested = true;
      return;
    }
    _reconciling = true;
    try {
      for (var attempt = 0; attempt < _maxReconcileAttempts; attempt++) {
        _restartRequested = false;
        final generation = _generation;
        DownloadStatusDto? fresh;
        try {
          fresh = await ref
              .read(downloadsRepositoryProvider)
              .getDownloadStatus();
        } catch (_) {
          // Leave reconciliation pending for retries until the failure limit is reached.
          _consecutiveFailures++;
          return;
        }
        if (!ref.mounted) return;
        if (generation == _generation && !_restartRequested) {
          _publish(getStateFromUpdates(fresh));
          _consecutiveFailures = 0;
          _reconcileNeeded = false;
          return;
        }
      }
      // Leave reconciliation pending for the next message instead of retrying indefinitely.
    } finally {
      _reconciling = false;
    }
  }

  @override
  Map<int, DownloadDto> build() {
    // Local mode has no server queue to listen to.
    if (ref.watch(localLibraryActiveProvider)) return const {};
    // Defer subscription writes because emissions can arrive during widget build.
    ref.listen(downloadUpdatesProvider, (_, next) {
      Future.microtask(() {
        if (!ref.mounted) return;
        // Past maxUpdates the server drops deltas; refetch in place to keep the queue visible.
        final dropped = next.value?.omittedUpdates ?? false;
        if (dropped) {
          _reconcileNeeded = true;
        } else {
          updateDownloadStatus(next.value);
        }
        if (_reconcileNeeded) _reconcileQueue(moreDropped: dropped);
      });
    });
    final downloadStatusDto = ref.watch(downloadStatusProvider).value;
    // A rebuild supersedes in-flight reads and resets failure backoff for an explicit retry.
    _generation++;
    _consecutiveFailures = 0;
    return getStateFromUpdates(downloadStatusDto);
  }

  Map<int, DownloadDto> getStateFromUpdates(
    DownloadStatusDto? downloadStatusDto,
  ) {
    final downloadsMap = <int, DownloadDto>{};
    for (final element in [...?downloadStatusDto?.queue]) {
      downloadsMap[element.chapter.id] = element;
    }
    return downloadsMap;
  }

  Future<bool> reorder(int chapterId, int to) async {
    final current = ref
        .read(authCredentialsStoreProvider.notifier)
        .captureSession();
    final repo = ref.read(downloadsRepositoryProvider);
    final before = state;
    final queue = _ordered();
    final from = queue.indexWhere((d) => d.chapter.id == chapterId);
    if (from >= 0) {
      // The row stays where it was dropped while the server is asked.
      final download = queue.removeAt(from);
      _publishOrder(queue..insert(to.clamp(0, queue.length), download));
    }
    _moving++;
    final result = await AsyncValue.guard(
      () => repo.reorderDownload(chapterId, to),
    );
    _moving--;
    if (!ref.mounted || !current()) return false;
    if (result.hasError) {
      result.showToastOnError(ref.read(toastProvider));
      _publish(before);
      return false;
    } else {
      if (_moving == 0) _publish(getStateFromUpdates(result.value));
      return true;
    }
  }

  List<DownloadDto> _ordered() =>
      state.values.toList()..sort((a, b) => a.position.compareTo(b.position));

  void _publishOrder(List<DownloadDto> queue) => _publish({
    for (final (place, download) in queue.indexed)
      download.chapter.id: download.copyWith(position: place),
  });

  Future<void> moveChapters(List<int> chapterIds, {required bool toTop}) async {
    final ids = chapterIds.toSet();
    final before = state;
    final queue = _ordered();
    final ordered = queue.where((d) => ids.contains(d.chapter.id)).toList();
    if (ordered.isEmpty) return;
    final others = queue.where((d) => !ids.contains(d.chapter.id));
    // The server takes one chapter at a time; the list shows the end of it.
    _publishOrder(toTop ? [...ordered, ...others] : [...others, ...ordered]);
    final repo = ref.read(downloadsRepositoryProvider);
    final current = ref
        .read(authCredentialsStoreProvider.notifier)
        .captureSession();
    DownloadStatusDto? last;
    var silent = false;
    _moving++;
    try {
      for (final download in toTop ? ordered.reversed : ordered) {
        final result = await AsyncValue.guard(
          () => repo.reorderDownload(
            download.chapter.id,
            toTop ? 0 : queue.length - 1,
          ),
        );
        if (!ref.mounted || !current()) return;
        // Later moves stack on stale positions after a failed reorder.
        if (result.hasError) {
          result.showToastOnError(ref.read(toastProvider));
          last = await _queueNow(repo);
          silent = last == null;
          break;
        }
        last = result.value;
      }
    } finally {
      _moving--;
    }
    if (!ref.mounted || _moving > 0) return;
    if (silent) {
      _publish(before);
    } else if (last != null) {
      _publish(getStateFromUpdates(last));
    }
  }

  /// The queue as the server has it, or null when it doesn't say.
  Future<DownloadStatusDto?> _queueNow(DownloadsRepository repo) async {
    try {
      return await repo.getDownloadStatus();
    } catch (_) {
      return null;
    }
  }

  Future<void> moveSeries(int mangaId, {required bool toTop}) => moveChapters([
    for (final d in state.values)
      if (d.manga.id == mangaId) d.chapter.id,
  ], toTop: toTop);

  /// Bulk clear may omit DEQUEUED events; clear locally and refetch the authoritative queue.
  Future<void> clearAll() async {
    await ref.read(downloadsRepositoryProvider).clearDownloads();
    if (!ref.mounted) return;
    _publish({});
    ref.invalidate(downloadStatusProvider);
  }

  /// Dequeues [chapterIds]; survivors are still requested by another account.
  Future<Set<int>> cancelQueuedChapters(List<int> chapterIds) async {
    final repo = ref.read(downloadsRepositoryProvider);
    final ids = chapterIds.toSet();
    final before = state;
    // They leave the list at once; the server's answer puts back those that
    // stay.
    _publish({
      for (final entry in before.entries)
        if (!ids.contains(entry.key)) entry.key: entry.value,
    });
    try {
      await repo.removeChaptersFromDownloadQueue(chapterIds);
    } catch (_) {
      final fresh = await _queueNow(repo);
      if (ref.mounted) {
        _publish(fresh == null ? before : getStateFromUpdates(fresh));
      }
      rethrow;
    }
    final fresh = await repo.getDownloadStatus();
    if (ref.mounted && fresh != null) _publish(getStateFromUpdates(fresh));
    final remaining = stateOrNull ?? const <int, DownloadDto>{};
    return {
      for (final id in chapterIds)
        if (remaining.containsKey(id)) id,
    };
  }
}

@riverpod
DownloadDto? downloadsFromId(Ref ref, int chapterId) =>
    ref.watch(downloadsMapProvider.select((map) => map[chapterId]));

final _downloadsLayoutProvider = Provider.autoDispose((ref) {
  return ref.watch(downloadsMapProvider.select(_DownloadQueueLayout.new));
});

// Queue controls and grouping only depend on this metadata. Progress remains
// available from downloadsFromIdProvider for live row updates.
class _DownloadQueueLayout {
  const _DownloadQueueLayout(this.queue);

  final Map<int, DownloadDto> queue;

  static ({int position, bool mine, bool error, String? source}) _layoutOf(
    DownloadDto download,
  ) => (
    position: download.position,
    mine: isMyDownload(download),
    error: download.state == DownloadState.ERROR,
    source: download.manga.source?.id,
  );

  @override
  bool operator ==(Object other) {
    if (other is! _DownloadQueueLayout || queue.length != other.queue.length) {
      return false;
    }
    for (final entry in queue.entries) {
      final candidate = other.queue[entry.key];
      if (candidate == null ||
          (!identical(entry.value, candidate) &&
              _layoutOf(entry.value) != _layoutOf(candidate))) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    queue.entries.map((entry) => (entry.key, _layoutOf(entry.value))),
  );
}

final downloadsErroredChapterIdsProvider = Provider.autoDispose<List<int>>(
  (ref) => [
    for (final download in ref.watch(_downloadsLayoutProvider).queue.values)
      if (download.state == DownloadState.ERROR) download.chapter.id,
  ],
);

final downloadsSourceIdsProvider = Provider.autoDispose<Map<int, String?>>(
  (ref) => {
    for (final entry in ref.watch(_downloadsLayoutProvider).queue.entries)
      entry.key: entry.value.manga.source?.id,
  },
);

@riverpod
List<int> downloadsChapterIds(Ref ref) {
  final downloads = ref.watch(_downloadsLayoutProvider).queue.values.toList();
  downloads.sort((a, b) => a.position.compareTo(b.position));
  return downloads.map((d) => d.chapter.id).toList();
}

@riverpod
bool manageAllDownloads(Ref ref) {
  final access = ref.watch(settledAccountAccessProvider);
  return access.canManageUsers ||
      access.capability == AccountCapability.unsupported;
}

bool isMyDownload(DownloadDto download) => download.manga.user.inLibrary;

@riverpod
({bool manageAll, List<int> mineIds, List<int> visibleIds}) downloadsVisibility(
  Ref ref,
) {
  final manageAll = ref.watch(manageAllDownloadsProvider);
  final ordered = ref.watch(downloadsChapterIdsProvider);
  final map = ref.watch(_downloadsLayoutProvider).queue;
  final mineIds = [
    for (final id in ordered)
      if (map[id] case final download? when isMyDownload(download)) id,
  ];
  return (
    manageAll: manageAll,
    mineIds: mineIds,
    visibleIds: manageAll ? ordered : mineIds,
  );
}

@riverpod
bool showDownloadsFAB(Ref ref) => ref.watch(downloadsMapProvider).isNotEmpty;

/// A paused queue may emit no run state; fall back to the query.
@riverpod
DownloaderState? downloaderRunState(Ref ref) {
  final live = ref.watch(downloadUpdatesProvider).value?.state;
  final queried = ref.watch(downloadStatusProvider).value?.state;
  return live ?? queried;
}
