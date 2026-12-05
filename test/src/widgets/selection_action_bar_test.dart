import 'package:flutter_test/flutter_test.dart';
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
}
