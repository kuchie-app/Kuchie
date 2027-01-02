import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/about/data/about_repository.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/offline/data/offline_nav_status.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/global_providers/package_info.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:kuchie/src/widgets/shell/navigation_shell_screen.dart';
import 'package:kuchie/src/widgets/shell/small_screen_navigation_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/legacy_account_access.dart';
import '../../helpers/native_toolbars.dart';

/// A tab's page; holding its row picks it.
class _TabPage extends StatefulWidget {
  const _TabPage(this.tab);

  final int tab;

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage> {
  bool picked = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SelectionBarHost(
      selecting: picked,
      onClear: () => setState(() => picked = false),
      bar: picked
          ? SelectionActionBar(
              count: 1,
              onClear: () => setState(() => picked = false),
              actions: const [],
            )
          : null,
      child: Center(
        child: GestureDetector(
          onLongPress: () => setState(() => picked = true),
          child: Text('Tab ${widget.tab}'),
        ),
      ),
    ),
  );
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required int tab,
  bool glass = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view
    ..physicalSize = const Size(402, 874)
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 62, bottom: 34)
    ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/$tab',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => NavigationShellScreen(child: shell),
        branches: [
          for (var tab = 0; tab < 6; tab++)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/$tab',
                  builder: (context, state) => _TabPage(tab),
                ),
              ],
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        packageInfoProvider.overrideWithValue(
          PackageInfo(
            appName: 'Kuchie',
            packageName: 'test',
            version: '1.0.0',
            buildNumber: '1',
          ),
        ),
        // Never answers: no question about an update over the page.
        startupWebRevisionProvider.overrideWith(
          (ref) => Completer<String?>().future,
        ),
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        localLibraryActiveProvider.overrideWithValue(true),
        downloadsPausedBadgeProvider.overrideWith((ref) => false),
        extensionUpdateBadgeCountProvider.overrideWith((ref) async => 0),
      ],
      child: MaterialApp.router(
        builder: (_, child) => AppleGlassScope(available: glass, child: child!),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Back ends a selection first, then goes to Library', (
    tester,
  ) async {
    await _pumpShell(tester, tab: 2);
    await tester.longPress(find.text('Tab 2'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsNothing);
    expect(find.text('Tab 2'), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Tab 2'), findsNothing);
    expect(find.text('Tab 0'), findsOneWidget);
  });

  testWidgets('in Library, Back ends the selection and stays in the app', (
    tester,
  ) async {
    await _pumpShell(tester, tab: 0);
    await tester.longPress(find.text('Tab 0'));
    await tester.pumpAndSettle();
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsNothing);
    expect(find.text('Tab 0'), findsOneWidget);
    // With nothing left to close, the phone may leave the app.
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('the glass tab bar is only out of sight while picking', (
    tester,
  ) async {
    NativeToolbars(tester);
    await _pumpShell(tester, tab: 0, glass: true);
    final bar = find.byType(SmallScreenNavigationBar, skipOffstage: false);
    final state = tester.element(bar);
    final row = tester.getCenter(find.text('Tab 0'));
    final place = tester.getRect(bar);
    expect(find.byType(SmallScreenNavigationBar).hitTestable(), findsOneWidget);

    await tester.longPress(find.text('Tab 0'));
    await tester.pumpAndSettle();
    expect(tester.element(bar), same(state), reason: 'not made again');
    expect(tester.getRect(bar), place);
    expect(tester.getCenter(find.text('Tab 0')), row);
    expect(find.byType(SmallScreenNavigationBar).hitTestable(), findsNothing);
    expect(
      tester
          .widget<Visibility>(
            find.ancestor(of: bar, matching: find.byType(Visibility)).first,
          )
          .visible,
      isFalse,
    );

    selectionBarsShown.value = 0;
    await tester.pumpAndSettle();
    expect(tester.element(bar), same(state));
    expect(find.byType(SmallScreenNavigationBar).hitTestable(), findsOneWidget);
    selectionBarsShown.value = 1;
    await tester.pumpWidget(const SizedBox());
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
