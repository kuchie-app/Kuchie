// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // On an iPad, setup screens such as Google Cloud are pushed with
  // Navigator.push onto the shell's Navigator. GoRouterState.of never
  // returned there and froze the app.
  testWidgets('a screen pushed onto a shell Navigator publishes its top bar', (
    tester,
  ) async {
    final shellKey = GlobalKey<NavigatorState>();
    final router = GoRouter(
      initialLocation: '/page',
      routes: [
        ShellRoute(
          navigatorKey: shellKey,
          builder: (_, _, child) => child,
          routes: [
            GoRoute(
              path: '/page',
              builder: (_, _) => const Scaffold(body: Text('Page')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    const content = Text('Pushed title');
    unawaited(
      shellKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const TopBarSlot(
            content: content,
            minWidth: 100,
            child: Scaffold(body: Text('Pushed')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pushed'), findsOneWidget);
    final entries = container.read(topBarSlotRegistryProvider)['/page'];
    expect(entries?.last.content, same(content));
  });

  testWidgets('on an iPad only a router page uses the merged top bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(820, 1180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shellKey = GlobalKey<NavigatorState>();
    bool? routerPage;
    bool? pushed;
    final router = GoRouter(
      initialLocation: '/page',
      routes: [
        ShellRoute(
          navigatorKey: shellKey,
          builder: (_, _, child) => child,
          routes: [
            GoRoute(
              path: '/page',
              builder: (_, _) => Builder(
                builder: (context) {
                  routerPage = pageShowsMergedTopBar(context);
                  return const SizedBox();
                },
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();
    unawaited(
      shellKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) {
            pushed = pageShowsMergedTopBar(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(routerPage, isTrue);
    // Pushed over the shell, the screen brings its own back button.
    expect(pushed, isFalse);
  });
}
