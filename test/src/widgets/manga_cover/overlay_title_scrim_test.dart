// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/library_manga_grid_view.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:material_ui/material_ui.dart';

final _cover = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAECAAAAABqswrmAAAADElEQVR4nGNoYABDAAgIAgGxLR1jAAAAAElFTkSuQmCC',
  ),
);

Future<void> _pumpTile(WidgetTester tester, double width) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: width * 1.5,
            child: MangaCoverGridTile(
              coverImage: _cover,
              titleOverride: 'Aching',
              showBadges: false,
              onPressed: () {},
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  test('the scrim deepens from clear to 90 % black', () {
    final alphas = [for (final c in overlayTitleScrim.colors) c.a];
    expect(alphas.first, 0);
    for (var i = 1; i < alphas.length; i++) {
      expect(alphas[i], greaterThan(alphas[i - 1]));
    }
    expect(alphas.last, greaterThanOrEqualTo(.85));
    expect(overlayTitleScrim.stops, hasLength(alphas.length));
  });

  test('title size stays the same across column counts', () {
    expect(overlayTitleFontSize(90), 12);
    expect(overlayTitleFontSize(122), 16);
    expect(overlayTitleFontSize(190), 16);
  });

  test('two columns on any iPhone, more on wider screens', () {
    expect(iosAutoColumns(375), 2);
    expect(iosAutoColumns(402), 2);
    expect(iosAutoColumns(440), 2);
    expect(iosAutoColumns(768), 4);
    expect(iosAutoColumns(1024), 5);
  });

  testWidgets('the overlay title sits on its own scrim at a readable size', (
    tester,
  ) async {
    await _pumpTile(tester, 190);
    await tester.pump();
    final title = find.text('Aching');
    expect(title, findsOneWidget);
    expect(tester.widget<Text>(title).style?.fontSize, 16);
    final scrim = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          (w.decoration as BoxDecoration?)?.gradient == overlayTitleScrim,
    );
    expect(scrim, findsOneWidget);
    // The scrim covers the bottom half of the cover, above and under the text.
    final scrimRect = tester.getRect(scrim);
    final coverRect = tester.getRect(find.byType(MangaCoverGridTile));
    final textRect = tester.getRect(title);
    expect(scrimRect.top, lessThan(textRect.top - 20));
    expect(scrimRect.bottom, greaterThanOrEqualTo(textRect.bottom));
    expect(
      scrimRect.height,
      closeTo(coverRect.height / 2, coverRect.height * .05),
    );

    await _pumpTile(tester, 90);
    await tester.pump();
    expect(tester.widget<Text>(find.text('Aching')).style?.fontSize, 12);
  });

  testWidgets('a title below the cover has no scrim', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 190,
                height: 330,
                child: MangaCoverGridTile(
                  coverImage: _cover,
                  titleOverride: 'Aching',
                  titleBelow: true,
                  showBadges: false,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            (w.decoration as BoxDecoration?)?.gradient == overlayTitleScrim,
      ),
      findsNothing,
    );
  });
}
