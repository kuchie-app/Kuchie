// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/manga_page.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/source_manga_list_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/source_manga_list/widgets/source_type_selectable_chip.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Popular, Latest and Filter on the smallest iPhone Kuchie runs on (SE, 1st
/// generation). Its row was cut off in languages with long words.
void main() {
  setUpAll(() async {
    for (final weight in ['Regular', 'Medium']) {
      final font = File('assets/fonts/inter/Inter-$weight.ttf');
      await (FontLoader(
        'Inter',
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  testWidgets('every language fits or scrolls on a 320 pt iPhone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final cut = <String>[];
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(locale),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(preferences),
            toastProvider.overrideWithValue(null),
            sourceRepositoryProvider.overrideWithValue(_Sources()),
          ],
          child: MaterialApp(
            theme: ThemeData(fontFamily: 'Inter'),
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SourceMangaListScreen(
              sourceId: '1',
              sourceType: SourceType.POPULAR,
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (tester.takeException() != null) cut.add('$locale');
      final filter = find.byType(SourceTypeSelectableChip).last;
      await tester.ensureVisible(filter);
      await tester.pump();
      final shown = tester.getRect(filter);
      if (shown.left < 0 || shown.right > 320) cut.add('$locale: $shown');
    }
    expect(cut, isEmpty);
  });
}

class _Sources extends Fake implements SourceRepository {
  @override
  Future<SourceDto?> getSource(String sourceId) async => SourceDto.fromJson({
    '__typename': 'SourceType',
    'displayName': 'Lantern',
    'homeUrl': null,
    'iconUrl': '',
    'id': '1',
    'isConfigurable': true,
    'contentWarning': 'SAFE',
    'lang': 'en',
    'name': 'Lantern',
    'supportsLatest': true,
    'meta': const <Object>[],
    'extension': {
      '__typename': 'ExtensionType',
      'pkgName': 'lantern',
      'repo': null,
      'isObsolete': false,
    },
  });

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) async => null;

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) async => Fragment$SourceMangaPage(hasNextPage: false, mangas: const []);
}
