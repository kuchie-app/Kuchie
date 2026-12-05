import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_hold_gesture_detector.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int holds;
  late int taps;

  Future<void> pumpStrip(
    WidgetTester tester, {
    bool scrollsByItself = false,
    ScrollController? controller,
  }) async {
    holds = 0;
    taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderHoldGestureDetector(
          onTap: () => taps++,
          onLongPressStart: (_) => holds++,
          scrollsByItself: scrollsByItself,
          child: ListView.builder(
            controller: controller,
            itemCount: 200,
            itemBuilder: (_, i) => SizedBox(height: 120, child: Text('$i')),
          ),
        ),
      ),
    );
  }

  Future<void> hold(WidgetTester tester, Duration length) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    await tester.pump(length);
    await gesture.up();
    await tester.pump();
  }

  testWidgets('a still hold opens only after the reader delay', (tester) async {
    await pumpStrip(tester);

    await hold(tester, const Duration(milliseconds: 550));
    expect(holds, 0);

    await hold(
      tester,
      kReaderLongPressDelay + const Duration(milliseconds: 50),
    );
    expect(holds, 1);
  });

  testWidgets('a tap still taps', (tester) async {
    await pumpStrip(tester);
    await tester.tap(find.byType(ListView));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 1);
    expect(holds, 0);
  });

  testWidgets('touching to stop a fling and resting there opens nothing', (
    tester,
  ) async {
    await pumpStrip(tester);

    await tester.fling(find.byType(ListView), const Offset(0, -600), 3000);
    await tester.pump(const Duration(milliseconds: 50));
    await hold(
      tester,
      kReaderLongPressDelay + const Duration(milliseconds: 200),
    );
    expect(holds, 0);

    // Once the page is still, a hold works again.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await hold(
      tester,
      kReaderLongPressDelay + const Duration(milliseconds: 50),
    );
    expect(holds, 1);
  });

  testWidgets('a touch that stops a fling does not tap', (tester) async {
    await pumpStrip(tester);

    await tester.fling(find.byType(ListView), const Offset(0, -600), 3000);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(ListView));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 0, reason: 'stopping the scroll is not opening the controls');

    // Once the page is still, a tap works again.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(ListView));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 1);
  });

  testWidgets('a tap just after scrolling stopped does not tap', (
    tester,
  ) async {
    await pumpStrip(tester);

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListView));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 0);
  });

  // Auto scroll never stands still, so a tap could not open the controls.
  for (final byItself in [true, false]) {
    testWidgets('a tap on a page that moves, by itself: $byItself', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpStrip(
        tester,
        scrollsByItself: byItself,
        controller: controller,
      );
      controller.jumpTo(20);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      controller.jumpTo(40);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, byItself ? 1 : 0);
    });
  }
}
