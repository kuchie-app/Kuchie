import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/sync/controller/server_mirror.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/features/sync/controller/server_transfers.dart';
import 'package:kuchie/src/features/sync/controller/sync_controller.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine_provider.dart';
import 'package:kuchie/src/features/sync/controller/sync_scheduler.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/domain/sync_method.dart';
import 'package:kuchie/src/features/sync/domain/sync_status.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts cycles instead of running them.
class _CountingEngine extends SyncEngine {
  _CountingEngine(SyncStateStore store)
    : super(
        catalog: () => throw UnimplementedError(),
        store: store,
        probe: () => throw UnimplementedError(),
        backendAt: (_) => throw UnimplementedError(),
        localSources: () => throw UnimplementedError(),
        ensureServerIdentity: (_) => throw UnimplementedError(),
      );

  var cycles = 0;
  var cancels = 0;
  var forgotten = 0;
  Future<SyncReport>? cycle;
  Future<SyncReport>? slow;
  var outcome = SyncOutcome.synced;

  @override
  bool get isRunning => cycle != null;

  @override
  Future<SyncReport>? get running => cycle;

  @override
  void forgetFailures() => forgotten++;

  @override
  Future<void> prepare() async {}

  @override
  Future<SyncReport> sync({bool manual = false}) async {
    cycles++;
    return slow ?? SyncReport(outcome);
  }

  @override
  void cancel({bool keep = true}) => cancels++;
}

class _NoTransfers extends Fake implements ServerTransfers {
  @override
  Future<void> run() async {}

  @override
  void stopWatching() {}
}

class _NoMirror extends Fake implements ServerMirror {
  @override
  Future<void> maintain() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences preferences;
  late SyncStateStore store;
  late _CountingEngine engine;
  late StreamController<List<ConnectivityResult>> network;
  late DateTime now;
  late List<bool> background;

