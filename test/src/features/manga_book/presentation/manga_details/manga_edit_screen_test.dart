// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_edits.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_edit_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../reader/reader_test_fixtures.dart';

MangaDto _manga() => testManga().copyWith(
  author: 'Oda',
  genre: const ['Action', 'Comedy'],
  meta: [
    Fragment$MangaDto$meta(key: userTagsMetaKey, value: jsonEncode(['Mine'])),
  ],
);

class _Manga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => _manga();
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(430, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        mangaWithIdProvider(mangaId: 1).overrideWith(_Manga.new),
        libraryMangaListProvider.overrideWith((ref) async => [_manga()]),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => openMangaEdit(context, 1),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder _saveButton() => find.ancestor(
  of: find.byTooltip('Save'),
  matching: find.byType(IconButton),
);

bool _canSave(WidgetTester tester) =>
    tester.widget<IconButton>(_saveButton()).onPressed != null;

void main() {
  testWidgets('Save waits for a change, and a reset brings the source back', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Edit info'), findsOneWidget);
    expect(_canSave(tester), isFalse);
    // Genres and the reader's own tag are one list.
    for (final tag in ['Action', 'Comedy', 'Mine']) {
      expect(find.widgetWithText(InputChip, tag), findsOneWidget);
    }

    final title = find.widgetWithText(TextField, 'Title');
    await tester.enterText(title, 'My Title');
    await tester.pump();
    expect(_canSave(tester), isTrue);
    expect(find.text('Source: Test Manga'), findsOneWidget);

    await tester.tap(find.byTooltip('Use source value').first);
    await tester.pump();
    expect(find.text('Source: Test Manga'), findsNothing);
    expect(_canSave(tester), isFalse);

    await tester.enterText(title, '  ');
    await tester.pump();
    expect(find.text("Title can't be empty"), findsOneWidget);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('a removed genre waits under Removed from source', (
    tester,
  ) async {
    await _pump(tester);
    final action = find.widgetWithText(InputChip, 'Action');
    await tester.tap(
      find.descendant(of: action, matching: find.byTooltip('Delete')),
    );
    await tester.pump();
    expect(find.text('Removed from source'), findsOneWidget);
    expect(_canSave(tester), isTrue);

    await tester.tap(find.widgetWithText(ActionChip, 'Action'));
    await tester.pump();
    expect(find.text('Removed from source'), findsNothing);
    expect(find.widgetWithText(InputChip, 'Action'), findsOneWidget);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('closing with changes asks first', (tester) async {
    await _pump(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Author'), 'Someone');
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit info'), findsNothing);
  });
}
