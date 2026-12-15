import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/sync/presentation/connect_stage.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
