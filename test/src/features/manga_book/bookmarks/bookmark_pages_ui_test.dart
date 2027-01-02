// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/chapter_list_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/bookmarks/bookmark_thumbnails.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/bookmarks/bookmarks_sheet.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_bookmark_button.dart';
import 'package:kuchie/src/features/manga_book/widgets/chapter_actions/chapter_bulk_actions.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChapterDto _chapter(
  int id, {
  Set<int> bookmarks = const {},
  bool read = false,
}) => ChapterDto(
  chapterNumber: id.toDouble(),
  fetchedAt: '0',
  id: id,
  mangaId: 7,
  name: 'Chapter $id',
  pageCount: 60,
  sourceOrder: id,
  uploadDate: '0',
  url: '/$id',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: read,
    lastPageRead: 0,
    lastReadAt: '0',
  ),
).withBookmarks(bookmarks);

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

class _Toast extends Fake implements Toast {
  final errors = <String>[];

  @override
  void showError(
    String error, {
    bool withMicrotask = false,
    bool instantShow = false,
  }) => errors.add(error);
}

/// A server whose answers wait until the test lets them through.
class _Server extends MangaBookRepository {
  _Server(Iterable<ChapterDto> chapters)
    : stored = {for (final chapter in chapters) chapter.id: chapter},
      super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final Map<int, ChapterDto> stored;
  final changes = <({Set<int> add, Set<int> remove})>[];
  var answer = Completer<void>()..complete();

  @override
  Future<ChapterDto?> getChapter({required int chapterId}) async =>
      stored[chapterId];

  @override
  Future<List<ChapterDto>?> getStoredChapterList(int mangaId) async => [
    ...stored.values,
  ];

