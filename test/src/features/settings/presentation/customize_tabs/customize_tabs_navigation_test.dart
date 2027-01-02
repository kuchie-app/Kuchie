import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/customize_tabs/customize_tabs_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/shell/nav_tabs_preference.dart';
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

  testWidgets('the page stays in place when Labels is switched', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomizeTabsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The preview of the bar holds the page's first row.
    final bar = find
        .ancestor(
          of: find.text('Library').first,
          matching: find.byType(Container),
        )
        .first;
    List<Rect> places() => [
      tester.getRect(bar),
      for (final found in [find.byType(Switch), find.byType(ListTile)])
        for (var i = 0; i < found.evaluate().length; i++)
          tester.getRect(found.at(i)),
    ];
    final before = places();
    expect(before.length, greaterThan(7));
    final icons = find.descendant(
      of: bar,
      matching: find.byIcon(AppTab.library.data.icon),
    );
    expect(tester.getCenter(icons).dy, lessThan(before.first.center.dy));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(places(), before);
    // Without its label the icon is in the middle, as in the bar itself.
    expect(tester.getCenter(icons.last).dy, before.first.center.dy);
  }, variant: TargetPlatformVariant.mobile());
}
