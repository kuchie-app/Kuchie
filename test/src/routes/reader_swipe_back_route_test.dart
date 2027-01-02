import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/routes/reader_swipe_back_route.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late ReaderSwipeBackRoute<void> route;

  Future<void> openReader(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
    Size size = const Size(400, 800),
    double camera = 0,
    Widget? bar,
  }) async {
    tester.view.physicalSize = size;
    tester.view.padding = FakeViewPadding(left: camera, right: camera);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  route = ReaderSwipeBackRoute(
                    builder: (_) => ColoredBox(
                      color: Colors.black,
                      child: Stack(
                        children: [
                          const Center(child: Text('Reader')),
                          if (bar != null)
                            Positioned(left: 10, bottom: 29, child: bar),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text('Series page'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Series page'));
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsOneWidget);
  }

  testWidgets('dragging from the left edge past halfway closes the reader', (
    tester,
  ) async {
    await openReader(tester);
    final gesture = await tester.startGesture(const Offset(5, 400));
    for (var i = 0; i < 25; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Mid-swipe the series page shows behind the reader.
    expect(find.text('Series page'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Reader')).dx, greaterThan(200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsNothing);
  });

  testWidgets('a language read from the right swipes from the right', (
    tester,
  ) async {
    await openReader(tester, direction: TextDirection.rtl);
    final gesture = await tester.startGesture(const Offset(395, 400));
    for (var i = 0; i < 25; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getTopRight(find.text('Reader')).dx, lessThan(200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsNothing);
  });

  testWidgets('a short edge drag springs back', (tester) async {
    await openReader(tester);
    final gesture = await tester.startGesture(const Offset(5, 400));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsOneWidget);
    expect(tester.getCenter(find.text('Reader')).dx, closeTo(200, 1));
  });

  testWidgets('a drag in the middle of the page does not close it', (
    tester,
  ) async {
    await openReader(tester);
    await tester.dragFrom(const Offset(200, 400), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsOneWidget);
  });

  testWidgets('the edge does nothing once the reader turns it off', (
    tester,
  ) async {
    await openReader(tester);
    route.swipeEnabled.value = false;
    await tester.pump();
    await tester.dragFrom(const Offset(5, 400), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Reader'), findsOneWidget);
  });

  group('a phone on its side, where the edge is as wide as the camera', () {
    // The reader's corner button: 44 wide, inside an edge of 82.
    Future<int Function()> open(
      WidgetTester tester, {
      required bool ofTheBars,
    }) async {
      var taps = 0;
      final button = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => taps++,
        child: const SizedBox.square(dimension: 44),
      );
      await openReader(
        tester,
        size: const Size(874, 402),
        camera: 62,
        bar: ofTheBars ? ReaderEdgeControls(child: button) : button,
      );
      await tester.tapAt(const Offset(32, 351));
      await tester.pumpAndSettle();
      return () => taps;
    }

    testWidgets('the button in the corner takes its taps', (tester) async {
      final taps = await open(tester, ofTheBars: true);
      expect(taps(), 1);
      expect(find.text('Reader'), findsOneWidget);
    });

    testWidgets('the page under the edge still gets none', (tester) async {
      final taps = await open(tester, ofTheBars: false);
      expect(taps(), 0);
    });

    testWidgets('a swipe beside the button closes the reader', (tester) async {
      await open(tester, ofTheBars: true);
      await tester.timedDragFrom(
        const Offset(32, 280),
        const Offset(600, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reader'), findsNothing);
    });
  });
}