  @override
  Future<Set<int>> changeBookmarks({
    required int chapterId,
    Set<int> add = const {},
    Set<int> remove = const {},
  }) async {
    changes.add((add: add, remove: remove));
    await answer.future;
    final chapter = stored[chapterId]!;
    final now = {...chapter.bookmarks.difference(remove), ...add};
    stored[chapterId] = chapter.withBookmarks(now);
    return now;
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget child, {
  required _Server server,
  _Toast? toast,
  Directory? thumbnails,
  List<Override> overrides = const [],
}) async {
  tester.view
    ..physicalSize = const Size(402, 874)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final folder =
      thumbnails ?? Directory.systemTemp.createTempSync('kuchie-thumbs');
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(preferences),
      authCredentialsStoreProvider.overrideWith(_Session.new),
      offlineActiveProvider.overrideWithValue(false),
      localLibraryActiveProvider.overrideWithValue(false),
      mangaBookRepositoryProvider.overrideWith((ref) => server),
      toastProvider.overrideWith((ref) => toast ?? _Toast()),
      bookmarkThumbnailsProvider.overrideWith(
        (ref) => BookmarkThumbnails(folder: () async => folder),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(
    () => container.read(authCredentialsStoreProvider.future),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  group('the bookmark button', () {
    Widget button(
      ChapterDto chapter,
      ValueListenable<List<int>> shown, {
      VoidCallback? onOpenList,
    }) => Consumer(
      builder: (context, ref, _) => Center(
        child: ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, pages, _) => ReaderBookmarkButton(
            chapter: chapter,
            pages: (shown: pages, all: const []),
            onOpenList: onOpenList ?? () {},
          ),
        ),
      ),
    );

    testWidgets('marks the page on screen at once, several per chapter', (
      tester,
    ) async {
      final chapter = _chapter(1);
      final server = _Server([chapter])..answer = Completer();
      final shown = ValueNotifier([11]);
      final container = await _pump(
        tester,
        button(chapter, shown),
        server: server,
      );
      Set<int> marked() =>
          container.read(chapterProvider(chapterId: 1)).requireValue!.bookmarks;
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Bookmark'));
      await tester.pump();
      // The server has not answered yet.
      expect(find.byTooltip('Remove bookmark'), findsOneWidget);
      expect(marked(), {11});

      shown.value = [43];
      await tester.pump();
      expect(find.byTooltip('Bookmark'), findsOneWidget);
      await tester.tap(find.byTooltip('Bookmark'));
      await tester.pump();
      expect(marked(), {11, 43});

      server.answer.complete();
      await tester.pumpAndSettle();
      expect(server.stored[1]!.bookmarks, {11, 43});

      await tester.tap(find.byTooltip('Remove bookmark'));
      await tester.pumpAndSettle();
      expect(server.stored[1]!.bookmarks, {11});
      expect(server.changes.last.remove, {43});
    });

    testWidgets('marks the first of two pages and clears either', (
      tester,
    ) async {
      final chapter = _chapter(1);
      final server = _Server([chapter]);
      final shown = ValueNotifier([5, 4]);
      await _pump(tester, button(chapter, shown), server: server);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bookmark'));
      await tester.pumpAndSettle();
      expect(server.stored[1]!.bookmarks, {4});
      await tester.tap(find.byTooltip('Remove bookmark'));
      await tester.pumpAndSettle();
      expect(server.stored[1]!.bookmarks, isEmpty);
      expect(server.stored[1]!.user.isBookmarked, isFalse);
    });

    testWidgets('a change the server refuses is taken back', (tester) async {
      final chapter = _chapter(1, bookmarks: {3});
      final server = _Server([chapter])..answer = Completer();
      final toast = _Toast();
      await _pump(
        tester,
        button(chapter, ValueNotifier([11])),
        server: server,
        toast: toast,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bookmark'));
      await tester.pump();
      expect(find.byTooltip('Remove bookmark'), findsOneWidget);
      server.answer.completeError(Exception('refused'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Bookmark'), findsOneWidget);
      expect(toast.errors, hasLength(1));
      expect(server.stored[1]!.bookmarks, {3});
    });

    testWidgets('held down opens the list and marks nothing', (tester) async {
      final chapter = _chapter(1);
      final server = _Server([chapter]);
      var opened = 0;
      await _pump(
        tester,
        button(chapter, ValueNotifier([11]), onOpenList: () => opened++),
        server: server,
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byTooltip('Bookmark'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(server.changes, isEmpty);
    });
  });

  group('the list of bookmarks', () {
    Widget sheet(void Function(ChapterDto, int?) onOpen) => Consumer(
      builder: (context, ref, _) => TextButton(
        onPressed: () =>
            showBookmarksSheet(context, mangaId: 7, onOpen: onOpen),
        child: const Text('Open'),
      ),
    );
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows pages by chapter and opens the one tapped', (
      tester,
    ) async {
      final server = _Server([
        _chapter(1, bookmarks: {43, 11}),
        _chapter(2),
        _chapter(3, bookmarks: {wholeChapter}),
      ]);
      final opened = <(int, int?)>[];
      await _pump(
        tester,
        sheet((chapter, page) => opened.add((chapter.id, page))),
        server: server,
      );
      await open(tester);
      expect(find.text('Bookmarks'), findsOneWidget);
      // The newest chapter first, the pages in order.
      expect(
        tester.getTopLeft(find.text('Chapter 3')).dy,
        lessThan(tester.getTopLeft(find.text('Chapter 1')).dy),
      );
      expect(find.text('Chapter 2'), findsNothing);
      expect(
        tester.getCenter(find.text('Page 12')).dx,
        lessThan(tester.getCenter(find.text('Page 44')).dx),
      );

      await tester.tap(find.text('Page 44'));
      await tester.pumpAndSettle();
      expect(opened, [(1, 43)]);
      expect(find.text('Bookmarks'), findsNothing);

      await open(tester);
      await tester.tap(find.text('Whole chapter'));
      await tester.pumpAndSettle();
      expect(opened.last, (3, null));
    });

    testWidgets('Edit takes bookmarks off, down to the last', (tester) async {
      final server = _Server([
        _chapter(1, bookmarks: {11, 43}),
      ]);
      await _pump(tester, sheet((_, _) => fail('opened')), server: server);
      await open(tester);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page 12'));
      await tester.pumpAndSettle();
      expect(find.text('Page 12'), findsNothing);
      expect(server.stored[1]!.bookmarks, {43});
      expect(find.text('Done'), findsOneWidget);
      await tester.tap(find.text('Page 44'));
      await tester.pumpAndSettle();
      expect(server.stored[1]!.user.isBookmarked, isFalse);
      expect(find.text('No bookmarks yet.'), findsOneWidget);
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('a long series with many bookmarks opens without building '
        'them all', (tester) async {
      final server = _Server([
        for (var id = 1; id <= 3000; id++)
          _chapter(id, bookmarks: {for (var page = 0; page < 30; page++) page}),
      ]);
      await _pump(tester, sheet((_, _) {}), server: server);
      await tester.tap(find.text('Open'));
      final watch = Stopwatch()..start();
      await tester.pumpAndSettle();
      // ignore: avoid_print
      print('90,000 bookmarks opened in ${watch.elapsedMilliseconds} ms');
      expect(find.text('Chapter 3000'), findsOneWidget);
      expect(find.textContaining('Page '), findsAtLeast(3));
      expect(find.textContaining('Page ').evaluate().length, lessThan(60));
    });

    for (final size in const [
      Size(320, 568),
      Size(874, 402),
      Size(1024, 1366),
    ]) {
      testWidgets('fits a screen of $size, also with large text', (
        tester,
      ) async {
        final server = _Server([
          _chapter(1, bookmarks: {wholeChapter, 11, 43, 999}),
        ]);
        await _pump(
          tester,
          MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            child: sheet((_, _) {}),
          ),
          server: server,
        );
        tester.view.physicalSize = size;
        await tester.pump();
        await open(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Page 12'), findsOneWidget);
      });
    }
  });

  group('taking a chapter bookmark off', () {
    Widget toggle(ChapterDto chapter) => Consumer(
      builder: (context, ref, _) => TextButton(
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final go = await bookmarkedPagesMayGo(ref, [chapter]);
          messenger.showSnackBar(SnackBar(content: Text('go $go')));
        },
        child: const Text('Toggle'),
      ),
    );

    testWidgets('asks first when pages go with it', (tester) async {
      final chapter = _chapter(1, bookmarks: {11, 43});
      await _pump(tester, toggle(chapter), server: _Server([chapter]));
      await tester.tap(find.text('Toggle'));
      await tester.pumpAndSettle();
      expect(find.text('Remove bookmarks?'), findsOneWidget);
      expect(find.text('2 bookmarked pages go too.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('go false'), findsOneWidget);
    });

    testWidgets('does not ask without pages', (tester) async {
      final chapter = _chapter(1, bookmarks: {wholeChapter});
      await _pump(tester, toggle(chapter), server: _Server([chapter]));
      await tester.tap(find.text('Toggle'));
      await tester.pumpAndSettle();
      expect(find.text('go true'), findsOneWidget);
    });
  });

  testWidgets('a chapter row names its bookmarked pages on its one line', (
    tester,
  ) async {
    Widget row(List<int> pages) => ChapterRowView(
      title: 'Chapter 7',
      date: '2d',
      scanlator: 'A team with quite a long name',
      lastPageRead: 3,
      isRead: false,
      isBookmarked: true,
      bookmarkedPages: pages,
      isSelected: false,
      onTap: () {},
    );
    await _pump(
      tester,
      Column(
        children: [
          row(const []),
          row(const [11, 43]),
        ],
      ),
      server: _Server(const []),
    );
    expect(find.textContaining('12, 44', findRichText: true), findsOneWidget);
    final rows = find.byType(ChapterRowView);
    expect(tester.getSize(rows.first), tester.getSize(rows.last));
    expect(tester.takeException(), isNull);
  });

  group('the small pictures', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('kuchie-thumbs'));
    tearDown(() => folder.deleteSync(recursive: true));

    test('are found again, and the oldest go beyond the limit', () async {
      for (var i = 0; i < 12; i++) {
        File('${folder.path}/l1-$i.jpg')
          ..writeAsBytesSync([i])
          ..setLastModifiedSync(DateTime(2027, 1, 1, i));
      }
      final pictures = BookmarkThumbnails(folder: () async => folder, most: 10);
      expect(pictures.find('l1-11.jpg'), isNull);
      await pictures.open();
      expect(pictures.find('l1-11.jpg'), isNotNull);
      expect(pictures.find('l1-1.jpg'), isNull);
      expect(folder.listSync(), hasLength(10));
      await pictures.drop(['l1-11.jpg', 'l1-1.jpg']);
      expect(pictures.find('l1-11.jpg'), isNull);
      expect(folder.listSync(), hasLength(9));
    });

    test('go with the bookmark of their chapter, and no other', () async {
      for (final name in ['l1-3', 'l1-44', 'l11-3', 's0a-1-3', 's0a-11-3']) {
        File('${folder.path}/$name.jpg').writeAsBytesSync([1]);
      }
      File('${folder.path}/other.jpg').writeAsBytesSync([1]);
      final pictures = BookmarkThumbnails(folder: () async => folder);
      await pictures.dropChapters({'l1', 's0a-11'});
      expect(
        {for (final file in folder.listSync()) file.uri.pathSegments.last},
        {'l11-3.jpg', 's0a-1-3.jpg', 'other.jpg'},
      );
    });
  });
}
