import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/customize_tabs/customize_tabs_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Customize tabs opened from a page of a nested navigator goes back to it',
    (tester) async {
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      // Server mode: General is a page of the settings shell, which has its
      // own navigator inside the app's.
      final shell = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Navigator(
              key: shell,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => openCustomizeTabs(context),
                    child: const Text('General'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomizeTabsScreen), findsOneWidget);
      expect(
        shell.currentState!.canPop(),
        isFalse,
        reason: 'the page goes over the shell, not inside it',
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomizeTabsScreen), findsNothing);
      expect(find.text('General'), findsOneWidget);
    },
  );
}
