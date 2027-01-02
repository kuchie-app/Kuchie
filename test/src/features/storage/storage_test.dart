import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/offline/data/offline_database.dart';
import 'package:kuchie/src/features/storage/data/app_storage.dart';
import 'package:kuchie/src/features/storage/data/stored_titles.dart';
import 'package:kuchie/src/features/storage/presentation/manage_storage_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:kuchie/src/widgets/shell/nav_tabs_preference.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';
import '../../../helpers/offline_test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('stored on this device', () {
    late Directory workspace;
    late LocalCollectionServices services;

    setUp(() async {
      workspace = await Directory.systemTemp.createTemp('kuchie-storage');
      final sources = MockLocalSources();
      services = fakeLocalCollectionServices(
        Directory(p.join(workspace.path, 'support', 'local-collection')),
        sources: sources,
      );
      when(() => sources.cacheDirectory).thenReturn(
        Directory(p.join(workspace.path, 'support', 'extension-cache')),
      );
    });

    tearDown(() async {
      await services.catalog.close();
      await workspace.delete(recursive: true);
    });

    Future<void> save(String chapter, int bytes) async {
      final client = MockClient(
        (_) async => http.Response.bytes(
          List.filled(bytes, 1),
          200,
          headers: {'content-type': 'image/png'},
        ),
      );
      addTearDown(client.close);
      await services.catalog.saveRemoteChapter(
        seriesId: 'lantern',
        title: 'Lantern',
        chapterId: chapter,
        chapterTitle: chapter,
        pages: [Uri.parse('https://comics.example/page.png')],
        client: client,
        source: const LocalSeriesSource(
          sourceId: 'qa.source',
          mangaId: 'lantern',
          locator: 'https://comics.example/chapters',
          sourceName: 'Comics',
        ),
      );
    }

    test('finished chapters leave out bookmarked ones', () async {
      for (final (chapter, bytes) in [('1', 100), ('2', 200), ('3', 400)]) {
        await save(chapter, bytes);
      }
      await services.catalog.setChapterMarks('lantern', ['1', '2'], read: true);
      await services.catalog.setChapterMarks('lantern', [
        '2',
      ], bookmarked: true);

      final title = (await localStoredTitles(services)).single;
      expect(title.source, 'Comics');
      expect(title.imported, isFalse);
      expect(title.bytes, greaterThanOrEqualTo(700));
      expect(title.savedAt, isNotNull);
      expect([for (final chapter in title.finished) chapter.id], ['1']);
    });

    test('a bookmark set before the download keeps the chapter', () async {
      await save('1', 100);
      await services.catalog.setChapterMarks(
        'lantern',
        ['2'],
        read: true,
        bookmarked: true,
      );
      await save('2', 100);
      final title = (await localStoredTitles(services)).single;
      expect(title.chapters, hasLength(2));
      expect(title.finished, isEmpty);
    });

    test('a removed chapter leaves its reading state behind', () async {
      await save('1', 100);
      await services.catalog.setChapterMarks('lantern', ['1'], read: true);
      await services.catalog.setBookmark('lantern', '1', true);
      await services.catalog.setProgress('lantern', '1', 0);
      final before = await services.catalog.syncChapterStates('lantern');
      expect(before['1']?.readAt, isNotNull);

      await services.catalog.removeChapter('lantern', '1');
      final title = (await services.catalog.list()).single;
      expect((title.inLibrary, title.chapters.length), (true, 0));
      final after = await services.catalog.syncChapterStates('lantern');
      expect(after['1']?.read, isTrue);
      expect(after['1']?.bookmarked, isTrue);
      expect(after['1']?.readAt, before['1']?.readAt);
      final read = (await services.catalog.remoteHistory()).single;
      expect((read.seriesTitle, read.pageCount), ('Lantern', 1));
    });

    test('imported files are told apart from downloads', () async {
      final folder = await Directory(p.join(workspace.path, 'Zine')).create();
      await File(p.join(folder.path, '1.png')).writeAsBytes([1]);
      await services.catalog.importFolder(folder);
      expect((await localStoredTitles(services)).single.imported, isTrue);
    });

    test('every part is counted once', () async {
      await save('1', 1000);
      final support = Directory(p.join(workspace.path, 'support'));
      Future<void> write(String path, int bytes) async {
        final file = File(p.join(workspace.path, path));
        await file.parent.create(recursive: true);
        await file.writeAsBytes(List.filled(bytes, 1));
      }

      await write('support/kuchieCovers/a.img', 10);
      await write('support/extension-cache/b', 20);
      await write('support/offline/7/8/000.png', 30);
      await write('support/offline/catalog.sqlite', 5000);
      await write('support/backups/c.json', 40);
      await write('support/logs/d.log', 50);
      await write('tmp/${readerCachePrefix}x/0.image', 60);
      await write('tmp/kuchie-drawn/book/0001.jpg', 70);
      await write('tmp/someone-else/0.image', 7000);

      final usage = await measureAppStorage(
        services,
        support: support,
        temporary: Directory(p.join(workspace.path, 'tmp')),
      );
      expect(usage.downloads, greaterThanOrEqualTo(1000));
      expect(usage.serverDownloads, 30);
      expect(usage.cache, 10 + 20 + 60 + 70);
      expect(usage.backups, 40);
      expect(usage.other, greaterThanOrEqualTo(5000 + 50));
      final everything = await folderStats([
        support.path,
        p.join(workspace.path, 'tmp', '${readerCachePrefix}x'),
        p.join(workspace.path, 'tmp', 'kuchie-drawn'),
      ]);
      expect(
        usage.total,
        everything.values.fold(0, (sum, folder) => sum + folder.bytes),
      );
    });
  });

  test('chapters a server saved here are grouped by title', () async {
    final db = testOfflineDatabase();
    addTearDown(db.close);
    await db
        .into(db.offlineMangas)
        .insert(
          OfflineMangasCompanion.insert(
            id: const Value(7),
            title: 'Night Ferry',
            updatedAt: DateTime.utc(2026),
            sourceName: const Value('Comics'),
          ),
        );
    for (final (id, read, bookmarked, state) in [
      (1, true, false, OfflineDeviceState.downloaded),
      (2, true, true, OfflineDeviceState.downloaded),
      (3, false, false, OfflineDeviceState.downloaded),
      (4, true, false, OfflineDeviceState.queued),
    ]) {
      await db
          .into(db.offlineChapters)
          .insert(
            OfflineChaptersCompanion.insert(
              id: Value(id),
              mangaId: 7,
              name: '$id',
              chapterIndex: id,
              updatedAt: DateTime.utc(2026),
              isRead: Value(read),
              isBookmarked: Value(bookmarked),
              deviceState: Value(state),
              bytes: const Value(100),
            ),
          );
    }
    final title = (await serverStoredTitles(db)).single;
    expect(
      (title.title, title.source, title.bytes),
      ('Night Ferry', 'Comics', 300),
    );
    expect([for (final chapter in title.finished) chapter.id], ['1']);
  });

  test('page folders an earlier run left are cleared at launch', () async {
    final temporary = await Directory.systemTemp.createTemp('kuchie-launch');
    addTearDown(() => temporary.delete(recursive: true));
    final left = await Directory(
      p.join(temporary.path, '${readerCachePrefix}old'),
    ).create();
    await File(p.join(left.path, '0.image')).writeAsBytes([1]);
    final other = await Directory(p.join(temporary.path, 'other')).create();

    final cleared = discardEarlierReaderFolders(temporary: temporary);
    // Opened by this run after the call: still in use.
    final opened = await Directory(
      p.join(temporary.path, '${readerCachePrefix}new'),
    ).create();
    await cleared;

    expect(left.existsSync(), isFalse);
    expect(opened.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
  });

  test('sizes read as in iOS Settings', () {
    expect(formatStorage(0), '0 B');
    expect(formatStorage(1500), '1.5 KB');
    expect(formatStorage(153780000), '154 MB');
    expect(formatStorage(11880000000), '11.9 GB');
  });

  group('choosing what to remove', () {
    /// [remove] gets the id; what it removed is no longer listed.
    Future<void> pump(
      WidgetTester tester, {
      required Future<void> Function(String id) remove,
      VoidCallback? onLateRemoval,
      int more = 0,
    }) async {
      final removed = <String>{};
      final page = ManageStorageScreen(
        title: 'Downloads',
        warning: 'They can be downloaded again.',
        onLateRemoval: onLateRemoval,
        load: () async => [
          for (final (id, bytes) in [
            ('Small', 1000),
            ('Large', 3000000),
            ('Middle', 2000000),
            for (var i = 0; i < more; i++) ('More $i', 10),
          ])
            if (!removed.contains(id))
              StorageEntry(
                id: id,
                title: id,
                bytes: bytes,
                remove: () async {
                  await remove(id);
                  removed.add(id);
                },
              ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => page)),
              child: const Text('Storage'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Storage'));
      await tester.pumpAndSettle();
    }

    testWidgets('the bar says how much the choice frees', (tester) async {
      final removed = <String>[];
      await pump(tester, remove: (id) async => removed.add(id));
      expect(
        tester.getTopLeft(find.text('Large')).dy,
        lessThan(tester.getTopLeft(find.text('Small')).dy),
      );
      expect(find.byType(SelectionActionBar), findsNothing);

      await tester.tap(find.text('Large'));
      await tester.tap(find.text('Middle'));
      await tester.pumpAndSettle();
      final bar = find.byType(SelectionActionBar);
      expect(
        find.descendant(of: bar, matching: find.text('2')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: bar, matching: find.text('3')),
        findsOneWidget,
      );
      await tester.tap(find.text('Small'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove · 5.0 MB'), findsOneWidget);
      await tester.tap(find.text('5.0 MB'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This frees 5.0 MB.'), findsOneWidget);
      expect(removed, isEmpty);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(removed, unorderedEquals(['Large', 'Middle']));
      expect(find.text('Large'), findsNothing);
      expect(find.text('Small'), findsOneWidget);
      expect(bar, findsNothing);
    });

    testWidgets('a search that finds nothing says so', (tester) async {
      await pump(tester, remove: (_) async {}, more: 10);
      expect(find.text('Large'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Large'), findsNothing);
      expect(find.text('No results found'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Lar');
      await tester.pumpAndSettle();
      expect(find.text('Large'), findsOneWidget);
      expect(find.text('No results found'), findsNothing);
    });

    testWidgets('it is gone at once, and back if removing it failed', (
      tester,
    ) async {
      final files = Completer<void>();
      await pump(tester, remove: (_) => files.future);
      await tester.tap(find.text('Large'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove · 3.0 MB'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Large'), findsNothing);
      expect(find.text('Middle'), findsOneWidget);

      files.completeError(const FileSystemException('Busy'));
      await tester.pumpAndSettle();
      expect(find.text('Large'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });

    testWidgets('leaving the page does not stop the removal', (tester) async {
      final first = Completer<void>();
      final asked = <String>[];
      var late = 0;
      await pump(
        tester,
        remove: (id) {
          asked.add(id);
          return asked.length == 1 ? first.future : Future.value();
        },
        onLateRemoval: () => late++,
      );
      await tester.tap(find.text('Large'));
      await tester.tap(find.text('Middle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5.0 MB'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(asked, hasLength(1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Storage'), findsOneWidget);
      expect(late, 0);

      first.complete();
      await tester.pumpAndSettle();
      expect(asked, unorderedEquals(['Large', 'Middle']));
      expect(late, 1, reason: 'the page before measures again');
    });
  });

  group('Default tab', () {
    Future<ProviderContainer> container([
      Map<String, Object> saved = const {},
    ]) async {
      SharedPreferences.setMockInitialValues(saved);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('starts with Library, then with the tab last used', () async {
      final start = (await container()).read(startTabProvider.notifier);
      expect(start.opening, AppTab.library);
      start.remember(AppTab.history);
      expect(start.opening, AppTab.history);
      start.remember(AppTab.more);
      expect(start.opening, AppTab.more);
      start.set(AppTab.updates);
      expect(start.opening, AppTab.updates);
      start.set(null);
      expect(start.opening, AppTab.more);
    });

    test('a hidden tab gives way to Library', () async {
      final scope = await container({'local.general.defaultTab': 'browse'});
      final start = scope.read(startTabProvider.notifier);
      expect(start.opening, AppTab.browse);
      scope.read(navTabsProvider.notifier).setVisible(AppTab.browse, false);
      expect(start.opening, AppTab.library);
    });
  });
}
