import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show ProviderBase;

import '../domain/sync_status.dart';
import 'server_mirror.dart';
import 'sync_controller.dart';

/// Whether a sync with the server is running, or its library or extensions
/// are still being copied here. What a screen asks for meanwhile may not be
/// there yet, which is no error.
///
/// Neither sync provider is started for this: one nobody uses isn't running.
final syncSettlingProvider = Provider.autoDispose<bool>((ref) {
  if (_started(ref, syncControllerProvider) &&
      ref.watch(
        syncControllerProvider.select((sync) => sync.status is SyncInProgress),
      )) {
    return true;
  }
  if (!_started(ref, serverMirrorProvider)) return false;
  final progress = ref.watch(serverMirrorProvider).progress;
  bool copying() =>
      progress.value.library == MirrorStep.running ||
      progress.value.extensions == MirrorStep.running;
  final now = copying();
  void changed() {
    if (copying() != now) ref.invalidateSelf();
  }

  progress.addListener(changed);
  ref.onDispose(() => progress.removeListener(changed));
  return now;
});

// The replacement its deprecation names isn't in this Riverpod yet.
// ignore: deprecated_member_use
bool _started(Ref ref, ProviderBase<Object?> provider) => ref.exists(provider);
