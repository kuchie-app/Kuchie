// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/domain/duplicate_matcher.dart';
import 'package:kuchie/src/features/library/presentation/library/combine_picker_screen.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MangaDto _manga(int id, String title, {int? position}) =>
    MangaDto.fromJson(
      localMangaJson(
        LocalSeries(id: 's$id', title: title, chapters: const []),
        id: id,
        categoryIds: const [],
      ),
    ).copyWith(
      meta: [
        if (position != null)
          Fragment$MangaDto$meta(
            key: sourceGroupMetaKey,
            value: SourceLink(group: 'g', position: position).encode(),
          ),
      ],
    );

void main() {
  test('only titles that share enough are alike', () {
    double like(String a, String b) =>
        titleLikeness(normalizeTitle(a), normalizeTitle(b));

    expect(like('Night Ferry', 'NIGHT-FERRY!'), 1);
    expect(like('The Night Ferry', 'Night Ferry'), inExclusiveRange(.5, 1));
    expect(like('Night Ferry', 'Lantern Station'), 0);
    // "The" alone says nothing.
    expect(like('The King', 'The Maid'), 0);
    expect(like('', ''), 0);
  });

  testWidgets('lists the library without the series itself, and searches it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          combinedChaptersProvider.overrideWith((ref) async => const {}),
          localLibraryActiveProvider.overrideWithValue(false),
          libraryMangaListProvider.overrideWith(
            (ref) async => [
              _manga(1, 'Night Ferry', position: 0),
              _manga(2, 'Night Ferry (Fans)', position: 1),
              _manga(3, 'The Night Ferry'),
              _manga(4, 'Lantern Station'),
            ],
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CombinePickerScreen(mangaId: 1, title: 'Night Ferry'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Once as a similar title and once in the list.
    expect(find.text('The Night Ferry'), findsNWidgets(2));
    expect(find.text('Lantern Station'), findsOneWidget);
    // Its own sources are combined already.
    expect(find.text('Night Ferry'), findsOneWidget, reason: 'the page title');
    expect(find.text('Night Ferry (Fans)'), findsNothing);

    // Search is a button until it is needed.
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.byTooltip('Search your library'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'lantern');
    await tester.pumpAndSettle();
    expect(find.text('Lantern Station'), findsOneWidget);
    expect(find.text('The Night Ferry'), findsNothing);
    // What is not in the library can still be looked for.
    expect(find.text('Find in other sources'), findsOneWidget);
  });
}
