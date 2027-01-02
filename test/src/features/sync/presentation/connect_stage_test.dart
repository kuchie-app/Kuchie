import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/sync/presentation/connect_stage.dart';
import 'package:kuchie/src/features/sync/presentation/diagram/fitted_label.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('a count on a small screen', () {
    const style = TextStyle(fontSize: 10, fontWeight: FontWeight.w700);
    TextPainter label(String text, {double scale = 1}) => fittedLabel(
      text,
      style: style,
      width: 30,
      textScaler: TextScaler.linear(scale),
    );

    test('stays on one line inside it, however long', () {
      for (final text in ['9', '86', '937/937', '12345/67890', '1234567890']) {
        for (final scale in [1.0, 1.2]) {
          final painter = label(text, scale: scale);
          expect(painter.width, lessThanOrEqualTo(30.5), reason: text);
          expect(painter.computeLineMetrics(), hasLength(1), reason: text);
        }
      }
    });

    test('leaves out the total rather than get too small to read', () {
      String shown(String text) => label(text).text!.toPlainText();
      expect(shown('1/2'), '1/2');
      expect(shown('123/67890'), '123');
      expect(shown('12345/67890'), '12K');
      expect(shown('1234567/9999999'), '1M');
    });
  });

  test('a short count is never more than the count', () {
    expect(
      {
        for (final text in [
          '9999',
          '12345',
          '999999',
          '1999999',
          '+12345678',
          '9999999999',
          '123456789012345678',
          '82%',
          '...',
          '',
        ])
          text: shortCount(text),
      },
      {
        '9999': '9999',
        '12345': '12K',
        '999999': '999K',
        '1999999': '1M',
        '+12345678': '+12M',
        '9999999999': '9B',
        '123456789012345678': '123456T',
        '82%': '82%',
        '...': '...',
        '': '',
      },
    );
  });

  for (final tier in [MotionTier.full, MotionTier.off]) {
    testWidgets('every stage draws at ${tier.name} motion', (tester) async {
      for (final kind in ConnectStageKind.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: MotionTierScope(
              tier: tier,
              child: Scaffold(body: ConnectStage(kind: kind)),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 900));
        expect(tester.takeException(), isNull);
        expect(find.byType(ConnectStage), findsOneWidget);
        // Off holds it still: nothing left to draw.
        if (tier == MotionTier.off) {
          expect(tester.binding.hasScheduledFrame, isFalse);
        }
      }
    });
  }
}
