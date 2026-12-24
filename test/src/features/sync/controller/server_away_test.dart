import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/offline/data/server_reachability.dart';
import 'package:kuchie/src/features/onboarding/data/onboarding_complete.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_reachability.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/domain/sync_method.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers each check with the next of [answers]; the last one repeats.
class _Server implements SuwayomiReachabilityProbe {
  List<bool> answers = [true];
  int asked = 0;

  @override
  Future<SuwayomiReachability> probe() async {
    asked++;
    final answered = answers.length > 1 ? answers.removeAt(0) : answers.single;
    return answered
        ? const SuwayomiReachable('http://server', 'id')
        : const SuwayomiUnreachable();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SyncStateStore(prefs);
    await store.setMethod(SyncMethod.suwayomi);
    await store.setServerUi(true);
    server = _Server();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        suwayomiReachabilityProvider.overrideWithValue(server),
      ],
    );
    container.read(onboardingCompleteProvider.notifier).update(true);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  tearDown(() => container.dispose());

  bool onServer() => container.read(serverModeProvider);
  ServerAwayWatcher watcher() => container.read(serverAwayWatcherProvider);

  test('one missed check after the phone wakes switches nothing', () {
    fakeAsync((async) {
      expect(onServer(), isTrue);
      final shown = <bool>[];
      container.listen(serverModeProvider, (_, next) => shown.add(next));
      server.answers = [false, true];
      unawaited(watcher().check());
      async.elapse(const Duration(seconds: 5));
      expect((server.asked, onServer()), (2, true));
      expect(shown, isEmpty);
    });
  });

  test('a silent server is away, and asked again soon until it answers', () {
    fakeAsync((async) {
      server.answers = [false];
      unawaited(watcher().check());
      async.elapse(const Duration(seconds: 3));
      expect(onServer(), isFalse);
      server.answers = [true];
      async.elapse(const Duration(seconds: 6));
      expect(onServer(), isTrue);
      // Reachable: nothing keeps asking.
      final asked = server.asked;
      async.elapse(const Duration(minutes: 5));
      expect(server.asked, asked);
    });
  });

  test('the answer after a silence is told once', () {
    fakeAsync((async) {
      var returns = 0;
      container.listen(serverReturnsProvider, (_, _) => returns++);
      bool? answers;
      void ask() =>
          unawaited(watcher().check().then((value) => answers = value));
      ask();
      async.elapse(const Duration(seconds: 1));
      expect((answers, returns), (true, 0), reason: 'it never was silent');
      server.answers = [false];
      ask();
      async.elapse(const Duration(seconds: 3));
      expect((answers, returns), (false, 0));
      server.answers = [true];
      async.elapse(const Duration(minutes: 3));
      expect(returns, 1);
    });
  });

  test('everyone who asks during a check gets its answer', () {
    fakeAsync((async) {
      final answers = <bool>[];
      for (var i = 0; i < 3; i++) {
        unawaited(watcher().check().then(answers.add));
      }
      async.elapse(const Duration(seconds: 1));
      expect(answers, [true, true, true]);
      expect(server.asked, 1);
    });
  });

  test('a server silent under an open chapter is told when it is back', () {
    fakeAsync((async) {
      var returns = 0;
      container.listen(serverReturnsProvider, (_, _) => returns++);
      final close = container.read(serverModeProvider.notifier).readerOpened();
      server.answers = [false];
      unawaited(watcher().check());
      async.elapse(const Duration(seconds: 3));
      server.answers = [true];
      async.elapse(const Duration(seconds: 6));
      expect((onServer(), returns), (true, 1));
      // It answers: closing the chapter switches nothing either.
      close();
      async.elapse(const Duration(seconds: 2));
      expect(onServer(), isTrue);
    });
  });

  group('a request that goes unanswered', () {
    bool unanswered() => container.read(serverUnreachableProvider);
    void fail() => container.read(serverUnreachableProvider.notifier).set(true);

    test('has a silent server away at once, and its return lets lists ask '
        'again', () {
      fakeAsync((async) {
        watcher().start();
        async.elapse(const Duration(seconds: 1));
        server.answers = [false];
        fail();
        async.elapse(const Duration(seconds: 3));
        expect((onServer(), unanswered()), (false, true));
        server.answers = [true];
        async.elapse(const Duration(seconds: 6));
        expect((onServer(), unanswered()), (true, false));
        container.dispose();
      });
    });

    test('is asked again if the server answers, but not over and over', () {
      fakeAsync((async) {
        watcher().start();
        async.elapse(const Duration(seconds: 1));
        fail();
        async.elapse(const Duration(seconds: 1));
        expect((onServer(), unanswered()), (true, false));
        fail();
        async.elapse(const Duration(seconds: 10));
        expect((onServer(), unanswered()), (true, true));
        // Later it may have been something else.
        async.elapse(const Duration(minutes: 1));
        container.read(serverUnreachableProvider.notifier).set(false);
        fail();
        async.elapse(const Duration(seconds: 1));
        expect(unanswered(), isFalse);
        container.dispose();
      });
    });
  });

  test('while it stays silent the checks slow down to one a minute', () {
    fakeAsync((async) {
      server.answers = [false];
      unawaited(watcher().check());
      async.elapse(const Duration(minutes: 2, seconds: 30));
      final asked = server.asked;
      expect(asked, lessThan(10));
      async.elapse(const Duration(minutes: 10));
      expect(server.asked - asked, 10);
      container.dispose();
    });
  });

  test('a check the phone slept through is asked again', () {
    fakeAsync((async) {
      watcher().start();
      async.elapse(const Duration(seconds: 1));
      final shown = <bool>[];
      container.listen(serverModeProvider, (_, next) => shown.add(next));
      server.answers = [false, false, true];
      unawaited(watcher().check());
      async.flushMicrotasks();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      async.elapse(const Duration(seconds: 10));
      expect(shown, isEmpty);
      expect(onServer(), isTrue);
      container.dispose();
    });
  });

  test('an open chapter keeps its screens until it closes', () {
    fakeAsync((async) {
      final mode = container.read(serverModeProvider.notifier);
      final close = mode.readerOpened();
      mode.setAway(true);
      expect(onServer(), isTrue);
      // The next chapter opens as this one closes.
      close();
      final closeNext = mode.readerOpened();
      async.elapse(const Duration(seconds: 2));
      expect(onServer(), isTrue);
      closeNext();
      async.elapse(const Duration(seconds: 2));
      expect(onServer(), isFalse);
    });
  });
}
