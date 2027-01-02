// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_edits.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_edit_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/manga_description.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/features/sync/controller/series_sides.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/navigation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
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

class _Repository extends Mock implements MangaBookRepository {}

/// The server's series is ten times that on the side shown now.
class _Sides extends Fake implements SeriesSides {
  @override
  Future<int> current(int mangaId) async => mangaId * 10;
}

Future<void> _pump(
  WidgetTester tester, {
  TargetPlatform? platform,
  List<Override> extra = const [],
}) async {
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
        ...extra,
      ],
      child: MaterialApp(
        theme: platform == null ? null : ThemeData(platform: platform),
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
      expect(find.widgetWithText(SeriesGenreChip, tag), findsOneWidget);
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
    final action = find.widgetWithText(SeriesGenreChip, 'Action');
    await tester.tap(
      find.descendant(of: action, matching: find.byTooltip('Delete')),
    );
    await tester.pump();
    expect(find.text('Removed from source'), findsOneWidget);
    expect(_canSave(tester), isTrue);

    final removed = find.byWidgetPredicate(
      (widget) => widget is SeriesGenreChip && widget.struck,
    );
    expect(removed, findsOneWidget);
    await tester.tap(removed);
    await tester.pump();
    expect(find.text('Removed from source'), findsNothing);
    expect(removed, findsNothing);
    expect(find.widgetWithText(SeriesGenreChip, 'Action'), findsOneWidget);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('iOS: status value at the row end, reset row is red text', (
    tester,
  ) async {
    await _pump(tester, platform: TargetPlatform.iOS);
    final status = find.widgetWithText(ListTile, 'Status');
    expect(
      find.descendant(of: status, matching: find.byType(SettingsValue)),
      findsOneWidget,
    );
    final reset = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Restore source data'),
    );
    expect(reset.leading, isNull);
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

  testWidgets('what was typed before a switch goes to the side shown now', (
    tester,
  ) async {
    final repository = _Repository();
    final saved = <(int, Map<String, String?>)>[];
    when(
      () => repository.saveMangaMeta(
        mangaId: any(named: 'mangaId'),
        values: any(named: 'values'),
      ),
    ).thenAnswer((call) async {
      saved.add((
        call.namedArguments[#mangaId] as int,
        call.namedArguments[#values] as Map<String, String?>,
      ));
    });
    final id = _manga().id;
    await _pump(
      tester,
      extra: [
        mangaBookRepositoryProvider.overrideWithValue(repository),
        seriesSidesProvider.overrideWithValue(_Sides()),
        mangaWithIdProvider(mangaId: id * 10).overrideWith(_Manga.new),
      ],
    );
    // The switch leaves this page open.
    expect(
      ModalRoute.of(tester.element(find.text('Edit info'))),
      isA<TypingPageRoute<void>>(),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Mine');
    await tester.pump();
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit info'), findsNothing);
    expect(saved.single.$1, id * 10);
    expect(saved.single.$2.values, contains('Mine'));
  });
}
