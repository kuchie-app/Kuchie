// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/touch_tab_pager.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late TabController controller;

  Future<void> openPages(WidgetTester tester) async {
    controller = TabController(length: 8, vsync: tester);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: TouchTabPager(
          controller: controller,
          children: [
            for (var page = 0; page < 8; page++)
              ListView.builder(
                itemExtent: 80,
                itemBuilder: (_, i) => Text('page $page row $i'),
              ),
          ],
        ),
      ),
    );
  }

  for (final target in [1, 6]) {
    testWidgets('a touch while page $target slides in does not undo it', (
      tester,
    ) async {
      await openPages(tester);
      controller.animateTo(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.flingFrom(
        const Offset(400, 500),
        const Offset(0, -300),
        2000,
      );
      await tester.pumpAndSettle();
      expect(controller.index, target);
      expect(find.textContaining('page $target row'), findsWidgets);
      expect(find.textContaining('page 0 row'), findsNothing);

      // The page takes touches again, up and down and to the side.
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('page $target row 0'), findsNothing);
      await tester.fling(find.byType(ListView), const Offset(-300, 0), 2000);
      await tester.pumpAndSettle();
      expect(controller.index, target + 1);
    });
  }

  testWidgets('a swipe to the next page still follows the finger', (
    tester,
  ) async {
    await openPages(tester);
    final touch = await tester.startGesture(const Offset(600, 300));
    await touch.moveBy(const Offset(-30, 0));
    await touch.moveBy(const Offset(-370, 0));
    await tester.pump();
    expect(find.text('page 0 row 0'), findsOneWidget);
    expect(find.text('page 1 row 0'), findsOneWidget);
    await touch.moveBy(const Offset(-200, 0));
    await touch.up();
    await tester.pumpAndSettle();
    expect(controller.index, 1);
  });
}
