// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/pull_to_refresh.dart';
import 'package:material_ui/material_ui.dart';

Widget _list(TargetPlatform platform, Future<void> Function() onRefresh) =>
    MaterialApp(
      theme: ThemeData(platform: platform),
      home: Scaffold(
        body: PullToRefresh(
          onRefresh: onRefresh,
          child: Builder(
            builder: (context) => CustomScrollView(
              slivers: [
                PullToRefresh.sliver(context, top: 100),
                SliverList.builder(
                  itemCount: 30,
                  itemBuilder: (context, index) =>
                      SizedBox(height: 80, child: Text('row $index')),
                ),
              ],
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('iPhone: the iOS refresh under the bars, and a pull runs it', (
    tester,
  ) async {
    var refreshed = 0;
    await tester.pumpWidget(_list(TargetPlatform.iOS, () async => refreshed++));
    expect(find.byType(CupertinoSliverRefreshControl), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsNothing);
    // The room for the bars stays: the first row starts below it.
    expect(tester.getTopLeft(find.text('row 0')).dy, 100);

    await tester.fling(find.text('row 0'), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(refreshed, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('elsewhere: Material\'s spinner, the same room above', (
    tester,
  ) async {
    await tester.pumpWidget(_list(TargetPlatform.android, () async {}));
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.byType(CupertinoSliverRefreshControl), findsNothing);
    expect(tester.getTopLeft(find.text('row 0')).dy, 100);
  });
}
