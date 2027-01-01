import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/auth/data/auth_recovery_target.dart';
import 'package:kuchie/src/features/auth/data/auth_state.dart';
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
  Completer<void>? slow;

  /// It answers, but no longer takes the saved login.
  bool refuses = false;

  @override
  Future<SuwayomiReachability> probe() async {
    asked++;
    final refused = refuses;
    await slow?.future;
    if (refused) return const SuwayomiAuthFailed('http://server');
    final answered = answers.length > 1 ? answers.removeAt(0) : answers.single;
    return answered
        ? const SuwayomiReachable('http://server', 'id')
        : const SuwayomiUnreachable();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Counts how often Kuchie looked up how to sign in again.
class _Reconciler extends Fake implements AuthModeReconciler {
  int asked = 0;
  int answers = 0;

  @override
  Future<void> reconcile({bool authFailure = false}) async {
    if (authFailure) asked++;
  }

  @override
  Future<void> answered() async => answers++;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  late _Reconciler signIn;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SyncStateStore(prefs);
    await store.setMethod(SyncMethod.suwayomi);
    await store.setServerUi(true);
    server = _Server();
    signIn = _Reconciler();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        suwayomiReachabilityProvider.overrideWithValue(server),
        authModeReconcilerProvider.overrideWithValue(signIn),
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

  group('a login the server no longer takes', () {
    test('has this iPhone\'s copy shown at once, and asks to sign in', () {
      fakeAsync((async) {
        server.refuses = true;
        unawaited(watcher().check());
        async.flushMicrotasks();
        expect((onServer(), signIn.asked), (false, 1));
        expect(signIn.answers, 0);
        expect(container.read(serverModeProvider.notifier).byAnswer, isTrue);
        container.dispose();
      });
    });

    test('refused once only switches nothing', () {
      fakeAsync((async) {
        final shown = <bool>[];
        container.listen(serverModeProvider, (_, next) => shown.add(next));
        server.refuses = true;
        unawaited(watcher().check());
        // The token was just being renewed.
        server.refuses = false;
        async.elapse(const Duration(seconds: 5));
        expect(shown, isEmpty);
        expect(signIn.asked, 0);
      });
    });

    test('is found by the request it fails', () {
      fakeAsync((async) {
        watcher().start();
        async.elapse(const Duration(seconds: 1));
        expect(onServer(), isTrue);
        server.refuses = true;
        container.read(needsReauthProvider.notifier).set(true);
        async.elapse(const Duration(seconds: 1));
        expect(onServer(), isFalse);
        container.dispose();
      });
    });

    test('brings the server back at once after signing in, also when a check '
        'with the old login was under way', () {
      fakeAsync((async) {
        var returns = 0;
        container.listen(serverReturnsProvider, (_, _) => returns++);
        server.refuses = true;
        unawaited(watcher().check());
        // Long signed out: asked once a minute by now.
        async.elapse(const Duration(minutes: 10));
        expect(onServer(), isFalse);
        final old = server.slow = Completer();
        unawaited(watcher().check());
        async.flushMicrotasks();
        server
          ..slow = null
          ..refuses = false;
        unawaited(watcher().signedIn());
        old.complete();
        async.elapse(const Duration(seconds: 2));
        expect((onServer(), returns), (true, 1));
        container.dispose();
      });
    });

    test('leaves an open chapter alone until it closes', () {
      fakeAsync((async) {
        final close = container
            .read(serverModeProvider.notifier)
            .readerOpened();
        server.refuses = true;
        unawaited(watcher().check());
        async.elapse(const Duration(seconds: 1));
        expect(onServer(), isTrue);
        close();
        async.elapse(const Duration(seconds: 1));
        expect(onServer(), isFalse);
        container.dispose();
      });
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

  test('any request without an answer has the server asked', () {
    fakeAsync((async) {
      void unanswered() =>
          container.read(unansweredRequestsProvider.notifier).mark();
      watcher().start();
      async.elapse(const Duration(seconds: 1));
      // Slow only: nothing changes.
      unanswered();
      async.elapse(const Duration(seconds: 5));
      expect((server.asked, onServer()), (2, true));
      server.answers = [false];
      for (var i = 0; i < 20; i++) {
        unanswered();
      }
      async.elapse(const Duration(seconds: 3));
      expect((server.asked, onServer()), (4, false));
      // Known to be silent: only the retries ask.
      unanswered();
      async.elapse(const Duration(seconds: 1));
      expect(server.asked, 4);
      container.dispose();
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

  group('with a page open on this iPhone\'s copy', () {
    late bool open;
    late List<bool> shown;
    late ServerMode mode;

    setUp(() {
      open = true;
      shown = [];
      mode = container.read(serverModeProvider.notifier)
        ..holdsReturn = () => open;
      container.listen(serverModeProvider, (_, next) => shown.add(next));
    });

    void falls(FakeAsync async, {required List<bool> then}) {
      server.answers = [false];
      unawaited(watcher().check());
      async.elapse(const Duration(seconds: 3));
      server.answers = then;
    }

    test('the server\'s return waits until it closes', () {
      fakeAsync((async) {
        var returns = 0;
        container.listen(serverReturnsProvider, (_, _) => returns++);
        falls(async, then: [true]);
        expect(shown, [false], reason: 'a silent server never waits');
        async.elapse(const Duration(minutes: 3));
        // Sync goes on meanwhile.
        expect(shown, [false]);
        expect(returns, 1);
        final asked = server.asked;
        open = false;
        async.elapse(const Duration(seconds: 1));
        expect(shown, [false], reason: 'the page is still sliding away');
        async.elapse(const Duration(seconds: 1));
        expect(shown, [false, true]);
        expect(mode.byAnswer, isTrue);
        expect(server.asked, asked + 1, reason: 'asked once more, no polling');
        async.elapse(const Duration(minutes: 3));
        expect((server.asked, returns), (asked + 1, 1));
      });
    });

    test('it is known to answer meanwhile', () {
      fakeAsync((async) {
        falls(async, then: [true]);
        expect(mode.away, isTrue);
        async.elapse(const Duration(seconds: 10));
        expect((onServer(), mode.away), (false, false));
      });
    });

    test('a chapter opened from it keeps its screens', () {
      fakeAsync((async) {
        falls(async, then: [true]);
        async.elapse(const Duration(seconds: 10));
        final close = mode.readerOpened();
        open = false;
        // A check while reading, and none.
        unawaited(watcher().check());
        async.elapse(const Duration(seconds: 30));
        expect(shown, [false]);
        close();
        async.elapse(const Duration(seconds: 4));
        expect(shown, [false, true]);
      });
    });

    test('one opened while the server is asked again does as well', () {
      fakeAsync((async) {
        falls(async, then: [true]);
        async.elapse(const Duration(seconds: 10));
        server.slow = Completer();
        open = false;
        async.elapse(const Duration(seconds: 3));
        final close = mode.readerOpened();
        server.slow!.complete();
        async.elapse(const Duration(seconds: 10));
        expect(shown, [false]);
        close();
        async.elapse(const Duration(seconds: 4));
        expect(shown, [false, true]);
      });
    });

    test('connecting or resuming sync does not wait', () {
      fakeAsync((async) {
        falls(async, then: [true]);
        async.elapse(const Duration(seconds: 10));
        mode.refresh();
        expect(shown, [false, true]);
        expect(mode.byAnswer, isFalse);
        final asked = server.asked;
        async.elapse(const Duration(minutes: 1));
        expect(server.asked, asked);
      });
    });

    test('it stays here if the server fell silent again meanwhile', () {
      fakeAsync((async) {
        falls(async, then: [true, false, false, true]);
        async.elapse(const Duration(seconds: 30));
        open = false;
        async.elapse(const Duration(seconds: 2));
        expect(shown, [false]);
        // And goes on asking.
        async.elapse(const Duration(minutes: 2));
        expect(shown, [false, true]);
      });
    });

    test('silence found while the return waits ends the wait', () {
      fakeAsync((async) {
        falls(async, then: [true]);
        async.elapse(const Duration(seconds: 10));
        mode.setAway(true);
        final asked = server.asked;
        open = false;
        async.elapse(const Duration(seconds: 30));
        expect(shown, [false]);
        expect(server.asked, asked);
      });
    });

    test('turning sync off meanwhile leaves nothing to come back to', () {
      fakeAsync((async) {
        falls(async, then: [true]);
        async.elapse(const Duration(seconds: 10));
        unawaited(container.read(syncStateStoreProvider).setPaused(true));
        async.flushMicrotasks();
        mode.refresh();
        open = false;
        async.elapse(const Duration(seconds: 30));
        expect(shown, [false]);
        container.dispose();
      });
    });
  });

  test('an answer newer than the one kept while reading counts', () {
    fakeAsync((async) {
      final mode = container.read(serverModeProvider.notifier);
      final close = mode.readerOpened();
      mode.setAway(true);
      close();
      mode.setAway(false);
      async.elapse(const Duration(seconds: 1));
      expect(onServer(), isTrue);
    });
  });

  test('tells a server\'s answer from the reader\'s own choice', () async {
    final mode = container.read(serverModeProvider.notifier);
    final store = container.read(syncStateStoreProvider);
    mode.setAway(true);
    expect((onServer(), mode.byAnswer), (false, true));
    mode.setAway(false);
    expect((onServer(), mode.byAnswer), (true, true));
    await store.setPaused(true);
    mode.refresh();
    expect((onServer(), mode.byAnswer), (false, false));
    await store.setPaused(false);
    mode.refresh();
    expect((onServer(), mode.byAnswer), (true, false));
    mode
      ..setAway(true)
      ..refresh();
    expect((onServer(), mode.byAnswer), (false, true), reason: 'no change');
  });
}
