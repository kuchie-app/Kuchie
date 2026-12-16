import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/fast_scroller.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<ScrollController> pumpList(WidgetTester tester, int count) async {
    // A phone: the desktop shell keeps its own scrollbar instead.
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FastScroller(
            child: ListView.builder(
              controller: controller,
              itemCount: count,
              itemExtent: 100,
              itemBuilder: (_, index) => Text('Item $index'),
            ),
          ),
        ),
      ),
    );
    return controller;
  }

  // The nearest fade is the handle's own; the route has more above it.
  double thumbOpacity(WidgetTester tester) => tester
      .widgetList<FadeTransition>(
        find.ancestor(
          of: find.byKey(FastScroller.thumbKey),
          matching: find.byType(FadeTransition),
        ),
      )
      .first
      .opacity
      .value;

  testWidgets('hidden handle lets taps reach the list', (tester) async {
    await pumpList(tester, 200);
    expect(thumbOpacity(tester), 0);
    expect(find.byKey(FastScroller.thumbKey).hitTestable(), findsNothing);
  });

  testWidgets('shows while scrolling and hides afterwards', (tester) async {
    await pumpList(tester, 200);
    await tester.drag(find.text('Item 2'), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(thumbOpacity(tester), 1);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(thumbOpacity(tester), 0);
  });

  testWidgets('dragging the handle jumps through the list', (tester) async {
    final controller = await pumpList(tester, 200);
    await tester.drag(find.text('Item 2'), const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 200));
    final thumb = find.byKey(FastScroller.thumbKey);
    await tester.drag(thumb, const Offset(0, 2000));
    await tester.pump();
    expect(controller.offset, controller.position.maxScrollExtent);
    await tester.drag(thumb, const Offset(0, -4000));
    await tester.pump();
    expect(controller.offset, 0);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('short lists get no handle', (tester) async {
    await pumpList(tester, 12);
    await tester.drag(find.text('Item 2'), const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 200));
    expect(thumbOpacity(tester), 0);
    await tester.pumpAndSettle();
  });
}
