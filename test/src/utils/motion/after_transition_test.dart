// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/utils/motion/after_transition.dart';
import 'package:material_ui/material_ui.dart';

/// Refetches waited for the page animation so their rebuild never lands
/// mid-transition, which stuttered opening a series and swiping back.
void main() {
  testWidgets('runAfterAnimations runs on the next frame when idle', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    var ran = 0;
    runAfterAnimations(() => ran++);
    expect(ran, 0);
    await tester.pump();
    expect(ran, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(ran, 1, reason: 'the fallback must not run it twice');
  });

  testWidgets('runAfterAnimations waits for a running animation', (
    tester,
  ) async {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 400),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(const SizedBox());
    unawaitedForward(controller);
    var ran = 0;
    runAfterAnimations(() => ran++);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(ran, 0);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 16));
    expect(ran, 1);
  });

  testWidgets('runAfterAnimations gives up waiting on an endless animation', (
    tester,
  ) async {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 300),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(const SizedBox());
    controller.repeat();
    var ran = 0;
    runAfterAnimations(() => ran++);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ran, 0);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ran, 1);
    controller.stop();
  });

  testWidgets('a page waits for its own push before refetching', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    var ran = 0;
    unawaitedPush(
      navigator,
      MaterialPageRoute<void>(builder: (context) => _OnMount(() => ran++)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(ran, 0);
    await tester.pumpAndSettle();
    expect(ran, 1);
  });

  testWidgets('a nested navigator\'s page waits for its shell to slide in', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    var ran = 0;
    // A shell slides in with its own navigator; the inner first page has no
    // animation of its own.
    unawaitedPush(
      navigator,
      MaterialPageRoute<void>(
        builder: (context) => Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => _OnMount(() => ran++),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(ran, 0);
    await tester.pumpAndSettle();
    expect(ran, 1);
  });

  testWidgets('a settled page runs at once', (tester) async {
    var ran = 0;
    await tester.pumpWidget(MaterialApp(home: _OnMount(() => ran++)));
    await tester.pump();
    expect(ran, 1);
  });
}

void unawaitedForward(AnimationController controller) => controller.forward();

void unawaitedPush(GlobalKey<NavigatorState> navigator, Route<void> route) =>
    navigator.currentState!.push(route);

class _OnMount extends StatefulWidget {
  const _OnMount(this.onSettled);

  final VoidCallback onSettled;

  @override
  State<_OnMount> createState() => _OnMountState();
}

class _OnMountState extends State<_OnMount> {
  var _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    runAfterAnimations(widget.onSettled);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
