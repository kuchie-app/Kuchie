// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_thumbnail_viewer/cover_viewer.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_thumbnail_viewer/manga_thumbnail_viewer.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../reader/reader_test_fixtures.dart';

void main() {
  testWidgets('the full cover grows out of the tapped cover and back', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final manga = testManga();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 20, top: 100),
                child: CardTheme(
                  data: const CardThemeData(margin: EdgeInsets.zero),
                  child: Builder(
                    builder: (cover) => GestureDetector(
                      onTap: () => openCoverViewer(cover, manga, from: cover),
                      child: const SizedBox(
                        key: ValueKey('card'),
                        width: 100,
                        height: 150,
                        child: Card(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Rect flying() => tester.getRect(
      find.descendant(
        of: find.byType(MangaThumbnailViewer),
        matching: find.byType(ClipRRect),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump();
    // First frame: right on the card.
    expect(flying().topLeft, offsetMoreOrLessEquals(const Offset(20, 100)));
    expect(flying().width, moreOrLessEquals(100));

    await tester.pump(const Duration(milliseconds: 200));
    final midway = flying();
    expect(midway.width, greaterThan(100));
    expect(midway.width, lessThan(390 - 32));

    await tester.pumpAndSettle();
    // Landed: as wide as the screen allows, in the cover's proportions.
    expect(flying().width, moreOrLessEquals(390 - 32));
    expect(flying().height, moreOrLessEquals((390 - 32) * 1.5));

    Navigator.of(tester.element(find.byType(MangaThumbnailViewer))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    // Nearly home: back over the card.
    expect(flying().width, lessThan(130));
    await tester.pumpAndSettle();
    expect(find.byType(MangaThumbnailViewer), findsNothing);
  });

  testWidgets('with Reduce Motion the cover fades in where it rests', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final manga = testManga();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (cover) => GestureDetector(
                onTap: () => openCoverViewer(cover, manga, from: cover),
                child: const SizedBox(
                  key: ValueKey('card'),
                  width: 100,
                  height: 150,
                  child: Card(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('card')));
    await tester.pump();
    await tester.pump();
    final rect = tester.getRect(
      find.descendant(
        of: find.byType(MangaThumbnailViewer),
        matching: find.byType(ClipRRect),
      ),
    );
    expect(rect.width, moreOrLessEquals(390 - 32));
    await tester.pumpAndSettle();
  });
}
