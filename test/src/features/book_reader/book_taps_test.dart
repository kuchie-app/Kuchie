// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/book_reader/presentation/widgets/book_web_view.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<Offset> taps;

  Future<void> show(WidgetTester tester) {
    taps = [];
    return tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 200,
          height: 400,
          child: BookTaps(
            onTap: (at, _) => taps.add(at),
            child: const ColoredBox(color: Color(0xFFFFFFFF)),
          ),
        ),
      ),
    );
  }

  Offset at(WidgetTester tester, double x, double y) =>
      tester.getTopLeft(find.byType(BookTaps)) + Offset(200 * x, 400 * y);

  testWidgets('every quick tap counts, as a part of the page', (tester) async {
    await show(tester);
    for (var i = 0; i < 5; i++) {
      await tester.tapAt(at(tester, .75, .5));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(taps, List.filled(5, const Offset(.75, .5)));
  });

  testWidgets('a drag, a long press or two fingers are no tap', (tester) async {
    await show(tester);
    await tester.dragFrom(at(tester, .5, .5), const Offset(0, -60));
    expect(taps, isEmpty);

    final long = await tester.startGesture(at(tester, .5, .5));
    await tester.pump(const Duration(milliseconds: 400));
    await long.up(timeStamp: const Duration(milliseconds: 400));
    expect(taps, isEmpty);

    final one = await tester.startGesture(at(tester, .4, .5), pointer: 11);
    final two = await tester.startGesture(at(tester, .6, .5), pointer: 12);
    await one.up();
    await two.up();
    expect(taps, isEmpty);

    // And the next one counts again.
    await tester.tapAt(at(tester, .5, .5));
    expect(taps, [const Offset(.5, .5)]);
  });
}
