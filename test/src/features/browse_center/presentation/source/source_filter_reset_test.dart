// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/manga_page.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/source_manga_list_screen.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../manga_book/reader/reader_test_fixtures.dart';

const _hint = "Tap 'Reset' to load filters";

Filter _checkBox(String name) => Filter.fromJson({
  '__typename': 'CheckBoxFilter',
  'name': name,
  'checkBoxState': false,
});

final _author = Filter.fromJson({
  '__typename': 'TextFilter',
  'name': 'Author',
  'textState': '',
});

/// What many extensions list at first, and once their site has answered.
final _before = [
  _checkBox('Completed'),
  _author,
  Filter.fromJson({'__typename': 'HeaderFilter', 'name': _hint}),
];
final _after = [_checkBox('Romance'), _checkBox('Completed'), _author];

void main() {
  for (final (name, glass, size) in [
    ('iPhone sheet', true, const Size(402, 874)),
    ('Material sheet', false, const Size(443, 994)),
    ('drawer', false, const Size(852, 560)),
    ('desktop panel', false, const Size(1400, 980)),
  ]) {
    group(name, () {
      testWidgets('Reset asks for the filters again and shows them', (
        tester,
      ) async {
        final sources = _Sources();
        await _openFilters(tester, sources, size: size, glass: glass);
        expect(find.text(_hint), findsOneWidget);
        expect(find.text('Romance'), findsNothing);
        sources.calls.clear();

        await tester.tap(find.text('Reset'));
        await _frames(tester);

        // First the filters: an extension answers one request at a time, and
        // the list of series waits for the site.
        expect(sources.calls, ['filters', 'series']);
        expect(find.text('Romance'), findsOneWidget);
        expect(find.text(_hint), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Reset keeps the filters when they cannot be read again', (
        tester,
      ) async {
        final sources = _Sources();
        await _openFilters(tester, sources, size: size, glass: glass);
        final answer = sources.nextFilters = Completer();
        await tester.tap(find.text('Completed'));
        await tester.enterText(find.byType(TextField).last, 'Oda');
        await _frames(tester);
        expect(_ticked(tester, 'Completed'), isTrue);
        expect(find.text('Oda'), findsOneWidget);

        await tester.tap(find.text('Reset'));
        await _frames(tester);
        expect(find.text(_hint), findsOneWidget, reason: 'while asking');
        expect(_ticked(tester, 'Completed'), isFalse);
        expect(find.text('Oda'), findsNothing);

        answer.completeError(Exception('The source did not answer'));
        await _frames(tester);
        expect(find.text(_hint), findsOneWidget);
        expect(_ticked(tester, 'Completed'), isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the next series are those of the filters now', (
        tester,
      ) async {
        final sources = _Sources();
        await _openFilters(tester, sources, size: size, glass: glass);
        await tester.tap(find.text('Completed'));
        await _frames(tester);
        await tester.tap(find.byType(FilledButton));
        await _frames(tester);
        expect(sources.lastFilters, [
          FilterChange(checkBoxState: true, position: 0),
        ]);

        await _tapFilter(tester);
        expect(_ticked(tester, 'Completed'), isTrue);
        await tester.tap(find.text('Reset'));
        await _frames(tester);
        expect(sources.lastFilters, isEmpty);
        expect(_ticked(tester, 'Completed'), isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a choice made before the filters arrive stays with its '
          'filter', (tester) async {
        final sources = _Sources();
        await _openFilters(tester, sources, size: size, glass: glass);
        final answer = sources.nextFilters = Completer();
        await tester.tap(find.text('Reset'));
        await _frames(tester);
        await tester.tap(find.text('Completed'));
        await _frames(tester);

        answer.complete(_after);
        await _frames(tester);
        expect(_ticked(tester, 'Romance'), isFalse);
        expect(_ticked(tester, 'Completed'), isTrue);

        await tester.tap(find.byType(FilledButton));
        await _frames(tester);
        expect(sources.lastFilters, [
          FilterChange(checkBoxState: true, position: 1),
        ]);
      });

      testWidgets('filters applied before the new ones arrive stay with their '
          'filter', (tester) async {
        final sources = _Sources();
        await _openFilters(tester, sources, size: size, glass: glass);
        final answer = sources.nextFilters = Completer();
        await tester.tap(find.text('Reset'));
        await _frames(tester);
        await tester.tap(find.text('Completed'));
        await _frames(tester);
        await tester.tap(find.byType(FilledButton));
        await _frames(tester);
        expect(sources.lastFilters, [
          FilterChange(checkBoxState: true, position: 0),
        ]);

        answer.complete(_after);
        await _frames(tester);
        final screen = tester.element(find.byType(SourceMangaListScreen));
        expect(
          ProviderScope.containerOf(
            screen,
          ).read(appliedSourceFilterProvider('1')),
          [FilterChange(checkBoxState: true, position: 1)],
        );
      });
    });
  }
}

bool? _ticked(WidgetTester tester, String filter) => tester
    .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, filter))
    .value;

Future<void> _openFilters(
  WidgetTester tester,
  _Sources sources, {
  required Size size,
  required bool glass,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        toastProvider.overrideWithValue(null),
        sourceRepositoryProvider.overrideWithValue(sources),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (_, child) => AppleGlassScope(available: glass, child: child!),
        // On a desktop the filter button is in the bar above the page.
        home: Builder(
          builder: (context) => Column(
            children: [
              if (showsMergedTopBar(context))
                const Material(child: DesktopTopBar()),
              const Expanded(
                child: SourceMangaListScreen(
                  sourceId: '1',
                  sourceType: SourceType.SEARCH,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await _frames(tester);
  await _tapFilter(tester);
}

Future<void> _tapFilter(WidgetTester tester) async {
  final label = find.text('Filter');
  await tester.tap(
    label.evaluate().isEmpty
        ? find.byIcon(FluentIcons.filter_24_regular)
        : label.last,
  );
  await _frames(tester);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

class _Sources extends Fake implements SourceRepository {
  final calls = <String>[];
  List<FilterChange>? lastFilters;
  Completer<List<Filter>?>? nextFilters;
  var _asked = 0;

  @override
  Future<SourceDto?> getSource(String sourceId) async => SourceDto.fromJson({
    'displayName': 'Source',
    'iconUrl': '',
    'id': sourceId,
    'isConfigurable': false,
    'contentWarning': 'SAFE',
    'lang': 'en',
    'name': 'Source',
    'supportsLatest': false,
    '__typename': 'SourceType',
    'meta': const [],
    'extension': {
      'pkgName': 'pkg',
      'repo': 'repo',
      'isObsolete': false,
      '__typename': 'ExtensionType',
    },
  });

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) {
    calls.add('filters');
    final next = nextFilters;
    if (next != null) return next.future;
    return Future.value(_asked++ == 0 ? _before : _after);
  }

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) async {
    calls.add('series');
    lastFilters = filters;
    return Fragment$SourceMangaPage(
      hasNextPage: false,
      mangas: [testManga().copyWith(id: 1, title: 'Series 1')],
    );
  }
}
