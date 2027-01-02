// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/kuchie_app.dart' show AppScrollBehavior;
import 'package:kuchie/src/utils/platform/quick_scroll_start.dart';
import 'package:material_ui/material_ui.dart';

const _slider = Key('slider');
const _list = Key('list');

class _Binding extends AutomatedTestWidgetsFlutterBinding with QuickDrags {}

void main() {
  _Binding();
  final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  late ScrollController list;
  late List<double> slid;
  late int taps;
  late int scales;

  Future<void> pump(WidgetTester tester, {double? zoomSlop}) async {
    list = ScrollController(initialScrollOffset: 300);
    addTearDown(list.dispose);
    slid = [];
    taps = 0;
    scales = 0;
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Material(
          child: RawGestureDetector(
            gestures: {
              if (zoomSlop != null)
                ScaleGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      ScaleGestureRecognizer
                    >(
                      ScaleGestureRecognizer.new,
                      (it) => it
                        ..onStart = ((_) => scales++)
                        ..gestureSettings = DeviceGestureSettings(
                          touchSlop: zoomSlop,
                        ),
                    ),
            },
            child: ListView(
              key: _list,
              controller: list,
              children: [
                const SizedBox(height: 400),
                StatefulBuilder(
                  builder: (context, setState) => Slider(
                    key: _slider,
                    value: slid.lastOrNull ?? .5,
                    onChanged: (value) => setState(() => slid.add(value)),
                  ),
                ),
                for (var i = 0; i < 40; i++)
                  ListTile(title: Text('Row $i'), onTap: () => taps++),
              ],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a list follows the finger from 10 on, without a second wait', (
    tester,
  ) async {
    await pump(tester);
    final finger = await tester.startGesture(const Offset(300, 400));
    await finger.moveBy(const Offset(0, -9));
    await finger.moveBy(const Offset(0, -2));
    expect(list.offset, 300);
    // 2 is under the 3.5 Flutter would still hold back here.
    await finger.moveBy(
      const Offset(0, -2),
      timeStamp: const Duration(milliseconds: 16),
    );
    expect(list.offset, 302);
    await finger.up();
  }, variant: iOS);

  testWidgets('Android keeps its own distance', (tester) async {
    await pump(tester);
    final finger = await tester.startGesture(const Offset(300, 400));
    await finger.moveBy(const Offset(0, -15));
    await finger.moveBy(const Offset(0, -2));
    await finger.moveBy(const Offset(0, -0.5));
    expect(list.offset, 300);
    await finger.up();
  }, variant: android);

  testWidgets('a tap that drifts sideways still counts', (tester) async {
    await pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Row 2')),
    );
    await finger.moveBy(const Offset(15, 0));
    await finger.up();
    expect(taps, 1);
  }, variant: iOS);

  testWidgets('a slider in a list wins over the list as before', (
    tester,
  ) async {
    await pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_slider)),
    );
    // Across more than down; the list passes 10 first, the slider 18.
    await finger.moveBy(const Offset(14, 11));
    await finger.moveBy(const Offset(6, 1));
    await finger.moveBy(const Offset(40, 0));
    await finger.up();
    expect(slid, isNotEmpty);
    expect(list.offset, 300);
  }, variant: iOS);

  testWidgets('a pinch wins over the list as before', (tester) async {
    await pump(tester, zoomSlop: 18);
    final one = await tester.startGesture(const Offset(300, 300));
    final two = await tester.startGesture(const Offset(300, 400));
    // Uneven by 14: past 10, not past 18. Apart by 56: a pinch.
    for (var i = 0; i < 2; i++) {
      await one.moveBy(const Offset(0, -14));
      await two.moveBy(const Offset(0, 14));
    }
    expect(scales, 1);
    expect(list.offset, 300);
    await one.up();
    await two.up();
  }, variant: iOS);

  testWidgets('a zoomed page is panned, its list stays', (tester) async {
    await pump(tester, zoomSlop: 4);
    final finger = await tester.startGesture(const Offset(300, 400));
    // Past both 8 (the page's) and 10 in one step, as in a quick swipe.
    await finger.moveBy(const Offset(0, -14));
    await finger.moveBy(const Offset(0, -14));
    await finger.up();
    expect(scales, 1);
    expect(list.offset, 300);
  }, variant: iOS);

  testWidgets('a cancelled touch leaves no finger behind', (tester) async {
    await pump(tester);
    final lost = await tester.startGesture(const Offset(300, 300));
    await lost.cancel();
    final finger = await tester.startGesture(const Offset(300, 400));
    await finger.moveBy(const Offset(0, -11));
    await finger.moveBy(const Offset(0, -5));
    expect(list.offset, 305);
    await finger.up();
  }, variant: iOS);

  for (final (:name, :inSheet) in [
    (name: 'a list', inSheet: false),
    (name: 'a panel', inSheet: true),
  ]) {
    testWidgets('a handle in $name moves its row, not the list', (
      tester,
    ) async {
      final rows = [for (var i = 0; i < 30; i++) i];
      final offsets = <double>{};
      final reorderable = NotificationListener<ScrollUpdateNotification>(
        onNotification: (moved) {
          offsets.add(moved.metrics.pixels);
          return false;
        },
        child: StatefulBuilder(
          builder: (context, setState) => ReorderableListView.builder(
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) =>
                setState(() => rows.insert(to, rows.removeAt(from))),
            itemCount: rows.length,
            itemBuilder: (context, index) => ListTile(
              key: ValueKey(rows[index]),
              title: Text('Row ${rows[index]}'),
              trailing: ReorderableDragStartListener(
                index: index,
                child: Icon(Icons.drag_handle, key: Key('${rows[index]}')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Scaffold(
            body: inSheet
                ? Builder(
                    builder: (context) => TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        builder: (_) => reorderable,
                      ),
                      child: const Text('Open'),
                    ),
                  )
                : reorderable,
          ),
        ),
      );
      if (inSheet) {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }
      // Down, towards closing the panel, and up.
      for (final (row, step, order) in [
        (1, 4.0, [0, 2, 3, 1]),
        (3, -4.0, [3, 0, 2, 1]),
      ]) {
        final finger = await tester.startGesture(
          tester.getCenter(find.byKey(Key('$row'))),
        );
        for (var moved = 0.0; moved < 125; moved += step.abs()) {
          await finger.moveBy(Offset(0, step));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await finger.up();
        await tester.pumpAndSettle();
        expect(rows.take(4), order);
      }
      expect(offsets, isEmpty);
    }, variant: TargetPlatformVariant.mobile());
  }
}
