import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/shell/tab_bar_shrink.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late ValueNotifier<bool> small;
  late ScrollController controller;

  Future<void> pump(
    WidgetTester tester, {
    int rows = 60,
    bool enabled = true,
    Object page = '/library',
    Axis axis = Axis.vertical,
  }) => tester.pumpWidget(
    MaterialApp(
      home: TabBarShrink(
        small: small,
        enabled: enabled,
        page: page,
        child: ListView.builder(
          controller: controller,
          scrollDirection: axis,
          physics: const BouncingScrollPhysics(),
          itemCount: rows,
          itemExtent: 50,
          itemBuilder: (context, index) => Text('$index'),
        ),
      ),
    ),
  );

  setUp(() {
    small = ValueNotifier(false);
    controller = ScrollController();
  });

  /// Moves the finger by [dy] in small steps, as a hand does.
  Future<void> drag(WidgetTester tester, double dy, {double dx = 0}) async {
    final finger = await tester.startGesture(const Offset(400, 300));
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(Offset(dx / 20, dy / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up();
    await tester.pumpAndSettle();
  }

  testWidgets('small while going on, large as soon as one turns back', (
    tester,
  ) async {
    await pump(tester);
    await drag(tester, -400);
    expect(small.value, isTrue);
    final at = controller.offset;
    await drag(tester, 80);
    expect(small.value, isFalse);
    expect(controller.offset, greaterThan(at - 100), reason: 'long before top');
  });

  testWidgets('a trembling finger changes nothing', (tester) async {
    await pump(tester);
    controller.jumpTo(600);
    await tester.pump();
    final finger = await tester.startGesture(const Offset(400, 300));
    await finger.moveBy(const Offset(0, -20));
    final changes = <bool>[];
    small.addListener(() => changes.add(small.value));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset(0, i.isEven ? 6 : -6));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
  });

  testWidgets('large at the top, however it got there', (tester) async {
    await pump(tester);
    await drag(tester, -400);
    expect(small.value, isTrue);
    controller.jumpTo(0);
    await tester.pump();
    expect(small.value, isFalse);
  });

  testWidgets('a list that moves by itself does not count', (tester) async {
    await pump(tester);
    controller.jumpTo(900);
    await tester.pump();
    expect(small.value, isFalse);
  });

  testWidgets('springing back from the end keeps it small', (tester) async {
    await pump(tester);
    controller.jumpTo(controller.position.maxScrollExtent - 100);
    await tester.pump();
    await drag(tester, -400);
    expect(controller.offset, controller.position.maxScrollExtent);
    expect(small.value, isTrue);
  });

  testWidgets('a short list leaves it alone', (tester) async {
    await pump(tester, rows: 14);
    await drag(tester, -300);
    expect(controller.offset, greaterThan(0));
    expect(small.value, isFalse);
  });

  testWidgets('a row swiped sideways leaves it alone', (tester) async {
    await pump(tester, axis: Axis.horizontal);
    await drag(tester, 0, dx: -400);
    expect(controller.offset, greaterThan(0));
    expect(small.value, isFalse);
  });

  testWidgets('another page starts with a large bar', (tester) async {
    await pump(tester);
    await drag(tester, -400);
    await pump(tester, page: '/browse');
    await tester.pump();
    expect(small.value, isFalse);
  });

  testWidgets('a list loaded again starts with a large bar', (tester) async {
    Widget list(Key key) => MaterialApp(
      home: TabBarShrink(
        small: small,
        enabled: true,
        page: '/browse',
        child: ListView.builder(
          key: key,
          itemExtent: 50,
          itemCount: 60,
          itemBuilder: (context, index) => Text('$index'),
        ),
      ),
    );
    await tester.pumpWidget(list(const ValueKey(1)));
    await drag(tester, -400);
    expect(small.value, isTrue);
    await tester.pumpWidget(list(const ValueKey(2)));
    await tester.pumpAndSettle();
    expect(small.value, isFalse);
  });

  testWidgets('swiping to the tab beside makes it large', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TabBarShrink(
          small: small,
          enabled: true,
          page: '/browse',
          child: PageView(
            children: [
              for (final tab in ['a', 'b'])
                ListView.builder(
                  itemExtent: 50,
                  itemCount: 60,
                  itemBuilder: (context, index) => Text('$tab$index'),
                ),
            ],
          ),
        ),
      ),
    );
    await drag(tester, -400);
    expect(small.value, isTrue);
    await drag(tester, 0, dx: -500);
    expect(find.text('b0'), findsOneWidget);
    expect(small.value, isFalse);
  });

  testWidgets('turned off, as with Reduce Motion, it stays large', (
    tester,
  ) async {
    await pump(tester, enabled: false);
    await drag(tester, -400);
    expect(small.value, isFalse);
    await pump(tester);
    await drag(tester, -400);
    expect(small.value, isTrue);
    await pump(tester, enabled: false);
    await tester.pump();
    expect(small.value, isFalse);
  });
}
