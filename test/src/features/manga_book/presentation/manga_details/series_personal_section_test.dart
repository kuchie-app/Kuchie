// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/series_personal_section.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(
  WidgetTester tester, {
  required String notes,
  VoidCallback? onEditNotes,
}) => tester.pumpWidget(
  MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SeriesPersonalSection(
        rating: 0,
        onRate: (_) async {},
        notes: notes,
        onEditNotes: onEditNotes ?? () {},
      ),
    ),
  ),
);

void main() {
  testWidgets('no notes leaves no empty Notes button', (tester) async {
    await _pump(tester, notes: '  ');
    expect(find.text('Notes'), findsNothing);
    expect(find.text('Edit notes'), findsNothing);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('notes show as a card that opens them', (tester) async {
    var opened = 0;
    await _pump(
      tester,
      notes: 'Stopped at ch 45, waiting for season 2',
      onEditNotes: () => opened++,
    );
    await tester.pump();
    expect(find.text('Stopped at ch 45, waiting for season 2'), findsOneWidget);
    await tester.tap(find.byType(NotesPreview), warnIfMissed: false);
    expect(opened, 1);
  });

  testWidgets('notes show their formatting, not the marks', (tester) async {
    await _pump(tester, notes: '**Important** point');
    await tester.pump();
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('Important', findRichText: true), findsWidgets);
  });
}
