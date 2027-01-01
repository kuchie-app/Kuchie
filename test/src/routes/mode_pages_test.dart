import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/auth/presentation/sign_in_again.dart';
import 'package:kuchie/src/features/sync/controller/series_sides.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/features/sync/controller/sync_scheduler.dart';
import 'package:kuchie/src/routes/mode_pages.dart';
import 'package:kuchie/src/routes/navigation.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';

class _Mode extends ServerMode {
  bool answered = true;

  @override
  bool build() => true;

  @override
  bool get byAnswer => answered;

  void show({required bool server}) => state = server;
}

/// The server's series 7 is 7000000000000 on this iPhone.
class _Sides extends Fake implements SeriesSides {
  static const here = 7000000000000;

  /// One only the server reads.
  static const waiting = 8000000000000;

  Completer<void>? slow;

  @override
  bool needsServer(int mangaId) => mangaId == waiting;

  @override
  Future<int?> find(int mangaId, {required bool onServer}) async {
    await slow?.future;
    return switch (mangaId) {
      7 || here => onServer ? 7 : here,
      8 || waiting => onServer ? 8 : waiting,
      _ => null,
    };
  }
}

class _Scheduler extends Fake implements SyncScheduler {
  @override
  bool readGoesOut = false;
}

/// Says where it is, and how many times it was tapped.
class _Page extends StatefulWidget {
  const _Page(this.location, {super.key});

  final String location;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => setState(() => taps++),
        child: Text('${widget.location} $taps'),
      ),
    ),
  );
}

