// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:kuchie/src/widgets/manga_cover/widgets/continue_reading_button.dart';
import 'package:material_ui/material_ui.dart';

/// A library reload handed every tile an equal series and rebuilt every
/// cover, stuttering the grid after swiping back from a series.
void main() {
  final cover = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAECAAAAABqswrmAAAADElEQVR4nGNoYABDAAgIAgGxLR1jAAAAAElFTkSuQmCC',
    ),
  );

  Widget tile({required String title, VoidCallback? onContinue}) =>
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 300,
                child: MangaCoverGridTile(
                  coverImage: cover,
                  titleOverride: title,
                  showBadges: false,
                  onPressed: () {},
                  onContinueReading: onContinue,
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('an unchanged tile keeps its card; a changed one redraws', (
    tester,
  ) async {
    await tester.pumpWidget(tile(title: 'One'));
    final first = tester.widget<Card>(find.byType(Card));

    await tester.pumpWidget(tile(title: 'One'));
    expect(identical(tester.widget<Card>(find.byType(Card)), first), isTrue);

    await tester.pumpWidget(tile(title: 'Two'));
    expect(identical(tester.widget<Card>(find.byType(Card)), first), isFalse);
    expect(find.text('Two'), findsOneWidget);
    expect(find.text('One'), findsNothing);
  });

  testWidgets('a kept card calls the newest continue-reading callback', (
    tester,
  ) async {
    var older = 0;
    var newer = 0;
    await tester.pumpWidget(tile(title: 'One', onContinue: () => older++));
    final first = tester.widget<Card>(find.byType(Card));
    await tester.pumpWidget(tile(title: 'One', onContinue: () => newer++));
    expect(identical(tester.widget<Card>(find.byType(Card)), first), isTrue);

    await tester.tap(find.byType(ContinueReadingButton));
    await tester.pump();
    expect(older, 0);
    expect(newer, 1);
  });

  testWidgets('a theme change redraws the kept card', (tester) async {
    Widget themed(Color seed) => ProviderScope(
      child: MaterialApp(
        theme: ThemeData(colorSchemeSeed: seed),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 300,
            child: MangaCoverGridTile(
              coverImage: cover,
              titleOverride: 'One',
              showBadges: false,
              selected: true,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(themed(Colors.blue));
    await tester.pumpAndSettle();
    final first = tester.widget<Card>(find.byType(Card));
    await tester.pumpWidget(themed(Colors.red));
    await tester.pumpAndSettle();
    final second = tester.widget<Card>(find.byType(Card));
    expect(identical(second, first), isFalse);
    final border = (second.shape! as RoundedRectangleBorder).side.color;
    expect(border, ThemeData(colorSchemeSeed: Colors.red).colorScheme.primary);
  });
}
