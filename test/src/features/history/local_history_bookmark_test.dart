// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/history/presentation/widgets/history_row_menu.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_download_queue.dart';
import 'package:kuchie/src/features/local_collection/data/local_history_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';

class _Catalog extends MockLocalCatalog {
  Set<int> marks = {4};

  @override
  Future<Map<(String, String), LocalChapterMarks>> marksOf(
    Iterable<(String, String)> chapters,
  ) async => {
    for (final chapter in chapters)
      chapter: (
        read: false,
        bookmarked: marks.isNotEmpty,
        pages: encodeBookmarks(marks),
      ),
  };

  @override
  Future<void> setChapterMarks(
    String seriesId,
    Iterable<String> chapterIds, {
    bool? read,
    bool? bookmarked,
  }) async => marks = withWholeChapter(marks, bookmarked!);
}

/// A chapter read online is bookmarked and freed from History in Local mode,
/// without touching its bookmarked pages.
void main() {
  testWidgets('the History menu of Local mode knows the chapter bookmark', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final root = Directory.systemTemp.createTempSync('kuchie-history-mark');
    addTearDown(() => root.deleteSync(recursive: true));
    final index = await tester.runAsync(() async {
      final services = fakeLocalCollectionServices(root);
      await services.catalog.recordRemoteRead(
        series: LocalSeries(id: 's', title: 'Series', chapters: const []),
        chapterId: 'c',
        chapterTitle: 'Chapter 1',
        progress: 4,
      );
      final index = await readLocalHistoryIndex(
        services,
        LocalChapterRegistry(),
      );
      await services.catalog.close();
      return index;
    });
    final catalog = _Catalog();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        localLibraryActiveProvider.overrideWithValue(true),
        localHistoryIndexProvider.overrideWith((ref) async => index!),
        ...localCollectionOverrides(
          LocalCollectionServices.custom(
            catalog: catalog,
            sources: MockLocalSources(),
            downloads: LocalDownloadQueue(catalog, File('${root.path}/d.json')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(localHistoryIndexProvider, (_, _) {});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => unawaited(
                  showHistoryActionsSheet(
                    context: context,
                    ref: ref,
                    item: ref
                        .read(localHistoryIndexProvider)
                        .requireValue
                        .items
                        .single,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> tap(String text) async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    // Only a page is bookmarked, so the chapter can still be.
    await tap('Bookmark');
    expect(catalog.marks, {wholeChapter, 4});
    await tap('Remove bookmark');
    expect(catalog.marks, {4});
  });
}