void main() {
  late _Mode mode;
  late _Sides sides;
  late _Scheduler scheduler;
  late GoRouter router;
  late ProviderContainer container;
  late GlobalKey<NavigatorState> root;
  late GlobalKey<NavigatorState> overTabs;

  // The shells and paths of the app, with pages that need nothing.
  GoRouter routes() {
    GoRoute page(
      String path, {
      List<GoRoute> routes = const [],
      GlobalKey<NavigatorState>? parent,
    }) => GoRoute(
      path: path,
      parentNavigatorKey: parent,
      builder: (_, state) => _Page(
        state.matchedLocation,
        key: ValueKey(state.pathParameters['mangaId']),
      ),
      routes: routes,
    );
    return GoRouter(
      navigatorKey: root,
      initialLocation: '/library/0',
      routes: [
        GoRoute(
          path: '/local',
          redirect: (_, state) =>
              serverCollectionLocation(state.uri.queryParameters['section']),
        ),
        ShellRoute(
          navigatorKey: overTabs,
          builder: (_, _, child) => child,
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) => Consumer(
                builder: (_, ref, _) {
                  ref.read(navigationShellStateProvider).shell = shell;
                  return shell;
                },
              ),
              branches: [
                for (final tab in [
                  '/library/0',
                  '/updates',
                  '/history',
                  '/source',
                  '/downloads',
                  '/more',
                ])
                  StatefulShellBranch(
                    routes: [
                      page(
                        tab,
                        routes: [
                          if (tab == '/more')
                            for (final path in [
                              'downloads',
                              'settings/general',
                              'settings/server',
                            ])
                              page(path, parent: overTabs),
                        ],
                      ),
                      if (tab == '/source')
                        for (final path in ['/extension', '/migrate'])
                          page(path),
                    ],
                  ),
              ],
            ),
            ShellRoute(
              builder: (_, _, child) => child,
              routes: [page('/manga/:mangaId'), page('/global-search')],
            ),
          ],
        ),
      ],
    );
  }

  Future<void> pumpApp(WidgetTester tester) async {
    root = GlobalKey();
    overTabs = GlobalKey();
    mode = _Mode();
    sides = _Sides();
    scheduler = _Scheduler();
    router = routes();
    addTearDown(router.dispose);
    container = ProviderContainer(
      overrides: [
        serverModeProvider.overrideWith(() => mode),
        seriesSidesProvider.overrideWithValue(sides),
        syncSchedulerProvider.overrideWithValue(scheduler),
        routerConfigProvider.overrideWithValue(router),
      ],
    );
    addTearDown(container.dispose);
    container
      ..read(syncSchedulerProvider)
      ..listen(
        serverModeProvider,
        (_, next) => unawaited(
          container.read(modePagesProvider).switched(toServer: next),
        ),
      );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String location) async {
    unawaited(router.push<void>(location));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String location) async {
    router.go(location);
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, {required bool server}) async {
    mode.show(server: server);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    router.pop();
    await tester.pumpAndSettle();
  }

  void dialog(GlobalKey<NavigatorState> navigator) => unawaited(
    showDialog<void>(
      context: navigator.currentContext!,
      builder: (_) => const AlertDialog(title: Text('Dialog')),
    ),
  );

  void byHand(NavigatorState navigator, {bool typing = false}) => unawaited(
    navigator.push<void>(
      typing
          ? TypingPageRoute(builder: (_) => const _Page('typing'))
          : MaterialPageRoute(builder: (_) => const _Page('by hand')),
    ),
  );

  /// The navigator of the page that is open.
  NavigatorState own(WidgetTester tester, String page) =>
      Navigator.of(tester.element(find.text(page)));

  group('the server falls silent', () {
    testWidgets('a tab stays, without what lay over it', (tester) async {
      await pumpApp(tester);
      await tab(tester, '/history');
      await tester.tap(find.text('/history 0'));
      await tester.pumpAndSettle();
      byHand(own(tester, '/history 1'));
      await tester.pumpAndSettle();
      dialog(root);
      await tester.pumpAndSettle();

      await show(tester, server: false);
      expect(find.text('/history 1'), findsOneWidget);
      expect(find.text('Dialog'), findsNothing);
    });

    testWidgets('the sheet to sign in again stays over every page', (
      tester,
    ) async {
      for (final location in ['/history', '/manga/7', '/global-search']) {
        await pumpApp(tester);
        await open(tester, location);
        unawaited(
          showModalBottomSheet<void>(
            context: root.currentContext!,
            routeSettings: signInAgainRoute,
            builder: (_) => const Column(
              children: [Text('Sign in again'), TextField(autofocus: true)],
            ),
          ),
        );
        await tester.pumpAndSettle();
        bool typing() => tester
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode
            .hasPrimaryFocus;
        expect(typing(), isTrue);
        await show(tester, server: false);
        expect(find.text('Sign in again'), findsOneWidget, reason: location);
        expect(typing(), isTrue, reason: 'the keyboard stays, $location');
      }
    });

    testWidgets("Browse stays on the tab of its own that is open", (
      tester,
    ) async {
      await pumpApp(tester);
      for (final own in ['/extension', '/migrate']) {
        await tab(tester, own);
        await show(tester, server: false);
        expect(find.text('$own 0'), findsOneWidget);
        await show(tester, server: true);
        expect(find.text('$own 0'), findsOneWidget);
        // Also under a list of the side left behind.
        await open(tester, '/global-search');
        await show(tester, server: false);
        expect(find.text('$own 0'), findsOneWidget);
        await show(tester, server: true);
      }
    });

    testWidgets('a series opened from a tab stays, from this iPhone', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.text('/library/0 0'));
      await open(tester, '/manga/7');
      mode.show(server: false);
      await tester.pump();
      await tester.pump();
      // In place: no page slides in.
      expect(find.text('/manga/${_Sides.here} 0'), findsOneWidget);
      expect(find.text('/manga/7 0'), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);

      await back(tester);
      expect(find.text('/library/0 1'), findsOneWidget);
    });

    testWidgets('one opened from a search goes back to the tab', (
      tester,
    ) async {
      await pumpApp(tester);
      await tab(tester, '/source');
      await open(tester, '/global-search');
      await open(tester, '/manga/7');
      await show(tester, server: false);
      expect(find.text('/manga/${_Sides.here} 0'), findsOneWidget);
      await back(tester);
      expect(find.text('/source 0'), findsOneWidget);
    });

    testWidgets('one this iPhone doesn\'t have closes', (tester) async {
      await pumpApp(tester);
      await open(tester, '/manga/9');
      await show(tester, server: false);
      expect(find.text('/library/0 0'), findsOneWidget);
    });

    testWidgets('what is typed over a series stays', (tester) async {
      await pumpApp(tester);
      await open(tester, '/manga/7');
      byHand(own(tester, '/manga/7 0'), typing: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('typing 0'));
      await tester.pumpAndSettle();
      dialog(root);
      await tester.pumpAndSettle();

      await show(tester, server: false);
      expect(find.text('Dialog'), findsNothing);
      expect(find.text('typing 1'), findsOneWidget);
      own(tester, 'typing 1').pop();
      await tester.pumpAndSettle();
      expect(find.text('/manga/${_Sides.here} 0'), findsOneWidget);
    });

    testWidgets('settings stay, the question over them closes', (tester) async {
      await pumpApp(tester);
      await tab(tester, '/more');
      await open(tester, '/more/settings/general');
      await tester.tap(find.text('/more/settings/general 0'));
      byHand(own(tester, '/more/settings/general 0'));
      await tester.pumpAndSettle();
      dialog(root);
      await tester.pumpAndSettle();
      await show(tester, server: false);
      expect(find.text('by hand 0'), findsOneWidget);
      expect(find.text('Dialog'), findsNothing);
      own(tester, 'by hand 0').pop();
      await tester.pumpAndSettle();
      expect(find.text('/more/settings/general 1'), findsOneWidget);
    });

    testWidgets('a settings page over the tabs stays', (tester) async {
      await pumpApp(tester);
      await tab(tester, '/more');
      byHand(overTabs.currentState!);
      await tester.pumpAndSettle();
      await show(tester, server: false);
      expect(find.text('by hand 0'), findsOneWidget);
    });

    testWidgets('Downloads from More stays, without the page over it', (
      tester,
    ) async {
      await pumpApp(tester);
      await tab(tester, '/more');
      await open(tester, '/more/downloads');
      await tester.tap(find.text('/more/downloads 0'));
      byHand(own(tester, '/more/downloads 0'));
      await tester.pumpAndSettle();
      await show(tester, server: false);
      expect(find.text('/more/downloads 1'), findsOneWidget);
    });

    testWidgets('its own settings and searches close', (tester) async {
      await pumpApp(tester);
      await tab(tester, '/more');
      await open(tester, '/more/settings/server');
      await show(tester, server: false);
      expect(find.text('/more 0'), findsOneWidget);

      await show(tester, server: true);
      await tab(tester, '/source');
      await open(tester, '/global-search');
      await show(tester, server: false);
      expect(find.text('/source 0'), findsOneWidget);
    });

    testWidgets('and answers before the series is found', (tester) async {
      await pumpApp(tester);
      await open(tester, '/manga/7');
      await tester.tap(find.text('/manga/7 0'));
      sides.slow = Completer();
      await show(tester, server: false);
      await show(tester, server: true);
      sides.slow!.complete();
      await tester.pumpAndSettle();
      expect(find.text('/manga/7 1'), findsOneWidget);
    });

    testWidgets('and the series closes before it is found', (tester) async {
      await pumpApp(tester);
      await open(tester, '/manga/7');
      sides.slow = Completer();
      await show(tester, server: false);
      await back(tester);
      sides.slow!.complete();
      await tester.pumpAndSettle();
      expect(find.text('/library/0 0'), findsOneWidget);
      expect(router.canPop(), isFalse);
    });
  });

  group('the server answers again', () {
    bool waits() => container.read(modePagesProvider).holdsReturn;

    testWidgets('and waits for a series, a search and what lies over a tab', (
      tester,
    ) async {
      await pumpApp(tester);
      await show(tester, server: false);
      expect(waits(), isFalse);

      dialog(root);
      await tester.pumpAndSettle();
      expect(waits(), isTrue);
      root.currentState!.pop();
      await tester.pumpAndSettle();
      expect(waits(), isFalse);

      byHand(own(tester, '/library/0 0'));
      await tester.pumpAndSettle();
      expect(waits(), isTrue);
      own(tester, 'by hand 0').pop();
      await tester.pumpAndSettle();

      selectionBarsShown.value = 1;
      expect(waits(), isTrue);
      selectionBarsShown.value = 0;

      await open(tester, '/manga/${_Sides.here}');
      expect(waits(), isTrue);
      await back(tester);
      expect(waits(), isFalse);

      await open(tester, '/global-search');
      expect(waits(), isTrue);
    });

    testWidgets('and doesn\'t wait for settings', (tester) async {
      await pumpApp(tester);
      await show(tester, server: false);
      await tab(tester, '/more');
      byHand(overTabs.currentState!);
      await tester.pumpAndSettle();
      expect(waits(), isFalse);
      // A question on it does count.
      dialog(overTabs);
      await tester.pumpAndSettle();
      expect(waits(), isTrue);
      root.currentState!.pop();
      overTabs.currentState!.pop();
      await tester.pumpAndSettle();

      await open(tester, '/more/settings/general');
      expect(waits(), isFalse);
      await show(tester, server: true);
      expect(find.text('/more/settings/general 0'), findsOneWidget);
    });

    testWidgets('and waits until what was read has reached it', (tester) async {
      await pumpApp(tester);
      await show(tester, server: false);
      scheduler.readGoesOut = true;
      expect(waits(), isTrue);
      scheduler.readGoesOut = false;
      expect(waits(), isFalse);
    });

    testWidgets('a series only it reads comes alive at once', (tester) async {
      await pumpApp(tester);
      await show(tester, server: false);
      await open(tester, '/manga/${_Sides.waiting}');
      expect(waits(), isFalse);
      // Unless a sheet or the notes are open over it.
      byHand(own(tester, '/manga/${_Sides.waiting} 0'), typing: true);
      await tester.pumpAndSettle();
      expect(waits(), isTrue);
      own(tester, 'typing 0').pop();
      await tester.pumpAndSettle();

      await show(tester, server: true);
      expect(find.text('/manga/8 0'), findsOneWidget);
      await back(tester);
      expect(find.text('/library/0 0'), findsOneWidget);
    });
  });

  testWidgets('connecting or turning sync off opens the tab afresh', (
    tester,
  ) async {
    await pumpApp(tester);
    mode.answered = false;
    for (final server in [false, true]) {
      for (final location in ['/manga/7', '/manga/${_Sides.here}']) {
        await show(tester, server: !server);
        await open(tester, location);
        await show(tester, server: server);
        expect(find.text('/library/0 0'), findsOneWidget, reason: location);
        expect(router.canPop(), isFalse);
      }
    }
  });

  test('every page of the app is of a known kind', () {
    final kinds = <ModePage, List<String>>{};
    void walk(List<RouteBase> routes, String parent) {
      for (final route in routes) {
        var path = parent;
        if (route case GoRoute(path: final own)) {
          path = own.startsWith('/') ? own : '$parent/$own';
          final location = path.replaceAll(RegExp(':[A-Za-z]+'), '1');
          (kinds[ModePage.of(location)] ??= []).add(path);
        }
        walk(route.routes, path);
      }
    }

    walk($appRoutes, '');
    for (final paths in kinds.values) {
      paths.sort();
    }
    expect(kinds[ModePage.tab], [
      '/downloads',
      '/extension',
      '/history',
      '/library/:categoryId',
      '/migrate',
      '/more',
      '/source',
      '/updates',
    ]);
    expect(kinds[ModePage.both], [
      '/library-duplicates',
      '/library-update-errors',
      '/more/downloads',
      '/more/history',
      '/more/settings/library/duplicates',
      '/upcoming',
    ]);
    expect(kinds[ModePage.series], ['/manga/:mangaId']);
    expect(kinds[ModePage.server], [
      '/more/account',
      '/more/account/users',
      '/more/account/users/codes',
      '/more/settings/backup',
      '/more/settings/downloads',
      '/more/settings/server',
      '/more/settings/server/database',
      '/more/settings/server/image-processing',
      '/more/settings/server/images',
      '/more/settings/server/logs',
      '/more/settings/server/network',
      '/more/settings/server/opds',
      '/more/settings/server/sign-in',
      '/more/settings/server/web-interface',
    ]);
    expect(kinds[ModePage.shared], everyElement(startsWith('/more/')));
    expect(kinds[ModePage.list], contains('/global-search'));
  });
}
