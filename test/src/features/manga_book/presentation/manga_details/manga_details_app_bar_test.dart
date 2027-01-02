// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/manga_details_app_bar.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:material_ui/material_ui.dart';

/// Scrolling a series built the bar and its native glass buttons again in
/// every frame. Only the shade behind them follows the scrolling now.
void main() {
  Future<ValueNotifier<double>> pump(
    WidgetTester tester, {
    bool twoColumn = false,
  }) async {
    tester.view.physicalSize = Size(twoColumn ? 1100 : 402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final offset = ValueNotifier<double>(0);
    addTearDown(offset.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AppleGlassScope(
          available: defaultTargetPlatform == TargetPlatform.iOS,
          child: Scaffold(
            extendBodyBehindAppBar: true,
            appBar: MangaDetailsAppBar(
              title: const Text('Lantern Harbor'),
              actions: const [Icon(Icons.share)],
              scrollOffset: offset,
              coverBehindBar: true,
              twoColumn: twoColumn,
            ),
            body: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return offset;
  }

  final bar = find.byType(AppBar);
  BoxDecoration shade(WidgetTester tester) =>
      tester
              .widget<DecoratedBox>(
                find
                    .descendant(of: bar, matching: find.byType(DecoratedBox))
                    .first,
              )
              .decoration
          as BoxDecoration;

  testWidgets('the shade goes with the cover; the bar is built again once, '
      'when the clock changes colour', (tester) async {
    final offset = await pump(tester);
    final atRest = tester.widget<AppBar>(bar);
    expect(atRest.systemOverlayStyle, SystemUiOverlayStyle.light);
    expect(shade(tester).gradient!.colors.first.a, closeTo(.45, .01));

    offset.value = 40;
    await tester.pump();
    expect(shade(tester).gradient!.colors.first.a, closeTo(.45 * .75, .01));
    expect(identical(tester.widget<AppBar>(bar), atRest), isTrue);

    offset.value = 100;
    await tester.pump();
    final away = tester.widget<AppBar>(bar);
    expect(away.systemOverlayStyle, isNull, reason: 'the cover has gone');

    offset.value = 400;
    await tester.pump();
    expect(shade(tester).gradient!.colors.first.a, 0);
    expect(identical(tester.widget<AppBar>(bar), away), isTrue);

    offset.value = 0;
    await tester.pump();
    expect(
      tester.widget<AppBar>(bar).systemOverlayStyle,
      SystemUiOverlayStyle.light,
    );
    expect(find.text('Lantern Harbor'), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('on Android the bar fills and takes the title over', (
    tester,
  ) async {
    debugAndroidOverride = true;
    addTearDown(() => debugAndroidOverride = null);
    final offset = await pump(tester);
    expect(find.text('Lantern Harbor'), findsNothing);
    expect(shade(tester).gradient, isNotNull);

    offset.value = 70;
    await tester.pump();
    final opacity = find.ancestor(
      of: find.text('Lantern Harbor'),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity.first).opacity, .5);
    expect(shade(tester).color!.a, closeTo(.5, .01));

    offset.value = 300;
    await tester.pump();
    expect(tester.widget<Opacity>(opacity.first).opacity, 1);
    expect(shade(tester).color!.a, 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('two columns keep a plain bar with the title', (tester) async {
    final offset = await pump(tester, twoColumn: true);
    final atRest = tester.widget<AppBar>(bar);
    expect(find.text('Lantern Harbor'), findsOneWidget);
    expect(atRest.flexibleSpace, isNull);
    expect(atRest.backgroundColor!.a, 1);
    offset.value = 30;
    await tester.pump();
    expect(identical(tester.widget<AppBar>(bar), atRest), isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