  SyncScheduler scheduler() => SyncScheduler(
    engine: engine,
    connectivity: network.stream,
    clock: () => now,
    background: (enabled) async => background.add(enabled),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    store = SyncStateStore(preferences);
    await store.setConnectChoice(ConnectChoice.merge);
    engine = _CountingEngine(store);
    network = StreamController.broadcast();
    now = DateTime.utc(2026, 11, 28, 9);
    background = [];
  });

  tearDown(() => network.close());

  test('opening Kuchie syncs, at most every five minutes', () async {
    final schedule = scheduler()..start();
    await pumpEventQueue();
    expect(engine.cycles, 1);
    now = now.add(const Duration(minutes: 4));
    schedule.appShown();
    expect(engine.cycles, 1);
    now = now.add(const Duration(minutes: 2));
    schedule.appShown();
    expect(engine.cycles, 2);
    schedule.dispose();
  });

  test('the network coming back syncs', () async {
    final schedule = scheduler()..start();
    network.add([ConnectivityResult.wifi]);
    await pumpEventQueue();
    expect(engine.cycles, 1, reason: 'only the opening cycle');
    network.add([ConnectivityResult.none]);
    network.add([ConnectivityResult.wifi]);
    await pumpEventQueue();
    expect(engine.cycles, 2);
    schedule.dispose();
  });

  test('reading sends progress ten seconds after it stops', () {
    fakeAsync((async) {
      final schedule = scheduler()
        ..start()
        ..notifyChapterRead();
      async.elapse(const Duration(seconds: 5));
      schedule.notifyChapterRead();
      async.elapse(const Duration(seconds: 9));
      expect(engine.cycles, 1, reason: 'only the opening cycle');
      async.elapse(const Duration(seconds: 1));
      expect(engine.cycles, 2);
      schedule.dispose();
    });
  });

  test('tells while what was read is still on its way out', () {
    fakeAsync((async) {
      final schedule = scheduler();
      expect(schedule.readGoesOut, isFalse);
      schedule.notifyChapterRead();
      expect(schedule.readGoesOut, isTrue);
      final cycle = Completer<SyncReport>();
      engine.slow = cycle.future;
      async.elapse(const Duration(seconds: 15));
      expect(schedule.readGoesOut, isTrue);
      cycle.complete(const SyncReport(SyncOutcome.synced));
      async.elapse(Duration.zero);
      expect(schedule.readGoesOut, isFalse);

      // A long first sync doesn't count for ever.
      engine.slow = Completer<SyncReport>().future;
      schedule.notifyChapterRead();
      async.elapse(const Duration(seconds: 25));
      expect(schedule.readGoesOut, isTrue);
      async.elapse(const Duration(seconds: 6));
      expect(schedule.readGoesOut, isFalse);
      schedule.dispose();
    });
  });

  test('going to the background stops the cycle and the pending push', () {
    fakeAsync((async) {
      final schedule = scheduler()
        ..start()
        ..notifyChapterRead()
        ..appHidden();
      async.elapse(const Duration(seconds: 30));
      expect(engine.cancels, 1);
      expect(engine.cycles, 1);
      schedule.dispose();
    });
  });

  test('what the background stopped goes on when Kuchie returns', () async {
    final schedule = scheduler()..start();
    await pumpEventQueue();
    engine.cycle = Completer<SyncReport>().future;
    schedule.appHidden();
    engine.cycle = null;
    now = now.add(const Duration(minutes: 1));
    schedule.appShown();
    expect(engine.cycles, 2);
    // Nothing was stopped the next time: the five minutes count again.
    schedule
      ..appHidden()
      ..appShown();
    expect(engine.cycles, 2);
    // So does the cycle due after reading.
    schedule
      ..notifyChapterRead()
      ..appHidden()
      ..appShown();
    expect(engine.cycles, 3);
    schedule.dispose();
  });

  test('no cycle starts while the next chapter is open', () {
    fakeAsync((async) {
      var reading = true;
      final schedule = SyncScheduler(
        engine: engine,
        clock: () => now,
        reading: () => reading,
      )..notifyChapterRead();
      async.elapse(const Duration(seconds: 30));
      expect(engine.cycles, 0);
      reading = false;
      schedule.notifyChapterRead();
      async.elapse(const Duration(seconds: 30));
      expect(engine.cycles, 1);
      schedule.dispose();
    });
  });

  test('the server answering again syncs, unless a cycle just did', () async {
    final schedule = scheduler();
    await schedule.serverBack();
    expect((engine.cycles, engine.forgotten), (1, 1));
    // One that began while it was silent fails: once more.
    engine.cycle = Future.value(const SyncReport(SyncOutcome.unreachable));
    await schedule.serverBack();
    expect((engine.cycles, engine.forgotten), (2, 2));
    engine.cycle = Future.value(const SyncReport(SyncOutcome.synced));
    await schedule.serverBack();
    expect((engine.cycles, engine.forgotten), (2, 2));
    schedule.dispose();
  });

  test('a cycle the server broke off goes on once if it answers', () async {
    for (final (answers, cycles) in [(true, 2), (false, 1)]) {
      engine = _CountingEngine(store)..outcome = SyncOutcome.unreachable;
      final schedule = SyncScheduler(
        engine: engine,
        clock: () => now,
        serverAnswers: () async => answers,
      )..start();
      await pumpEventQueue();
      expect(engine.cycles, cycles, reason: 'answers: $answers');
      schedule.dispose();
    }
  });

  test('the app tells the scheduler: server back, chapter closed', () {
    fakeAsync((async) {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          syncEngineProvider.overrideWithValue(engine),
          serverTransfersProvider.overrideWith((ref) => _NoTransfers()),
          serverMirrorProvider.overrideWith((ref) => _NoMirror()),
        ],
      );
      container.read(syncSchedulerProvider);
      container.read(serverReturnsProvider.notifier).mark();
      async.flushMicrotasks();
      expect(engine.cycles, 1);
      final mode = container.read(serverModeProvider.notifier);
      final close = mode.readerOpened();
      async.elapse(const Duration(minutes: 1));
      expect(engine.cycles, 1);
      close();
      async.elapse(const Duration(seconds: 11));
      expect(engine.cycles, 2);
      // An imported file has nothing for the server.
      mode.readerOpened(syncs: false)();
      async.elapse(const Duration(minutes: 1));
      expect(engine.cycles, 2);
      container.dispose();
    });
  });

  test('background refresh follows whether sync is on', () async {
    final schedule = scheduler()..start();
    await pumpEventQueue();
    expect(background, [true]);
    await store.forgetServer();
    schedule.notifyChapterRead();
    schedule.appShown();
    await schedule.syncSettingsChanged();
    expect(background, [true, false]);
    expect(engine.cycles, 1, reason: 'nothing runs with sync off');
    schedule.dispose();
  });

  test('what the first cycle tells is known to a page opened later', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SyncStateStore(prefs).setMethod(SyncMethod.suwayomi);
    final container = ProviderContainer.test(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        syncSchedulerProvider.overrideWith(
          (ref) => SyncScheduler(engine: ref.watch(syncEngineProvider)),
        ),
      ],
    )..listen(syncServiceProvider, (_, _) {});
    await pumpEventQueue();
    container.read(syncEngineProvider).onStatus!(const SyncWaitingForServer());
    // The Library, say, whose icon said "Synced".
    expect(
      container.read(syncControllerProvider).status,
      isA<SyncWaitingForServer>(),
    );
  });
}
