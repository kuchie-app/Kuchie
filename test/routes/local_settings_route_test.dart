import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import 'package:kuchie/src/features/offline/data/offline_nav_status.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:kuchie/src/widgets/shell/detail_navigation_shell_screen.dart';
import 'package:kuchie/src/widgets/shell/top_tabs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('localCollectionRedirect', () {
    String? go(String location, {bool serverScreens = false}) =>
        localCollectionRedirect(
          location,
          onboardingComplete: true,
          serverScreens: serverScreens,
        );

    test('More\'s Appearance and Reader stay open in both modes', () {
      for (final serverScreens in [false, true]) {
        expect(go(localAppearanceLocation, serverScreens: serverScreens), null);
        expect(
          go(localReaderSettingsLocation, serverScreens: serverScreens),
          null,
        );
      }
    });

    test('a /local link opens the server Library while connected', () {
      expect(go(Routes.local), null);
      expect(go(Routes.local, serverScreens: true), '/library/0');
    });

    test('onboarding comes first, then leads to the Library', () {
      expect(
        localCollectionRedirect(
          localAppearanceLocation,
          onboardingComplete: false,
          serverScreens: true,
        ),
        '/onboarding',
      );
      expect(go('/onboarding'), '/library/0');
      expect(go('/onboarding', serverScreens: true), '/library/0');
    });
  });

  testWidgets('a Local mode settings page keeps the iPad shell', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(820, 1180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      initialLocation: localReaderSettingsLocation,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Home')),
        localSettingsRoute(
          localReaderSettingsLocation,
          const Scaffold(body: Text('Page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            downloadsPausedBadgeProvider.overrideWith((ref) => false),
            extensionUpdateBadgeCountProvider.overrideWith((ref) async => 0),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Page'), findsOneWidget);
      // The page's title and back button live in the top bar.
      expect(find.byType(DetailNavigationShellScreen), findsOneWidget);
      expect(find.byType(DesktopTopBar), findsOneWidget);
      expect(find.byType(WideTopTabs), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
