import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'server_mirror.dart';
import 'server_mode.dart';
import 'server_transfers.dart';
import 'sync_background.dart';
import 'sync_controller.dart';
import 'sync_engine.dart';
import 'sync_engine_provider.dart';

/// When a sync cycle runs on its own (design 4.4): Kuchie coming to the
/// foreground at most every 5 minutes, the network or the server coming back,
/// and 10 seconds after the reader stops reading. Manual syncs go straight to
/// the engine. Cycles stop when Kuchie goes to the background, and go on when
/// it returns.
class SyncScheduler {
  SyncScheduler({
    required this.engine,
    Stream<List<ConnectivityResult>>? connectivity,
    DateTime Function()? clock,
    this.foregroundGap = const Duration(minutes: 5),
    this.readDelay = const Duration(seconds: 10),
    Future<void> Function(bool enabled)? background,
    this.transfers,
    this.afterSync,
    this.reading,
    this.serverAnswers,
  }) : _connectivity = connectivity,
       _clock = clock ?? DateTime.now,
       _background = background;

  final SyncEngine engine;
  final Stream<List<ConnectivityResult>>? _connectivity;
  final DateTime Function() _clock;
  final Future<void> Function(bool enabled)? _background;
  final Duration foregroundGap;
  final Duration readDelay;

  /// Server downloads and moves, checked with every cycle.
  final ServerTransfers? transfers;

  /// Runs after each cycle: keeps the copy on this iPhone current.
  final Future<void> Function()? afterSync;

  /// Whether a chapter is open: no cycle starts under the reader's scrolling.
  final bool Function()? reading;

  /// Whether the server answers now; while it doesn't it is asked again and
  /// again, and [serverBack] follows.
  final Future<bool> Function()? serverAnswers;

  StreamSubscription<List<ConnectivityResult>>? _network;
  bool? _online;
  Timer? _afterRead;
  DateTime? _lastForeground;
  bool _started = false;
  bool _disposed = false;
  bool _sendingRead = false;

  /// What was read last is still on its way to the server; for 20 seconds at
  /// most, as it may have joined a long first sync.
  bool get readGoesOut => _afterRead != null || _sendingRead;

  /// Going to the background stopped a cycle, or came before the one due
  /// after reading.
  bool _interrupted = false;
  bool? _backgroundOn;

  /// Begins listening; safe to call more than once.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(engine.prepare().catchError((Object _) {}));
    unawaited(syncSettingsChanged());
    _network = _connectivity?.listen((results) {
      final online = results.any((result) => result != ConnectivityResult.none);
      final cameBack = _online == false && online;
      _online = online;
      if (cameBack) unawaited(_run());
    }, onError: (Object _) {});
    appShown();
  }

  /// Kuchie came to the foreground.
  void appShown() {
    final now = _clock();
    final last = _lastForeground;
    if (!_interrupted && last != null && now.difference(last) < foregroundGap) {
      return;
    }
    _interrupted = false;
    _lastForeground = now;
    unawaited(_run());
  }

  /// Kuchie went to the background: what is sent so far stays sent.
  void appHidden() {
    if (engine.isRunning || _afterRead != null) _interrupted = true;
    _afterRead?.cancel();
    _afterRead = null;
    engine.cancel();
    transfers?.stopWatching();
  }

  /// The server answers again after being silent: what changed here meanwhile
  /// goes out now, whatever wait the failures had set.
  Future<void> serverBack() async {
    // One that began while the server was silent may still be failing.
    final before = await engine.running;
    if (_disposed || before?.outcome == SyncOutcome.synced) return;
    engine.forgetFailures();
    unawaited(_run());
  }

  /// The reader closed: what was read goes out, and comes to this iPhone's
  /// copy, soon.
  void notifyChapterRead() {
    if (_disposed || !engine.enabled) return;
    _afterRead?.cancel();
    _afterRead = Timer(readDelay, () async {
      _afterRead = null;
      // The next chapter is open; closing that one asks again.
      if (reading?.call() ?? false) return;
      _sendingRead = true;
      try {
        await _run().timeout(const Duration(seconds: 20), onTimeout: () {});
      } finally {
        _sendingRead = false;
      }
    });
  }

  /// Sync turned on or off: background refresh follows it.
  Future<void> syncSettingsChanged() async {
    final enabled = engine.enabled;
    if (_backgroundOn == enabled) return;
    _backgroundOn = enabled;
    try {
      await _background?.call(enabled);
    } catch (_) {
      _backgroundOn = null;
      // Background refresh is a bonus (design 4.4); foreground still syncs.
    }
  }

  /// The server went silent in a cycle: it goes on now if the server answers
  /// after all (it restarted), else once it does.
  Future<void> goOn() async {
    if (!(await serverAnswers?.call() ?? false) || _disposed) return;
    // [serverBack] was quicker.
    if (engine.isRunning) return;
    engine.forgetFailures();
    unawaited(_run(again: false));
  }

  /// Completes once the cycle is through; what follows it goes on behind.
  Future<void> _run({bool again = true}) async {
    if (!engine.enabled) return;
    final report = await engine.sync();
    if (report.outcome == SyncOutcome.unreachable && again) {
      unawaited(goOn());
    }
    unawaited(_followUp());
  }

  Future<void> _followUp() async {
    await syncSettingsChanged();
    await transfers?.run().catchError((Object _) {});
    await afterSync?.call().catchError((Object _) {});
  }

  void dispose() {
    _disposed = true;
    _afterRead?.cancel();
    unawaited(_network?.cancel());
  }
}

final syncSchedulerProvider = Provider<SyncScheduler>((ref) {
  final mode = ref.read(serverModeProvider.notifier);
  final scheduler = SyncScheduler(
    engine: ref.watch(syncEngineProvider),
    connectivity: Connectivity().onConnectivityChanged,
    background: scheduleBackgroundSync,
    transfers: ref.watch(serverTransfersProvider),
    afterSync: () => ref.read(serverMirrorProvider).maintain(),
    reading: () => mode.reading,
    serverAnswers: () => ref.read(serverAwayWatcherProvider).check(),
  );
  mode.readerCloses.addListener(scheduler.notifyChapterRead);
  final lifecycle = AppLifecycleListener(
    onShow: scheduler.appShown,
    onHide: scheduler.appHidden,
  );
  ref.listen(
    serverReturnsProvider,
    (_, _) => unawaited(scheduler.serverBack()),
  );
  ref.onDispose(() {
    mode.readerCloses.removeListener(scheduler.notifyChapterRead);
    lifecycle.dispose();
    scheduler.dispose();
  });
  return scheduler;
});

/// The scheduler for as long as Kuchie is open, with someone listening to it:
/// Kuchie can open on any tab, and what the first cycle told nobody was lost.
/// The Library then said "Synced" of a server that never answered.
final syncServiceProvider = Provider<SyncScheduler>((ref) {
  ref.listen(syncControllerProvider, (_, _) {});
  return ref.watch(syncSchedulerProvider);
});
