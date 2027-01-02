import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../auth/data/auth_recovery_target.dart';
import '../../auth/data/auth_state.dart';
import '../../offline/data/server_reachability.dart';
import '../../onboarding/data/onboarding_complete.dart';
import '../data/suwayomi/suwayomi_reachability.dart';
import '../data/sync_state_store.dart';
import '../domain/sync_method.dart';

/// Whether the app shows the Suwayomi server's own screens, as Kuchie
/// 1.2.1's Server collection did (Kuchie 2.1): a server is connected, sync
/// isn't turned off, and the server answers and takes the login. Otherwise
/// the Local library, which keeps what the reader chose to keep on this
/// iPhone.
class ServerMode extends Notifier<bool> {
  /// The server didn't answer the last check, or refused the login: away from
  /// home, or signed out.
  bool _away = false;

  bool get away => _away;

  /// A check's result kept back while a chapter is open: switching screens
  /// would close it under the reader.
  bool? _awayAfterReading;
  int _readers = 0;

  bool get reading => _readers > 0;

  /// Goes up as a reader closes, also when the next chapter opens after it.
  final readerCloses = ValueNotifier(0);

  /// Set by the app: whether the server's screens would close what is open.
  /// They wait then, as this iPhone's copy serves it as well.
  bool Function()? holdsReturn;

  /// Runs while the server answers and its screens wait.
  Timer? _held;

  /// Whether the screens last changed because the server fell silent or
  /// answered again, not by connecting it or turning sync off.
  bool get byAnswer => _byAnswer;
  bool _byAnswer = false;

