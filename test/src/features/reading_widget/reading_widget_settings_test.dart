// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/reading_widget/reading_widget_preferences.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/reading_widget/reading_widget_settings_tile.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/compact_switch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the widget page picks the look and the next chapter button', (
    tester,
  ) async {
    // A phone's height, so the rows below the preview are built.
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ReadingWidgetSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Shelf and the button by default.
    Finder checked(String title) => find.descendant(
      of: find.widgetWithText(ListTile, title),
      matching: find.byType(Icon),
    );
    expect(checked('Shelf'), findsOneWidget);
    expect(checked('List'), findsNothing);
    expect(
      tester.widget<CompactSwitch>(find.byType(CompactSwitch)).value,
      isTrue,
    );
    // The preview shows the shelf with the finished chapter's button.
    ReadingWidgetStage stage() =>
        tester.widget<ReadingWidgetStage>(find.byType(ReadingWidgetStage));
    expect(stage().style, ReadingWidgetStyle.shelf);
    expect(find.text('Next chapter'), findsOneWidget);

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(
      container.read(readingWidgetStyleKeyProvider),
      ReadingWidgetStyle.list,
    );
    expect(
      prefs.getInt(DBKeys.readingWidgetStyle.name),
      ReadingWidgetStyle.list.index,
    );
    expect(checked('List'), findsOneWidget);
    expect(stage().style, ReadingWidgetStyle.list);
    expect(find.text('Next chapter'), findsOneWidget);

    await tester.tap(find.text('Next chapter button'));
    await tester.pumpAndSettle();
    expect(container.read(readingWidgetNextChapterProvider), isFalse);
    expect(prefs.getBool(DBKeys.readingWidgetNextChapter.name), isFalse);
    expect(stage().next, isFalse);
    expect(find.text('Next chapter'), findsNothing);
  });
}
