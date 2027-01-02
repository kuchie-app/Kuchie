import 'package:flutter/rendering.dart';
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

  group('joining the library', () {
    Widget joining(
      bool inLibrary, {
      MotionTier tier = MotionTier.full,
      Duration after = Duration.zero,
    }) => MaterialApp(
      home: MotionTierScope(
        tier: tier,
        child: Center(
          child: PopOnChange(
            value: inLibrary,
            burst: inLibrary,
            burstAfter: after,
            child: const Icon(Icons.favorite, size: 20),
          ),
        ),
      ),
    );

    Finder burst() => find.descendant(
      of: find.byType(PopOnChange),
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null,
      ),
    );

    Future<double> widest(WidgetTester tester) async {
      var largest = 0.0;
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        if (scale(tester) > largest) largest = scale(tester);
      }
      return largest;
    }

    testWidgets('swells with a ring and small hearts, and takes no room', (
      tester,
    ) async {
      await tester.pumpWidget(joining(false));
      final size = tester.getSize(find.byType(PopOnChange));
      expect(burst(), findsNothing);
      await tester.pumpWidget(joining(true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        burst(),
        paints
          ..circle(style: PaintingStyle.stroke)
          ..path()
          ..path()
          ..path()
          ..path(),
      );
      expect(tester.getSize(find.byType(PopOnChange)), size);
      expect(await widest(tester), greaterThan(1.15));
      expect(scale(tester), 1);
      expect(burst(), isNot(paints..circle()));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('nothing flies over its name, beside it or under it', (
      tester,
    ) async {
      await tester.pumpWidget(joining(false));
      await tester.pumpWidget(joining(true));
      var seen = 0;
      for (var i = 0; i < 48; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        // Each small heart is moved into place and sized before it is drawn.
        var moved = Offset.zero;
        expect(
          burst(),
          paints..everything((method, arguments) {
            if (method == #translate) {
              moved = Offset(arguments[0] as double, arguments[1] as double);
            }
            final (at, reach) = switch (method) {
              #drawCircle
                  when (arguments[2] as Paint).style == PaintingStyle.fill =>
                (arguments[0] as Offset, arguments[1] as double),
              #scale => (moved, (arguments[0] as double) / 2),
              _ => (null, 0.0),
            };
            if (at == null) return true;
            seen++;
            // The icon is 20 wide, and a name starts 6 beside or under it.
            final beside = (at.dx - 10).abs() + reach > 16;
            return at.dy + reach < (beside ? 4 : 16);
          }),
        );
      }
      expect(seen, greaterThan(100));
      await tester.pumpAndSettle();
    });

    testWidgets('only the icon is drawn again, and nothing after it', (
      tester,
    ) async {
      Widget page(bool inLibrary) => RepaintBoundary(child: joining(inLibrary));
      await tester.pumpWidget(page(false));
      await tester.pumpWidget(page(true));
      await tester.pump(const Duration(milliseconds: 10));
      final around = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).first,
      )..debugResetMetrics();
      final own = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(
          of: find.byType(PopOnChange),
          matching: find.byType(RepaintBoundary),
        ),
      )..debugResetMetrics();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      int drawn(RenderRepaintBoundary part) =>
          part.debugSymmetricPaintCount + part.debugAsymmetricPaintCount;
      expect(drawn(own), greaterThan(10));
      expect(drawn(around), 0);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('waits, small, for what covers it', (tester) async {
      const after = Duration(milliseconds: 260);
      await tester.pumpWidget(joining(false));
      await tester.pumpWidget(joining(true, after: after));
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(scale(tester), .4);
        expect(burst(), isNot(paints..circle()));
      }
      expect(await widest(tester), greaterThan(1.15));
      await tester.pumpAndSettle();
      expect(scale(tester), 1);
    });

    testWidgets('leaving it only pops', (tester) async {
      await tester.pumpWidget(joining(true));
      await tester.pumpWidget(joining(false));
      expect(burst(), findsNothing);
      expect(await widest(tester), lessThan(1.15));
    });

    testWidgets('light animations: no burst, no overshoot', (tester) async {
      await tester.pumpWidget(joining(false, tier: MotionTier.light));
      await tester.pumpWidget(joining(true, tier: MotionTier.light));
      expect(burst(), findsNothing);
      expect(await widest(tester), 1);
    });

    testWidgets('animations off: it only fills', (tester) async {
      await tester.pumpWidget(joining(false, tier: MotionTier.off));
      await tester.pumpWidget(joining(true, tier: MotionTier.off));
      expect(burst(), findsNothing);
      expect(scale(tester), 1);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
