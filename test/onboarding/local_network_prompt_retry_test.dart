import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/onboarding/data/server_discovery.dart';

void main() {
  late DateTime clock;
  late List<Duration> waits;

  setUp(() {
    clock = DateTime(2026, 12, 2);
    waits = [];
  });

  Future<void> wait(Duration d) async {
    waits.add(d);
    clock = clock.add(d);
  }

  test('connects once Local Network access is allowed', () async {
    var calls = 0;
    // Fails twice while the prompt is up, then the server answers.
    final result = await retryWhileLocalNetworkPrompt<bool>(
      () async => ++calls >= 3,
      succeeded: (ok) => ok,
      wait: wait,
      now: () => clock,
    );

    expect(result, isTrue);
    expect(calls, 3);
    expect(waits, hasLength(2));
  });

  test('gives up when the patience runs out', () async {
    var calls = 0;
    final result = await retryWhileLocalNetworkPrompt<bool>(
      () async {
        calls++;
        return false;
      },
      succeeded: (ok) => ok,
      patience: const Duration(seconds: 10),
      interval: const Duration(seconds: 2),
      wait: wait,
      now: () => clock,
    );

    expect(result, isFalse);
    expect(calls, 5);
    expect(
      clock.difference(DateTime(2026, 12, 2)),
      lessThan(const Duration(seconds: 10)),
    );
  });

  test('stops when the screen no longer waits', () async {
    var calls = 0;
    await retryWhileLocalNetworkPrompt<bool>(
      () async {
        calls++;
        return false;
      },
      succeeded: (ok) => ok,
      keepWaiting: () => calls < 2,
      wait: wait,
      now: () => clock,
    );

    expect(calls, 2);
  });

  test('a first success does not wait at all', () async {
    await retryWhileLocalNetworkPrompt<bool>(
      () async => true,
      succeeded: (ok) => ok,
      wait: wait,
      now: () => clock,
    );

    expect(waits, isEmpty);
  });

  test('a search that ran while the prompt was up starts again', () async {
    var calls = 0;
    final result = await retryWhileLocalNetworkPrompt<bool>(
      () async {
        // Each search outlasts the patience; only the one after the answer
        // can find the server.
        clock = clock.add(const Duration(seconds: 25));
        return ++calls == 2;
      },
      succeeded: (ok) => ok,
      promptAnswered: () async => calls == 1,
      wait: wait,
      now: () => clock,
    );

    expect(result, isTrue);
    expect(calls, 2);
    expect(waits, isEmpty);
  });

  testWidgets('the prompt is noticed until it is answered', (tester) async {
    void to(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    to(AppLifecycleState.resumed);
    final prompt = SystemPromptWatch();
    addTearDown(prompt.dispose);

    expect(await prompt.answered(), isFalse);

    to(AppLifecycleState.inactive);
    bool? answered;
    unawaited(prompt.answered().then((value) => answered = value));
    await tester.pump(const Duration(seconds: 30));
    expect(answered, isNull, reason: 'the prompt is still up');

    to(AppLifecycleState.resumed);
    await tester.pump();
    expect(answered, isTrue);
    expect(await prompt.answered(), isFalse, reason: 'told once');
  });

  testWidgets('leaving the page ends the wait for an answer', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final prompt = SystemPromptWatch();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final answer = prompt.answered();
    prompt.dispose();
    expect(await answer, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
