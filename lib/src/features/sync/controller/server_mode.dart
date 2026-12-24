import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../onboarding/data/onboarding_complete.dart';
import '../data/suwayomi/suwayomi_reachability.dart';
import '../data/sync_state_store.dart';
import '../domain/sync_method.dart';

/// Whether the app shows the Suwayomi server's own screens, as Kuchie
/// 1.2.1's Server collection did (Kuchie 2.1): a server is connected, sync
/// isn't turned off, and the server answers. Otherwise the Local library,
/// which keeps what the reader chose to keep on this iPhone.
class ServerMode extends Notifier<bool> {
  /// The server didn't answer the last check: away from home.
  bool _away = false;

  bool get away => _away;

  /// A check's result kept back while a chapter is open: switching screens
  /// would close it under the reader.
  bool? _awayAfterReading;
  int _readers = 0;

  /// Call when a reader opens; the returned function when it closes.
  void Function() readerOpened() {
    _readers++;
    var open = true;
    return () {
      if (!open) return;
      open = false;
      _readers--;
      if (_readers > 0 || _awayAfterReading == null) return;
      // Changing chapter closes one reader and opens the next right away.
      Timer(const Duration(milliseconds: 500), () {
        final away = _awayAfterReading;
        if (_readers > 0 || away == null || !ref.mounted) return;
        _awayAfterReading = null;
        setAway(away);
      });
    };
  }

  @override
  bool build() {
    final complete = ref.watch(onboardingCompleteProvider) ?? false;
    return complete && wanted && !_away;
  }

  SyncStateStore get _store => ref.read(syncStateStoreProvider);

  /// Connected, sync on, the connect flow finished, and not disconnecting.
  bool get wanted {
    final store = _store;
    final connected =
        store.method == SyncMethod.suwayomi || store.connectChoice != null;
    return connected &&
        !store.paused &&
        store.serverUi &&
        !ref.read(syncLeavingProvider);
  }

  /// Re-reads the sync settings: after connecting, pausing, resuming or
  /// disconnecting.
  void refresh() => state =
      (ref.read(onboardingCompleteProvider) ?? false) && wanted && !_away;

  /// The server answered or didn't.
  void setAway(bool away) {
    if (_readers > 0) {
      _awayAfterReading = away;
      return;
    }
    if (_away == away) return;
    _away = away;
    refresh();
  }
}

final serverModeProvider = NotifierProvider<ServerMode, bool>(ServerMode.new);

/// A disconnect still finishing in the background. The screens already show
/// the Local library and sync as off, so the reader never waits for it.
class SyncLeaving extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool leaving) => state = leaving;
}

final syncLeavingProvider = NotifierProvider<SyncLeaving, bool>(
  SyncLeaving.new,
);

/// Checks whether the server answers while a server is wanted: when Kuchie
/// opens or comes back, when the network changes, and again and again while
/// it doesn't, so the app falls back to this iPhone's copy away from home and
/// returns to the server at home.
class ServerAwayWatcher {
  ServerAwayWatcher(
    this._ref, {
    this.confirmAfter = const Duration(seconds: 2),
  });

  final Ref _ref;

  /// The pause before a silent server is asked once more. The network takes a
  /// moment after the phone wakes, and one miss used to swap every screen.
  final Duration confirmAfter;

  /// The waits between checks while the server is silent, the last repeating.
  static const _retries = [5, 10, 20, 40, 60];
  int _misses = 0;
  StreamSubscription<List<ConnectivityResult>>? _network;
  AppLifecycleListener? _lifecycle;
  Timer? _retry;
  bool _checking = false;

  /// Kuchie went to the background during a check: its result says nothing.
  bool _slept = false;

  /// Begins watching; safe to call more than once.
  void start() {
    _network ??= Connectivity().onConnectivityChanged.listen(
      (_) => unawaited(check()),
      onError: (Object _) {},
    );
    _lifecycle ??= AppLifecycleListener(
      onHide: () => _slept = true,
      onResume: () => unawaited(check()),
    );
    unawaited(check());
  }

  Future<void> check() async {
    final mode = _ref.read(serverModeProvider.notifier);
    if (!mode.wanted || _checking) return;
    _checking = true;
    _slept = false;
    bool away;
    try {
      away = await _silent();
      if (away && !mode.away) {
        await Future<void>.delayed(confirmAfter);
        away = await _silent();
      }
    } finally {
      _checking = false;
    }
    if (away && _slept) {
      // Back already: ask again. Still hidden: coming back asks.
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(check());
      }
      return;
    }
    mode.setAway(away);
    _retry?.cancel();
    if (away) {
      final wait = _retries[_misses.clamp(0, _retries.length - 1)];
      _misses++;
      _retry = Timer(Duration(seconds: wait), () => unawaited(check()));
    } else {
      _misses = 0;
    }
  }

  /// A login problem is the server's to show; only silence means away.
  Future<bool> _silent() async {
    try {
      final reachability = await _ref
          .read(suwayomiReachabilityProvider)
          .probe();
      return reachability is SuwayomiUnreachable;
    } catch (_) {
      return true;
    }
  }

  void dispose() {
    _retry?.cancel();
    _lifecycle?.dispose();
    unawaited(_network?.cancel());
  }
}

final serverAwayWatcherProvider = Provider<ServerAwayWatcher>((ref) {
  final watcher = ServerAwayWatcher(ref);
  ref.onDispose(watcher.dispose);
  return watcher;
});
