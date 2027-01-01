import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/app_theme_selector/app_theme_providers.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/app_theme_selector/app_theme_selector.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _code = find.byKey(const ValueKey('custom-color-code'));

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Size size = const Size(375, 667),
  double textScale = 1,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(const {});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: CustomColorTile()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byType(CustomColorTile));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a typed code is the colour that is saved', (tester) async {
    for (final (code, saved) in [
      ('ffff', 0xFFFFFFFF),
      ('#123456', 0xFF123456),
      ('f00', 0xFFFF0000),
    ]) {
      final container = await _open(tester);
      await tester.enterText(_code, code);
      await tester.pump();
      await _save(tester);
      expect(container.read(customThemeColorProvider), saved, reason: code);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a code left unfinished goes back to the last colour', (
    tester,
  ) async {
    final container = await _open(tester);
    await tester.showKeyboard(_code);
    await tester.enterText(_code, '12zz');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_code).controller!.text, '7C7BFF');
    await _save(tester);
    expect(container.read(customThemeColorProvider), 0xFF7C7BFF);
  });

  testWidgets('a ready colour and the shades work by touch', (tester) async {
    final container = await _open(tester);
    await tester.tap(find.bySemanticsLabel('#FFFFFF'));
    await tester.pump();
    expect(tester.widget<TextField>(_code).controller!.text, 'FFFFFF');
    await _save(tester);
    expect(container.read(customThemeColorProvider), 0xFFFFFFFF);

    await tester.tap(find.byType(CustomColorTile));
    await tester.pumpAndSettle();
    // From white, a hue has to show at once, and dragging keeps the sheet.
    final slider = find.bySemanticsLabel('Custom color').last;
    final box = tester.getRect(slider);
    await tester.dragFrom(box.centerLeft, Offset(box.width / 3, 120));
    await tester.pumpAndSettle();
    expect(_code, findsOneWidget);
    await _save(tester);
    final picked = Color(container.read(customThemeColorProvider)!);
    expect(picked.g, 1);
    expect(picked.b, 0);
  });

  testWidgets('closing keeps the colour as it was', (tester) async {
    final container = await _open(tester);
    await tester.enterText(_code, 'FF0000');
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(container.read(customThemeColorProvider), 0xFF7C7BFF);
  });

  testWidgets('fits a small phone, large text and a wide window', (
    tester,
  ) async {
    for (final (size, scale, locale) in [
      (const Size(320, 568), 1.0, const Locale('de')),
      (const Size(375, 667), 2.0, const Locale('id')),
      (const Size(667, 375), 1.0, const Locale('ar')),
      (const Size(1024, 1366), 1.0, const Locale('en')),
    ]) {
      await _open(tester, size: size, textScale: scale, locale: locale);
      expect(tester.takeException(), isNull, reason: '$size $scale $locale');
      // Save never scrolls out of reach.
      final save = tester.getRect(find.byType(FilledButton));
      expect(save.bottom, lessThanOrEqualTo(size.height));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