  /// Call when a reader opens; the returned function when it closes. What was
  /// read goes to the server then, unless [syncs] is false: an imported file
  /// has no place there.
  void Function() readerOpened({bool syncs = true}) {
    _readers++;
    var open = true;
    return () {
      if (!open) return;
      open = false;
      _readers--;
      if (syncs) readerCloses.value++;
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
    ref.onDispose(_release);
    final complete = ref.watch(onboardingCompleteProvider) ?? false;
    return complete && _shows;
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

  bool get _shows => wanted && !_away && _held == null;

  /// Re-reads the sync settings: after connecting, pausing, resuming or
  /// disconnecting.
  void refresh() {
    _release();
    _show(byAnswer: false);
  }

  void _show({required bool byAnswer}) {
    final server = (ref.read(onboardingCompleteProvider) ?? false) && _shows;
    if (server != state) _byAnswer = byAnswer;
    state = server;
  }

  /// The server answered or didn't.
  void setAway(bool away) {
    if (_readers > 0) {
      _awayAfterReading = away;
      return;
    }
    _awayAfterReading = null;
    if (_away == away) return;
    _away = away;
    _release();
    if (!away && _returnWaits) _hold();
    _show(byAnswer: true);
  }

  bool get _returnWaits =>
      _readers > 0 || (wanted && (holdsReturn?.call() ?? false));

  void _hold() {
    var free = 0;
    _held = Timer.periodic(const Duration(seconds: 1), (timer) async {
      free = _returnWaits ? 0 : free + 1;
      // The page that closed is still sliding away.
      if (free < 2) return;
      // It may have fallen silent again meanwhile.
      if (!await ref.read(serverAwayWatcherProvider).check()) return;
      if (_held != timer || _returnWaits) return;
      _release();
      _show(byAnswer: true);
    });
  }

  void _release() {
    _held?.cancel();
    _held = null;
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

/// Goes up each time the server answers again after staying silent: what
/// failed meanwhile loads by itself, and what was read here goes out.
class ServerReturns extends Notifier<int> {
  @override
  int build() => 0;

  void mark() => state++;
}

final serverReturnsProvider = NotifierProvider<ServerReturns, int>(
  ServerReturns.new,
);

/// What keeps the server's screens from showing anything.
enum _Away {
  /// No answer.
  silent,

  /// An answer, but the saved login no longer counts.
  refused,
}

/// Checks whether the server answers while a server is wanted: when Kuchie
/// opens or comes back, when the network changes or a request goes
/// unanswered, and again and again while it stays silent, so the app falls
/// back to this iPhone's copy away from home and returns to the server at
/// home.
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
  ProviderSubscription<bool>? _unreachable;
  ProviderSubscription<int>? _unanswered;
  ProviderSubscription<bool>? _refused;
  Timer? _retry;

  /// Runs for a minute after a check let failed requests be asked again, so
  /// one that never works isn't sent over and over.
  Timer? _askedAgain;
  Future<bool>? _checking;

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
    _unreachable ??= _ref.listen(serverUnreachableProvider, (_, unreachable) {
      if (unreachable) unawaited(check());
    });
    _refused ??= _ref.listen(needsReauthProvider, (_, refused) {
      if (refused) unawaited(check());
    });
    // Once it is known to be silent, the retries ask.
    _unanswered ??= _ref.listen(unansweredRequestsProvider, (_, _) {
      if (!_ref.read(serverModeProvider.notifier).away) unawaited(check());
    });
    unawaited(check());
  }

  /// The last check got an answer that asks for a sign-in: not away, only
  /// closed.
  bool signInNeeded = false;

  /// Whether a wanted server answers now. Asked while a check runs, its
  /// answer counts.
  Future<bool> check() {
    if (!_ref.read(serverModeProvider.notifier).wanted) {
      return Future.value(false);
    }
    return _checking ??= _check().whenComplete(() => _checking = null);
  }

  Future<bool> _check() async {
    final mode = _ref.read(serverModeProvider.notifier);
    _slept = false;
    var found = await _ask();
    if (found != null && !mode.away) {
      // A refusal is an answer: nothing to wait for.
      if (found == _Away.silent) await Future<void>.delayed(confirmAfter);
      found = await _ask();
    }
    final away = found != null;
    if (away && _slept) {
      // Back already: ask again. Still hidden: coming back asks.
      return WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed &&
          await _check();
    }
    // What went unanswered before says nothing any more: lists ask again.
    if (!away &&
        _ref.read(serverUnreachableProvider) &&
        (mode.away || !(_askedAgain?.isActive ?? false))) {
      _askedAgain?.cancel();
      _askedAgain = Timer(const Duration(minutes: 1), () {});
      _ref.read(serverUnreachableProvider.notifier).set(false);
    }
    signInNeeded = found == _Away.refused;
    mode.setAway(away);
    if (signInNeeded) {
      unawaited(
        _ref.read(authModeReconcilerProvider).reconcile(authFailure: true),
      );
    } else if (!away) {
      unawaited(_ref.read(authModeReconcilerProvider).answered());
    }
    _retry?.cancel();
    if (away) {
      final wait = _retries[_misses.clamp(0, _retries.length - 1)];
      _misses++;
      _retry = Timer(Duration(seconds: wait), () => unawaited(check()));
    } else if (_misses > 0) {
      _misses = 0;
      _ref.read(serverReturnsProvider.notifier).mark();
    }
    return !away;
  }

  /// The reader signed in: the server's screens come back now. A check that
  /// was under way still asked with the old login.
  Future<void> signedIn() async {
    if (!await check()) await check();
  }

  /// Null while the server's screens have something to show.
  Future<_Away?> _ask() async {
    try {
      return switch (await _ref.read(suwayomiReachabilityProvider).probe()) {
        SuwayomiUnreachable() => _Away.silent,
        SuwayomiAuthFailed() => _Away.refused,
        SuwayomiReachable() || SuwayomiIdentityChanged() => null,
      };
    } catch (_) {
      return _Away.silent;
    }
  }

  void dispose() {
    _retry?.cancel();
    _askedAgain?.cancel();
    _unreachable?.close();
    _unanswered?.close();
    _refused?.close();
    _lifecycle?.dispose();
    unawaited(_network?.cancel());
  }
}

final serverAwayWatcherProvider = Provider<ServerAwayWatcher>((ref) {
  final watcher = ServerAwayWatcher(ref);
  ref.onDispose(watcher.dispose);
  return watcher;
});
