// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/widgets/source_manga_filter.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Filter _checkBox(String name) => Filter.fromJson({
  '__typename': 'CheckBoxFilter',
  'name': name,
  'checkBoxState': false,
});

Widget _harness({
  required List<Filter> filters,
  required List<FilterChange> appliedChanges,
  ValueChanged<List<FilterChange>?>? onSubmitted,
  bool panel = false,
}) => ProviderScope(
  overrides: [
    baseSourceMangaFilterListProvider('1').overrideWith((ref) => filters),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: SourceMangaFilter(
      sourceId: '1',
      appliedChanges: appliedChanges,
      onSubmitted: onSubmitted ?? (_) {},
      onReset: () {},
      inSheet: panel,
    ),
  ),
);

void main() {
  testWidgets('applying a second filter keeps the one already applied', (
    tester,
  ) async {
    List<FilterChange>? submitted;
    await tester.pumpWidget(
      _harness(
        filters: [_checkBox('Completed'), _checkBox('Licensed')],
        appliedChanges: [FilterChange(checkBoxState: true, position: 0)],
        onSubmitted: (value) => submitted = value,
      ),
    );
    await tester.pump();

    await tester.tap(find.widgetWithText(CheckboxListTile, 'Licensed'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Filter'));
    await tester.pump();

    expect(submitted, isNotNull);
    expect(
      submitted,
      containsAll(<FilterChange>[
        FilterChange(checkBoxState: true, position: 0),
        FilterChange(checkBoxState: true, position: 1),
      ]),
    );
  });

  Filter select(String name, List<String> choices) => Filter.fromJson({
    '__typename': 'SelectFilter',
    'name': name,
    'selectState': 0,
    'displayValues': choices,
  });

  testWidgets('a choice on the panel waits for Apply filters', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    List<FilterChange>? submitted;
    await tester.pumpWidget(
      _harness(
        panel: true,
        filters: [
          select('Status', ['All', 'Completed']),
        ],
        appliedChanges: [],
        onSubmitted: (value) => submitted = value,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    expect(find.text('All'), findsNothing);
    expect(find.text('Completed'), findsOneWidget);
    expect(submitted, isNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Apply filters'));
    expect(submitted, [FilterChange(selectState: 1, position: 0)]);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('a source with every kind of filter keeps their places', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(375, 667)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    List<FilterChange>? submitted;
    Filter header(String name) =>
        Filter.fromJson({'__typename': 'HeaderFilter', 'name': name});
    await tester.pumpWidget(
      _harness(
        panel: true,
        filters: [
          header('NOTE: Other filters are ignored with a text search'),
          header('Second note'),
          Filter.fromJson({
            '__typename': 'TextFilter',
            'name': 'Author',
            'textState': '',
          }),
          Filter.fromJson({'__typename': 'SeparatorFilter', 'name': ''}),
          select('Year', [for (var i = 0; i < 150; i++) '${1900 + i}']),
          Filter.fromJson({
            '__typename': 'GroupFilter',
            'name': 'Genres',
            'groupState': [
              for (var i = 0; i < 300; i++)
                {
                  '__typename': 'TriStateFilter',
                  'name': 'Genre $i',
                  'tristate': 'IGNORE',
                },
            ],
          }),
          header(''),
          Filter.fromJson({'__typename': 'SeparatorFilter', 'name': ''}),
        ],
        appliedChanges: [],
        onSubmitted: (value) => submitted = value,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('NOTE: Other'), findsOneWidget);
    expect(find.textContaining('Second note'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Somebody');
    await tester.tap(find.text('Genres'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Genre 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Genre 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply filters'));

    expect(submitted, [
      FilterChange(textState: 'Somebody', position: 2),
      FilterChange(
        position: 5,
        groupChange: FilterChange(triState: TriState.INCLUDE, position: 1),
      ),
    ]);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
