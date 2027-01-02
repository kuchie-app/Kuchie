// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/series_chapters.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/chapter_grid_tile.dart';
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
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:kuchie/src/widgets/panel/panel_rows.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChapterDto _chapter(
  int id, {
  Set<int> bookmarks = const {},
  bool read = false,
  int mangaId = 7,
  double? number,
}) => ChapterDto(
  chapterNumber: number ?? id.toDouble(),
  fetchedAt: '0',
  id: id,
  mangaId: mangaId,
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

  /// The flag alone, as one request for many chapters.
  final flagged = <({List<int> ids, bool on})>[];
  var _open = 0;
  var mostAtOnce = 0;
  var answer = Completer<void>()..complete();

  @override
  Future<ChapterDto?> getChapter({required int chapterId}) async =>
      stored[chapterId];

  @override
  Future<List<ChapterDto>?> getStoredChapterList(int mangaId) async => [
    for (final chapter in stored.values)
      if (chapter.mangaId == mangaId) chapter,
  ];

  @override
  Future<Set<int>> changeBookmarks({
    required int chapterId,
    Set<int> add = const {},
    Set<int> remove = const {},
  }) async {
    changes.add((add: add, remove: remove));
    mostAtOnce = math.max(mostAtOnce, ++_open);
    await answer.future;
    _open--;
    final chapter = stored[chapterId]!;
    final now = {...chapter.bookmarks.difference(remove), ...add};
    stored[chapterId] = chapter.withBookmarks(now);
    return now;
  }

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) async {
    final on = batch.patch.isBookmarked!;
    flagged.add((ids: batch.ids, on: on));
    await answer.future;
    for (final id in batch.ids) {
      final chapter = stored[id]!;
      // The server knows only the flag; the pages are a note beside it.
      stored[id] = chapter.copyWith(
        user: chapter.user.copyWith(isBookmarked: on),
      );
    }
  }

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) => modifyBulkChapters(ChapterBatch(ids: [chapterId], patch: patch));

  @override
  Future<void> deleteBookmarkPages(List<int> chapterIds) async {
    for (final id in chapterIds) {
      stored[id] = stored[id]!.copyWith(meta: stored[id]!.metaWithPages(null));
    }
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

final _switch = find.byType(PanelSwitchRow);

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
    Widget sheet(
      void Function(ChapterDto, int?) onOpen, {
      ChapterDto? reading,
    }) => Consumer(
      builder: (context, ref, _) => TextButton(
        onPressed: () => showBookmarksSheet(
          context,
          mangaId: 7,
          reading: reading,
          onOpen: onOpen,
        ),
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

      // Only a chapter bookmarked itself has the ribbon, and opens.
      await open(tester);
      expect(find.byIcon(FluentIcons.bookmark_24_filled), findsOneWidget);
      await tester.tap(find.text('Chapter 1'));
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      await tester.tap(find.text('Chapter 3'));
      await tester.pumpAndSettle();
      expect(opened.last, (3, null));
    });

    testWidgets('bookmarks the chapter being read and leaves its pages', (
      tester,
    ) async {
      final chapter = _chapter(1, bookmarks: {11, 43});
      final server = _Server([chapter])..answer = Completer();
      await _pump(
        tester,
        sheet((_, _) => fail('opened'), reading: chapter),
        server: server,
      );
      await open(tester);
      final ribbon = find.byIcon(FluentIcons.bookmark_24_filled);
      bool on() => tester.widget<PanelSwitchRow>(_switch).value;
      expect(on(), isFalse);
      expect(ribbon, findsNothing);

      await tester.tap(_switch);
      await tester.pump();
      // Before the server answers.
      expect(on(), isTrue);
      expect(ribbon, findsOneWidget);
      server.answer.complete();
      await tester.pumpAndSettle();
      expect(server.stored[1]!.bookmarks, {wholeChapter, 11, 43});

      await tester.tap(_switch);
      await tester.pumpAndSettle();
      expect(on(), isFalse);
      expect(ribbon, findsNothing);
      expect(server.stored[1]!.bookmarks, {11, 43});
      expect(find.text('Page 12'), findsOneWidget);
    });

    testWidgets('has the switch also while nothing is bookmarked', (
      tester,
    ) async {
      final chapter = _chapter(1);
      final server = _Server([chapter]);
      await _pump(tester, sheet((_, _) {}, reading: chapter), server: server);
      await open(tester);
      expect(find.text('No bookmarks yet.'), findsOneWidget);
      await tester.tap(_switch);
      await tester.pumpAndSettle();
      expect(find.text('No bookmarks yet.'), findsNothing);
      expect(server.stored[1]!.isChapterBookmarked, isTrue);
      await tester.tap(_switch);
      await tester.pumpAndSettle();
      expect(find.text('No bookmarks yet.'), findsOneWidget);
      expect(server.stored[1]!.user.isBookmarked, isFalse);
    });

    testWidgets('the switch goes back when the server refuses', (tester) async {
      final chapter = _chapter(1, bookmarks: {3});
      final server = _Server([chapter])..answer = Completer();
      final toast = _Toast();
      await _pump(
        tester,
        sheet((_, _) {}, reading: chapter),
        server: server,
        toast: toast,
      );
      await open(tester);
      await tester.tap(_switch);
      await tester.pump();
      expect(tester.widget<PanelSwitchRow>(_switch).value, isTrue);
      server.answer.completeError(Exception('refused'));
      await tester.pumpAndSettle();
      expect(tester.widget<PanelSwitchRow>(_switch).value, isFalse);
      expect(toast.errors, hasLength(1));
      expect(find.text('Page 4'), findsOneWidget);
    });

    testWidgets("Edit takes a chapter's own bookmark off alone", (
      tester,
    ) async {
      final server = _Server([
        _chapter(1, bookmarks: {wholeChapter, 11}),
      ]);
      await _pump(tester, sheet((_, _) => fail('opened')), server: server);
      await open(tester);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chapter 1'));
      await tester.pumpAndSettle();
      expect(server.stored[1]!.bookmarks, {11});
      expect(find.text('Page 12'), findsOneWidget);
      expect(find.byIcon(FluentIcons.bookmark_24_filled), findsNothing);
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
            child: sheet(
              (_, _) {},
              reading: _chapter(1, bookmarks: {wholeChapter, 11}),
            ),
          ),
          server: server,
        );
        tester.view.physicalSize = size;
        await tester.pump();
        await open(tester);
        expect(tester.takeException(), isNull);
        expect(_switch, findsOneWidget);
        await tester.dragUntilVisible(
          find.text('Page 12'),
          find.byType(ListView),
          const Offset(0, -80),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('a chapter bookmark from the lists', () {
    Widget action(Future<void> Function(WidgetRef ref) run) => Consumer(
      builder: (context, ref, _) =>
          TextButton(onPressed: () => run(ref), child: const Text('Go')),
    );
    Future<void> go(WidgetTester tester) async {
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      // Nothing is lost, so nothing is asked.
      expect(find.byType(Dialog), findsNothing);
    }

    for (final (name, before, after) in [
      ('on, beside its pages', {11, 43}, {wholeChapter, 11, 43}),
      ('off, and its pages stay', {wholeChapter, 11, 43}, {11, 43}),
      ('on alone', <int>{}, {wholeChapter}),
      ('off alone', {wholeChapter}, <int>{}),
    ]) {
      testWidgets('goes $name', (tester) async {
        final chapter = _chapter(1, bookmarks: before);
        final server = _Server([chapter]);
        await _pump(
          tester,
          action((ref) => toggleChapterBookmark(ref, chapter)),
          server: server,
        );
        await go(tester);
        expect(server.stored[1]!.bookmarks, after);
      });
    }

    testWidgets('of a large selection takes one request, and one more for '
        'each chapter with pages', (tester) async {
      final chapters = [
        for (var id = 1; id <= 3000; id++)
          _chapter(
            id,
            bookmarks: switch (id % 100) {
              0 => {4, 9},
              1 => {wholeChapter, 7},
              2 => {wholeChapter},
              _ => const {},
            },
          ),
      ];
      final server = _Server(chapters);
      late bool on;
      await _pump(
        tester,
        action(
          (ref) => setChaptersBookmark(
            ref: ref,
            chapters: [for (final c in chapters) server.stored[c.id]!],
            isBookmarked: on,
            refresh: (_) async {},
          ),
        ),
        server: server,
      );
      on = true;
      await go(tester);
      expect(server.stored.values.every((c) => c.isChapterBookmarked), isTrue);
      expect(server.stored[100]!.bookmarks, {wholeChapter, 4, 9});
      expect(server.flagged.single.ids, hasLength(2940));
      // Those that had both already stay as they are.
      expect(server.changes, hasLength(30));

      on = false;
      await go(tester);
      expect(server.stored[100]!.bookmarks, {4, 9});
      expect(server.stored[101]!.bookmarks, {7});
      expect(server.stored[102]!.user.isBookmarked, isFalse);
      expect(server.stored[3]!.user.isBookmarked, isFalse);
      expect(server.flagged, hasLength(2));
      expect(server.mostAtOnce, 1);
    });
  });

  testWidgets('in a combined series the bookmark of any source counts, and '
      'goes from all of them', (tester) async {
    SourceMember member(int mangaId) => SourceMember(
      mangaId: mangaId,
      title: 'Series $mangaId',
      sourceName: 'Source $mangaId',
      language: 'en',
      inAll: true,
    );
    final group = SourceGroup(id: 'g', members: [member(7), member(8)]);
    final server = _Server([
      _chapter(1, bookmarks: {4}),
      _chapter(2),
      _chapter(11, mangaId: 8, number: 1, bookmarks: {wholeChapter, 9}),
      _chapter(12, mangaId: 8, number: 2),
    ]);
    late List<ChapterDto> rows;
    late WidgetRef ref;
    await _pump(
      tester,
      Consumer(
        builder: (context, r, _) {
          ref = r;
          rows =
              r
                  .watch(seriesChaptersProvider(chapterListOf(7)))
                  .chapters
                  .value ??
              const [];
          final reading = rows.where((row) => row.id == 1).firstOrNull;
          return Text(
            reading == null || !watchChapterBookmarked(r, reading)
                ? 'off'
                : 'on',
          );
        },
      ),
      server: server,
      overrides: [
        sourceGroupProvider.overrideWith(
          (ref, mangaId) => mangaId == 7 || mangaId == 8 ? group : null,
        ),
      ],
    );
    await tester.pumpAndSettle();
    List<bool> ribbons() => [for (final row in rows) row.isChapterBookmarked];
    expect([for (final row in rows) row.id], [1, 2]);
    expect(ribbons(), [true, false]);
    expect(find.text('on'), findsOneWidget);

    Future<void> set(bool on) async {
      unawaited(
        setChaptersBookmark(
          ref: ref,
          chapters: rows,
          isBookmarked: on,
          refresh: (_) async {},
        ),
      );
      await tester.pumpAndSettle();
    }

    await set(false);
    expect(ribbons(), [false, false]);
    expect(find.text('off'), findsOneWidget);
    expect(server.stored[1]!.bookmarks, {4});
    expect(server.stored[11]!.bookmarks, {9});

    // Set again it goes on the rows shown, each with its own pages.
    await set(true);
    expect(ribbons(), [true, true]);
    expect(server.stored[1]!.bookmarks, {wholeChapter, 4});
    expect(server.stored[2]!.bookmarks, {wholeChapter});
    expect(server.stored[11]!.bookmarks, {9});
    expect(server.stored[12]!.bookmarks, isEmpty);
  });

  testWidgets('the toolbar button bookmarks the chapter, not the page', (
    tester,
  ) async {
    final chapter = _chapter(1, bookmarks: {11});
    final server = _Server([chapter]);
    await _pump(
      tester,
      Consumer(
        builder: (context, ref, _) => Center(
          child: AppleGlassToolbar(
            actions: [
              watchChapterBookmarkAction(context, ref, chapter: chapter),
            ],
          ),
        ),
      ),
      server: server,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bookmark this chapter'));
    await tester.pumpAndSettle();
    expect(server.stored[1]!.bookmarks, {wholeChapter, 11});
    await tester.tap(find.byTooltip('Remove bookmark, Chapter 1'));
    await tester.pumpAndSettle();
    expect(server.stored[1]!.bookmarks, {11});
  });

  testWidgets('only a chapter bookmarked itself has the ribbon by its name', (
    tester,
  ) async {
    Widget row(ChapterDto chapter) => ChapterRowView(
      title: chapter.name,
      date: '2d',
      lastPageRead: 0,
      isRead: false,
      isBookmarked: chapter.isChapterBookmarked,
      bookmarkedPages: chapter.bookmarkedPages,
      isSelected: false,
      onTap: () {},
    );
    Widget tile(ChapterDto chapter) => SizedBox.square(
      dimension: 60,
      child: ChapterGridTileView(
        label: '${chapter.id}',
        tooltip: chapter.name,
        isRead: false,
        isBookmarked: chapter.isChapterBookmarked,
        pagesBookmarked: chapter.onlyPagesBookmarked,
        isDownloaded: false,
        lastPageRead: 0,
        isSelected: false,
        onTap: () {},
        onLongPress: () {},
      ),
    );
    final pages = _chapter(1, bookmarks: {0, 25});
    final own = _chapter(2, bookmarks: {wholeChapter});
    final both = _chapter(3, bookmarks: {wholeChapter, 25});
    await _pump(
      tester,
      Column(
        children: [
          for (final chapter in [pages, own, both]) row(chapter),
          for (final chapter in [pages, own, both]) tile(chapter),
        ],
      ),
      server: _Server(const []),
    );
    Finder ribbon(int id) => find.descendant(
      of: find.ancestor(
        of: find.text('Chapter $id'),
        matching: find.byType(Row),
      ),
      matching: find.byIcon(FluentIcons.bookmark_24_filled),
    );
    expect(ribbon(1), findsNothing);
    expect(ribbon(2), findsOneWidget);
    expect(ribbon(3), findsOneWidget);
    // The line below says the same as before.
    expect(find.textContaining('1, 26', findRichText: true), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);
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
  });
}
