// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/shell/update_progress_banner.dart';
import 'package:material_ui/material_ui.dart';

const _pillKey = Key('pill');
const _barKey = Key('bar');
const _pageKey = Key('page');

/// A phone 402 x 874 with a 34 home-indicator inset, like an iPhone 17 Pro.
Future<void> _pump(
  WidgetTester tester, {
  required bool extendBody,
  double? barHeight,
}) async {
  tester.view.physicalSize = const Size(402, 874);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(bottom: 34);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        extendBody: extendBody,
        body: const UpdatePillOverlay(
          pill: SizedBox(key: _pillKey, width: 200, height: 36),
          child: ColoredBox(key: _pageKey, color: Colors.black),
        ),
        bottomNavigationBar: barHeight == null
            ? null
            : SizedBox(key: _barKey, height: barHeight),
      ),
    ),
  );
}

void main() {
  testWidgets('a plain tab bar: the pill floats 8 above it', (tester) async {
    await _pump(tester, extendBody: false, barHeight: 80 + 34);
    final pill = tester.getRect(find.byKey(_pillKey));
    final bar = tester.getRect(find.byKey(_barKey));
    expect(pill.bottom, bar.top - 8);
    expect(pill.center.dx, 201);
    // The page keeps its whole area; nothing is pushed down at the top.
    expect(tester.getRect(find.byKey(_pageKey)).top, 0);
  });

  testWidgets('the glass dock: the pill sits above the floating bar', (
    tester,
  ) async {
    // The dock reserves 80 + the home inset; the native bar draws in about
    // the bottom 82 of it (measured in the simulator).
    await _pump(tester, extendBody: true, barHeight: 80 + 34);
    final pill = tester.getRect(find.byKey(_pillKey));
    expect(pill.bottom, 874 - (80 + 34 - 12));
    expect(pill.bottom, lessThanOrEqualTo(874 - 82 - 8));
    // The page runs under the dock, as before.
    expect(tester.getRect(find.byKey(_pageKey)).bottom, 874);
  });

  testWidgets('no tab bar (tablet rail): 8 above the bottom edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(size: Size(800, 600)),
            child: UpdatePillOverlay(
              pill: SizedBox(key: _pillKey, width: 200, height: 36),
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.byKey(_pillKey)).bottom,
      tester.view.physicalSize.height / tester.view.devicePixelRatio - 8,
    );
  });
}
