// Dragging the FastScroller of a list with 2,000 rows builds only what shows,
// and the rows are still in order, top and bottom included.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/fast_scroller.dart';
import 'package:kuchie/src/widgets/sliver_jump_list.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const groups = 40;
  const rows = 50;
  late int built;
  late ScrollController controller;

  /// 40 languages of 50 rows, some rows higher than the rest.
  Future<void> open(WidgetTester tester, {int count = rows}) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    built = 0;
    controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FastScroller(
            child: CustomScrollView(
              controller: controller,
              slivers: [
                for (var group = 0; group < groups; group++) ...[
                  SliverToBoxAdapter(
                    child: SizedBox(height: 56, child: Text('Group $group')),
                  ),
                  SliverJumpList.builder(
                    itemCount: count,
                    itemBuilder: (_, index) {
                      built++;
                      return SizedBox(
                        height: index % 17 == 5 ? 90 : 72,
                        child: Text('$group.$index'),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The rows on screen, top to bottom.
  List<int> shown(WidgetTester tester) => [
    for (final element in find.textContaining('.').evaluate())
      if (tester.getRect(find.byWidget(element.widget)) case final rect
          when rect.bottom > 0 && rect.top < 844)
        switch ((element.widget as Text).data!.split('.')) {
          [final group, final row] => int.parse(group) * 1000 + int.parse(row),
          _ => -1,
        },
  ];

  void expectInOrder(WidgetTester tester) {
    final now = shown(tester);
    expect(now, isNotEmpty);
    for (var i = 1; i < now.length; i++) {
      final (before, after) = (now[i - 1], now[i]);
      expect(
        after == before + 1 ||
            after % 1000 == 0 &&
                before % 1000 == rows - 1 &&
                after ~/ 1000 == before ~/ 1000 + 1,
        isTrue,
        reason: '$before then $after',
      );
    }
  }

  testWidgets('a far jump builds only the rows around it', (tester) async {
    await open(tester);
    for (final part in [.5, .97, .2, .75, .01]) {
      built = 0;
      controller.jumpTo(controller.position.maxScrollExtent * part);
      await tester.pump();
      expect(tester.takeException(), isNull);
      // A SliverList built hundreds to get there.
      expect(built, lessThan(150), reason: '$part');
      expectInOrder(tester);
    }
  });

  testWidgets('the handle reaches both ends', (tester) async {
    await open(tester);
    await tester.drag(find.text('Group 0'), const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 200));
    final thumb = find.byKey(FastScroller.thumbKey);
    final hold = await tester.startGesture(tester.getCenter(thumb));
    for (var i = 0; i < 20; i++) {
      await hold.moveBy(const Offset(0, 50));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
    }
    await tester.pump();
    expect(find.text('${groups - 1}.${rows - 1}').hitTestable(), findsOne);
    for (var i = 0; i < 20; i++) {
      await hold.moveBy(const Offset(0, -50));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    expect(controller.offset, 0);
    expect(tester.getTopLeft(find.text('Group 0')).dy, 0);
    expect(tester.getTopLeft(find.text('0.0')).dy, 56);
    await hold.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('scrolled on by hand from there, no row is left out', (
    tester,
  ) async {
    await open(tester);
    controller.jumpTo(controller.position.maxScrollExtent / 2);
    await tester.pump();
    final seen = <int>{...shown(tester)};
    final from = seen.first;
    while (seen.reduce((a, b) => a < b ? a : b) > from - 2000) {
      controller.jumpTo(controller.offset - 300);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expectInOrder(tester);
      seen.addAll(shown(tester));
    }
    final last = seen.reduce((a, b) => a > b ? a : b);
    final first = seen.reduce((a, b) => a < b ? a : b);
    for (var id = first; id <= last; id++) {
      if (id % 1000 < rows) expect(seen, contains(id));
    }
  });

  testWidgets('every place between the ends can be jumped to', (tester) async {
    await open(tester);
    // Just past a group's first rows, where its start is a guess.
    for (var offset = 0.0; offset < 30000; offset += 1237) {
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      controller.jumpTo(offset);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$offset');
      expectInOrder(tester);
    }
  });

  testWidgets('a list cut short while far down still shows its end', (
    tester,
  ) async {
    await open(tester);
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    await open(tester, count: 2);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('${groups - 1}.1').hitTestable(), findsOne);
  });

  testWidgets('a search replaces the rows, near the top and far down', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final all = [for (var i = 0; i < 2000; i++) 'row $i'];
    Future<void> show(List<String> names) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              SliverJumpList.builder(
                itemCount: names.length,
                itemBuilder: (_, index) => SizedBox(
                  // Keyed as the rows of Browse are: another row, another key.
                  key: ValueKey(names[index]),
                  height: 72,
                  child: Text(names[index]),
                ),
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    for (final offset in [0.0, 300.0, 72.0 * 1500]) {
      await show(all);
      controller.jumpTo(offset);
      await tester.pump();
      await show(all.reversed.toList());
      expect(find.textContaining('row'), findsWidgets);
      await show([
        for (final name in all)
          if (name.endsWith('7')) name,
      ]);
      expect(find.textContaining('row'), findsWidgets);
      await show(['row 12', 'row 1200']);
      expect(tester.getTopLeft(find.text('row 12')).dy, 0);
      expect(tester.getTopLeft(find.text('row 1200')).dy, 72);
      await show(all);
      expect(tester.getTopLeft(find.text('row 0')).dy, 0);
      expect(tester.getTopLeft(find.text('row 5')).dy, 360);
    }
  });
}
