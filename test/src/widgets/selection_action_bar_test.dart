import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<double> roomBelow(WidgetTester tester, {required bool onTab}) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1
      ..viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    const bar = Align(
      alignment: Alignment.bottomCenter,
      child: SelectionActionBar(actions: [SizedBox.square(dimension: 48)]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AppleGlassScope(
          available: true,
          child: Scaffold(
            body: onTab
                ? const AppleGlassDockScope(height: 80, child: bar)
                : bar,
          ),
        ),
      ),
    );
    return 874 - tester.getRect(find.byType(Row).last).bottom;
  }

  testWidgets('stays above the floating tab bar', (tester) async {
    expect(await roomBelow(tester, onTab: true), greaterThan(80));
  });

  testWidgets('clears the home indicator on a page without tabs', (
    tester,
  ) async {
    final room = await roomBelow(tester, onTab: false);
    expect(room, greaterThan(34));
    expect(room, lessThan(80));
  });

  testWidgets('the tab bar hides while a selection bar shows, and returns', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (_, on, _) => on
                ? const SelectionActionBar(
                    actions: [SizedBox.square(dimension: 48)],
                  )
                : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(selectionBarsShown.value, 1);
    shown.value = false;
    await tester.pump();
    await tester.pump();
    expect(selectionBarsShown.value, 0);
  });

  testWidgets('a long name of the main action fits a small phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Material(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SelectionActionBar(
              count: 128,
              onClear: () {},
              onSelectAll: () {},
              actions: const [SizedBox.square(dimension: 48)],
              primary: SelectionPrimaryAction(
                label: 'Zur Bibliothek hinzufügen und behalten',
                icon: Icons.favorite_border,
                onPressed: () => pressed++,
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(FilledButton));
    expect(pressed, 1);
    expect(tester.getRect(find.byType(FilledButton)).right, lessThan(320));
  });
}
