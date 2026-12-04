import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/app_theme_selector/app_theme_selector.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, ThemeSelector selector) async {
  tester.view.physicalSize = const Size(375, 667);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(const {});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: selector,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a bleeding row scrolls to the screen edges', (tester) async {
    await _pump(tester, const ThemeSelector(bleed: 24));
    final row = tester.getRect(find.byType(ListView));
    expect(row.left, 0);
    expect(row.right, 375);
    // The first card still lines up with the padded column.
    expect(
      tester.widget<ListView>(find.byType(ListView)).padding,
      const EdgeInsets.symmetric(horizontal: 24),
    );
  });

  testWidgets('without bleed the row keeps to its column', (tester) async {
    await _pump(tester, const ThemeSelector());
    final row = tester.getRect(find.byType(ListView));
    expect(row.left, 24);
    expect(row.right, 351);
  });
}
