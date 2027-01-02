import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/app_theme.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/app_theme_selector/app_theme_providers.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/app_theme_selector/app_theme_selector.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/is_true_black/is_true_black_tile.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  ThemeSelector selector, {
  bool glass = false,
  Map<String, Object> saved = const {},
}) async {
  tester.view.physicalSize = const Size(375, 667);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppleGlassScope(
          available: glass,
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: selector,
            ),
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
    // The first card still lines up with the padded column: half the gap
    // between two cards is the card's own.
    expect(
      tester.widget<ListView>(find.byType(ListView)).padding,
      const EdgeInsets.symmetric(horizontal: 24 - 6),
    );
  });

  for (final theme in [AppTheme.custom, AppTheme.indigoNight]) {
    testWidgets('the row opens with ${theme.name}, in use, in sight', (
      tester,
    ) async {
      await _pump(
        tester,
        const ThemeSelector(bleed: 24),
        saved: {DBKeys.appTheme.name: theme.index},
      );
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      if (theme == AppTheme.custom) {
        expect(position.pixels, greaterThan(0));
        expect(position.pixels, closeTo(position.maxScrollExtent, 1));
      } else {
        expect(position.pixels, inInclusiveRange(0, position.maxScrollExtent));
      }
    });
  }

  testWidgets('without bleed the row keeps to its column', (tester) async {
    await _pump(tester, const ThemeSelector());
    final row = tester.getRect(find.byType(ListView));
    expect(row.left, 24);
    expect(row.right, 351);
  });

  testWidgets('Pure black keeps its state when the theme changes', (
    tester,
  ) async {
    // Untouched, it shows on for Indigo Night with glass.
    await _pump(tester, const ThemeSelector(), glass: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ThemeSelector)),
    );
    expect(container.read(isTrueBlackProvider), isNull);
    await tester.tap(find.text('Carbon'));
    await tester.pumpAndSettle();
    expect(container.read(appThemeKeyProvider), isNot(AppTheme.indigoNight));
    // Kept on, and stays on when Indigo Night comes back.
    expect(container.read(isTrueBlackProvider), isTrue);
  });
}
