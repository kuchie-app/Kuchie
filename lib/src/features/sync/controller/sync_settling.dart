import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_library_bridge.dart';
import '../data/sync_state_store.dart';
import '../domain/sync_status.dart';
import 'server_mirror.dart';
import 'sync_controller.dart';
import 'sync_engine.dart' show SyncSeriesError;

// Neither sync provider is started for these: one nobody uses isn't running.

final _syncRunningProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(syncControllerProvider.exists) &&
      ref.watch(
        syncControllerProvider.select((sync) => sync.status is SyncInProgress),
      ),
);

final _serverSilentProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(syncControllerProvider.exists) &&
      ref.watch(
        syncControllerProvider.select(
          (sync) => sync.status is SyncWaitingForServer,
        ),
      ),
);

final _mirrorProgressProvider = Provider.autoDispose<MirrorProgress?>((ref) {
  if (!ref.watch(serverMirrorProvider.exists)) return null;
  final progress = ref.watch(serverMirrorProvider).progress;
  void changed() => ref.invalidateSelf();
  progress.addListener(changed);
  ref.onDispose(() => progress.removeListener(changed));
  return progress.value;
});

final _libraryCopyingProvider = Provider.autoDispose<bool>(
  (ref) => ref.watch(
    _mirrorProgressProvider.select(
      (progress) => progress?.library == MirrorStep.running,
    ),
  ),
);

final _extensionsCopyingProvider = Provider.autoDispose<bool>(
  (ref) => ref.watch(
    _mirrorProgressProvider.select(
      (progress) => progress?.extensions == MirrorStep.running,
    ),
  ),
);

/// Whether a sync with the server is running, or its library or extensions
/// are still being copied here. What a screen asks for meanwhile may not be
/// there yet, which is no error.
final syncSettlingProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(_syncRunningProvider) ||
      ref.watch(_libraryCopyingProvider) ||
      ref.watch(_extensionsCopyingProvider),
);

/// What an empty list of this iPhone's copy means.
enum CopyState {
  /// All is here: there is nothing.
  whole,

  /// Still being filled.
  filling,

  /// The server fell silent before all was here. It goes on by itself.
  waiting,
}

/// How far the library on this iPhone is in being filled for the first time:
/// an empty Library or Updates may only not be here yet. The server's own
/// lists are whole from the start, and later syncs bring little.
final libraryCopyProvider = Provider.autoDispose<CopyState>(
  (ref) => _libraryCopy(ref, (store) => store.lastSuccessAt == null),
);

/// The same for History, which takes longer: the series are here at once,
/// what was read in them comes in one by one.
final historyCopyProvider = Provider.autoDispose<CopyState>(
  (ref) => _libraryCopy(
    ref,
    (store) =>
        store.lastSuccessAt == null ||
        store.seriesErrors.containsValue(SyncSeriesError.interrupted.name),
  ),
);

/// What the store says is read, not watched: it is written before the status
/// that follows it.
CopyState _libraryCopy(
  Ref ref,
  bool Function(SyncStateStore store) unfinished,
) {
  if (!ref.watch(localLibraryActiveProvider)) return CopyState.whole;
  if (ref.watch(_libraryCopyingProvider)) return CopyState.filling;
  final running = ref.watch(_syncRunningProvider);
  if (!running && !ref.watch(_serverSilentProvider)) return CopyState.whole;
  final store = ref.read(syncStateStoreProvider);
  if (!store.keeps(KeepOnIphone.library) || !unfinished(store)) {
    return CopyState.whole;
  }
  return running ? CopyState.filling : CopyState.waiting;
}

/// The same for this iPhone's stores, extensions and sources, which are
/// copied beside the library and often take longer.
final extensionsCopyProvider = Provider.autoDispose<CopyState>((ref) {
  if (!ref.watch(localLibraryActiveProvider)) return CopyState.whole;
  if (ref.watch(_extensionsCopyingProvider)) return CopyState.filling;
  final brokenOff = ref.watch(
    _mirrorProgressProvider.select(
      (progress) => progress?.extensions == MirrorStep.failed,
    ),
  );
  return brokenOff && ref.watch(_serverSilentProvider)
      ? CopyState.waiting
      : CopyState.whole;
});
