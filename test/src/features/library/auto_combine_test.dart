// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:fluttertoast/fluttertoast.dart' show FToastBuilder;
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/domain/duplicate_matcher.dart';
import 'package:kuchie/src/features/library/presentation/duplicates/auto_combine_sheet.dart';
import 'package:kuchie/src/features/library/presentation/duplicates/controller/library_duplicates_controller.dart';
import 'package:kuchie/src/features/library/presentation/duplicates/library_duplicates_screen.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../manga_book/reader/reader_test_fixtures.dart';

MangaDto _m(int id, String title, String source, {int chapters = 0}) {
  final manga = testManga();
  return manga.copyWith.call(
    id: id,
    title: title,
    sourceId: source,
    chapters: manga.chapters.copyWith(totalCount: chapters),
  );
}

DupGroup _dup(
  String title,
  List<int> ids, [
  Set<DupReason> reasons = const {DupReason.title},
]) => (header: title, memberIds: ids, reasons: reasons);

class _Scan extends LibraryDuplicates {
  _Scan(this.groups);
  final List<DupGroup> groups;
  @override
  Future<List<DupGroup>> build({required bool checkDescriptions}) async =>
      groups;
}

class _Book extends MangaBookRepository {
  _Book(super.client);
  final links = <int, SourceLink?>{};

  @override
  Future<void> saveMangaMeta({
    required int mangaId,
    required Map<String, String?> values,
  }) async => links[mangaId] = SourceLink.decode(values[sourceGroupMetaKey]);
}

void main() {
  test('only the same title from different sources is certain', () {
    final library = [
      _m(1, 'A', 's1', chapters: 3),
      _m(2, 'A', 's2', chapters: 9),
      _m(3, 'B', 's1'),
      _m(4, 'B', 's1'),
      _m(5, 'C', 's1'),
      _m(6, 'Other', 's2'),
    ];
    final found = combinableDuplicates(
      [
        _dup('A', [1, 2]),
        // Two from one source may be two editions.
        _dup('B', [3, 4]),
        // Only mentioned in a description.
        _dup('C', [5, 6], {DupReason.description}),
      ],
      library,
      const {},
    );
    expect(
      [
        for (final series in found) [for (final manga in series) manga.id],
      ],
      [
        [2, 1],
      ],
    );
  });

  testWidgets('combines what stays ticked', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final client = GraphQLClient(
      link: HttpLink('http://localhost'),
      cache: GraphQLCache(),
    );
    final book = _Book(client);
    final library = [
      _m(1, 'A', 's1'),
      _m(2, 'A', 's2'),
      _m(3, 'B', 's1'),
      _m(4, 'B', 's2'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          graphQlClientProvider.overrideWithValue(client),
          mangaBookRepositoryProvider.overrideWithValue(book),
          libraryMangaListProvider.overrideWith((ref) async => library),
          libraryTrackerNamesProvider.overrideWithValue(const {}),
          libraryDuplicatesProvider(checkDescriptions: false).overrideWith(
            () => _Scan([
              _dup('A', [1, 2]),
              _dup('B', [3, 4]),
            ]),
          ),
        ],
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          builder: FToastBuilder(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LibraryDuplicatesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine all'));
    await tester.pumpAndSettle();
    expect(find.text('Combine (2)'), findsOneWidget);
    await tester.tap(find.byType(CheckboxListTile).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine (1)'));
    await tester.pumpAndSettle();
    expect(book.links.keys, [1, 2]);
    expect(book.links[1]!.group, book.links[2]!.group);
    expect(book.links[1]!.position, 0);
    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  });
}
