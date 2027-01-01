import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:kuchie/src/utils/motion/pop_on_change.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final felt = <Object?>[];

  setUp(() {
    felt.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
          return null;
        });
  });

  Widget heart(Object? value, {MotionTier tier = MotionTier.full}) =>
      MaterialApp(
        home: MotionTierScope(
          tier: tier,
          child: PopOnChange(value: value, child: const Icon(Icons.favorite)),
        ),
      );

  double scale(WidgetTester tester) => tester
      .widget<ScaleTransition>(
        find.descendant(
          of: find.byType(PopOnChange),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  testWidgets('rests at first, springs past its size on a change', (
    tester,
  ) async {
    await tester.pumpWidget(heart(false));
    expect(scale(tester), 1);
    await tester.pumpWidget(heart(true));
    expect(scale(tester), closeTo(.6, .001));
    var largest = 0.0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (scale(tester) > largest) largest = scale(tester);
    }
    expect(largest, greaterThan(1.02));
    expect(scale(tester), 1);
    // Changed from elsewhere: seen, not felt.
    expect(felt, isEmpty);
  });

  testWidgets('a change the reader asked for is felt once', (tester) async {
    await tester.pumpWidget(heart(false));
    await tester.pumpWidget(heart(null));
    expect(scale(tester), 1);
    await tester.pumpWidget(heart(true));
    expect(scale(tester), lessThan(1));
    await tester.pumpAndSettle();
    expect(felt, ['HapticFeedbackType.lightImpact']);
  });

  testWidgets('asked for and then left as it was: nothing', (tester) async {
    await tester.pumpWidget(heart(true));
    await tester.pumpWidget(heart(null));
    await tester.pumpWidget(heart(true));
    expect(scale(tester), 1);
    expect(felt, isEmpty);
  });

  testWidgets('without animations it only changes', (tester) async {
    await tester.pumpWidget(heart(false, tier: MotionTier.off));
    await tester.pumpWidget(heart(true, tier: MotionTier.off));
    expect(scale(tester), 1);
  });
}
