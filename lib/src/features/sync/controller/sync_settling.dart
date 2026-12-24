import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_library_bridge.dart';
import '../data/sync_state_store.dart';
import '../domain/sync_status.dart';
import 'server_mirror.dart';
import 'sync_controller.dart';

// Neither sync provider is started for these: one nobody uses isn't running.

final _syncRunningProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(syncControllerProvider.exists) &&
      ref.watch(
        syncControllerProvider.select((sync) => sync.status is SyncInProgress),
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

/// Whether the library on this iPhone is still being filled for the first
/// time: an empty Library or History only isn't here yet. The server's own
/// lists are whole from the start, and later syncs bring little.
final libraryFillingProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(localLibraryActiveProvider) &&
      (ref.watch(_libraryCopyingProvider) ||
          (ref.watch(_syncRunningProvider) &&
              ref.read(syncStateStoreProvider).lastSuccessAt == null)),
);

/// The same for this iPhone's stores, extensions and sources, which are
/// copied beside the library and often take longer.
final extensionsFillingProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(localLibraryActiveProvider) &&
      ref.watch(_extensionsCopyingProvider),
);
