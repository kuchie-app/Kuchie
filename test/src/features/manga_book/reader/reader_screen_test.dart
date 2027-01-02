// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSlider;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/chapter_page_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/recent_chapter_pages.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/reader_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_side_seekbar.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/paged_reader_viewport.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_wrapper.dart';
import 'package:kuchie/src/features/offline/data/offline_database.dart';
import 'package:kuchie/src/features/offline/data/offline_download_providers.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/offline/data/server_reachability.dart';
import 'package:kuchie/src/features/settings/presentation/incognito/incognito_mode.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_keep_screen_on_tile/reader_keep_screen_on_tile.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_orientation/reader_orientation.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_test_fixtures.dart';

const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII=';

class _FakeMangaWithId extends MangaWithId {
  _FakeMangaWithId(this.manga, {this.answer});
  final MangaDto? manga;
  final FutureOr<MangaDto?> Function()? answer;

  @override
  Future<MangaDto?> build({required int mangaId}) async =>
      answer == null ? manga : await answer!();
}

class _RecordingRepo extends Fake implements MangaBookRepository {
  final putChapterCalls = <({int chapterId, ChapterChange patch})>[];
  int saved = 0;
  bool fails = false;

  /// What the server takes to answer.
  Duration delay = const Duration(milliseconds: 50);

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) async {
    putChapterCalls.add((chapterId: chapterId, patch: patch));
    await Future<void>.delayed(delay);
    if (fails) throw StateError('not saved');
    saved++;
  }
}

List<String> _localPages(int count) {
  final dir = Directory.systemTemp.createTempSync('kuchie-reader-screen-');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final bytes = base64Decode(_png1x1);
  return [
    for (var i = 0; i < count; i++)
      (File('${dir.path}/$i.png')..writeAsBytesSync(bytes)).uri.toString(),
  ];
}

MangaDto _manga([ReaderMode mode = ReaderMode.singleHorizontalLTR]) =>
    Fragment$MangaDto(
      id: 1,
      title: 'Test Manga',
      chapters: Fragment$MangaDto$chapters(totalCount: 0),
      genre: const [],
      initialized: true,
      meta: [
        Fragment$MangaDto$meta(
          key: MangaMetaKeys.readerMode.key,
          value: mode.name,
        ),
      ],
      sourceId: '1',
      status: Enum$MangaStatus.ONGOING,
      categories: Fragment$MangaDto$categories(nodes: const []),
      trackRecords: Fragment$MangaDto$trackRecords(nodes: const []),
      updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
      url: '/manga/1',
      user: Fragment$MangaDto$user(
        bookmarkCount: 0,
        downloadCount: 0,
        inLibrary: true,
        inLibraryAt: '0',
        unreadCount: 0,
      ),
    );

ChapterDto _chapter() => Fragment$ChapterDto(
  chapterNumber: 1,
  fetchedAt: '0',
  id: 1,
  mangaId: 1,
  name: 'Chapter 1',
  pageCount: 3,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/chapter/1',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: false,
    lastPageRead: 0,
    lastReadAt: '0',
  ),
);

ChapterDto _partReadChapter() {
  final base = _chapter();
  return base.copyWith(user: base.user.copyWith(lastPageRead: 1));
}

ChapterPagesDto _chapterPages() => ChapterPagesDto(
  chapter: ChapterPagesChapterDto(id: 1, pageCount: 3),
  pages: _localPages(3),
);

// What a source hands back for a paid chapter that is still locked.
ChapterPagesDto _emptyChapterPages() => ChapterPagesDto(
  chapter: ChapterPagesChapterDto(id: 1, pageCount: 0),
  pages: const [],
);

// The reader pushed over a home page, so it has a route to go back to.
Future<void> _openReader(
  WidgetTester tester, {
  required FutureOr<ChapterPagesDto?> Function(Ref ref) chapterPages,
  bool settle = true,
  bool floating = false,
  int floatingChapterCount = 2,
  bool? forceHorizontal,
  ReaderMode mode = ReaderMode.singleHorizontalLTR,
  _RecordingRepo? repo,
  VoidCallback? onChapterList,
  ChapterDto? chapter,
  Future<ChapterDto?>? chapterFetch,
  FutureOr<ChapterDto?> Function()? chapterAnswer,
  FutureOr<MangaDto?> Function()? mangaAnswer,
  bool chapterListLoaded = false,
  bool serverAnswers = false,
  Map<String, Object> settings = const {},
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({
    if (floating) DBKeys.readerOverlay.name: true,
    DBKeys.forceHorizontalSeekbar.name: ?forceHorizontal,
    // The reading mode is app-wide.
    DBKeys.readerMode.name: mode.index,
    ...settings,
  });
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    StillLoaders(
      child: ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          mangaBookRepositoryProvider.overrideWithValue(
            repo ?? _RecordingRepo(),
          ),
          if (serverAnswers) ...[
            viewOfflineNowProvider.overrideWithValue(false),
            serverUnreachableProvider.overrideWithValue(false),
          ],
          if (onChapterList != null)
            mangaChapterListProvider(mangaId: 1).overrideWithBuild((ref, _) {
              onChapterList();
              return [chapter ?? _chapter()];
            }),
          mangaWithIdProvider(mangaId: 1).overrideWith(
            () => _FakeMangaWithId(_manga(mode), answer: mangaAnswer),
          ),
          chapterProvider(chapterId: 1).overrideWithBuild(
            (ref, _) =>
                chapterAnswer?.call() ?? chapterFetch ?? chapter ?? _chapter(),
          ),
          chapterPagesProvider(chapterId: 1).overrideWith(chapterPages),
          if (floating)
            mangaChapterListWithFilterProvider(
              mangaId: 1,
              keepChapterId: 1,
              readerScanlatorGroup: '',
            ).overrideWithValue(
              AsyncData([
                for (var id = floatingChapterCount; id > 1; id--)
                  _chapter().copyWith(id: id, name: 'Chapter $id'),
                _chapter(),
              ]),
            ),
          getNextAndPreviousChaptersProvider(
            mangaId: 1,
            chapterId: 1,
          ).overrideWithValue(null),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) =>
              AppleGlassScope(available: floating, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const ReaderScreen(mangaId: 1, chapterId: 1),
                  ),
                ),
                child: const Text('Open reader'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (chapterListLoaded) {
    // As after the details page: the series' chapter list is already there.
    final container = ProviderScope.containerOf(
      tester.element(find.text('Open reader')),
    );
    container.listen(mangaChapterListProvider(mangaId: 1), (_, _) {});
    await tester.pump();
  }
  await tester.tap(find.text('Open reader'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }
}

Future<void> _goBack(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
  expect(find.byType(ReaderScreen), findsNothing);
  expect(find.text('Open reader'), findsOneWidget);
}

void main() {
  for (final forceHorizontal in <bool?>[null, false]) {
    testWidgets(
      'compact Reader honors horizontal preference $forceHorizontal',
      (tester) async {
        await _openReader(
          tester,
          chapterPages: (_) => _chapterPages(),
          settle: false,
          floating: true,
          forceHorizontal: forceHorizontal,
          mode: ReaderMode.webtoon,
        );
        expect(
          find.byType(CupertinoSlider),
          forceHorizontal == false ? findsNothing : findsOneWidget,
        );
        expect(
          find.byType(ReaderSideSeekBar),
          forceHorizontal == false ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets('floating Reader chapter pill opens and dismisses the picker', (
    tester,
  ) async {
    await _openReader(
      tester,
      chapterPages: (_) => _chapterPages(),
      floating: true,
    );

    final pill = find.widgetWithText(TextButton, 'Chapter 1');
    expect(pill, findsOneWidget);
    expect(find.byTooltip('Bookmark'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.text('1 / 3'), findsNothing);

    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(find.text('Chapter 2'), findsOneWidget);
    final picker = find.ancestor(
      of: find.text('Chapter 2'),
      matching: find.byType(Scrollable),
    );
    expect(tester.getSize(picker).height, lessThan(180));

    await tester.tap(find.text('Chapter 1').last);
    await tester.pumpAndSettle();
    expect(find.text('Chapter 2'), findsNothing);
    expect(find.byType(ReaderScreen), findsOneWidget);
  });

  testWidgets('floating chapter picker fits five rows with larger text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openReader(
      tester,
      chapterPages: (_) => _chapterPages(),
      floating: true,
      floatingChapterCount: 5,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Chapter 1'));
    await tester.pumpAndSettle();

    final firstRow = find.text('Chapter 5');
    final lastRow = find.text('Chapter 1').last;
    expect(firstRow.hitTestable(), findsOneWidget);
    expect(lastRow.hitTestable(), findsOneWidget);
    final picker = find.ancestor(
      of: firstRow,
      matching: find.byType(Scrollable),
    );
    final bounds = tester.getRect(picker);
    expect(bounds.bottom - tester.getBottomRight(lastRow).dy, lessThan(60));
  });

  testWidgets(
    'chapter picker opens near the current chapter and builds nearby rows only',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final watchedChapters = <int>{};

      await tester.pumpWidget(
        StillLoaders(
          child: ProviderScope(
            retry: (_, _) => null,
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              offlineEnabledProvider.overrideWithValue(true),
              offlineChapterStateProvider.overrideWith((ref, chapterId) {
                watchedChapters.add(chapterId);
                return Stream.value(OfflineDeviceState.none);
              }),
              mangaChapterListWithFilterProvider(
                mangaId: 1,
                keepChapterId: 35,
                readerScanlatorGroup: '',
              ).overrideWithValue(
                AsyncData([
                  for (var id = 1; id <= 72; id++)
                    _chapter().copyWith(id: id, name: 'Chapter $id'),
                ]),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => showReaderChapterPicker(
                      context: context,
                      mangaId: 1,
                      currentChapterId: 35,
                      readerScanlatorGroup: '',
                      transVertical: true,
                      floating: true,
                    ),
                    child: const Text('Open chapter picker'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open chapter picker'));
      await tester.pumpAndSettle();

      expect(find.text('Chapter 35').hitTestable(), findsOneWidget);
      // Server chapters download on the server only, so rows no longer watch
      // the device copy; the list still builds only the rows near the
      // current chapter.
      expect(watchedChapters, isEmpty);
      expect(find.text('Chapter 20'), findsNothing);
      expect(find.text('Chapter 55'), findsNothing);

      await tester.drag(find.text('Chapter 35'), const Offset(0, 230));
      await tester.pumpAndSettle();
      expect(find.text('Chapter 32').hitTestable(), findsOneWidget);
      await tester.tapAt(const Offset(10, 750));
      await tester.pumpAndSettle();
      expect(find.text('Chapter 35'), findsNothing);
    },
  );

  testWidgets(
    'chapter picker shows earlier chapters at the end of a long list',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 518,
              width: 286,
              child: ReaderChapterPickerList(
                count: 72,
                currentIndex: 71,
                floating: true,
                itemBuilder: (context, index) =>
                    SizedBox(height: 44, child: Text('Chapter ${index + 1}')),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Chapter 72').hitTestable(), findsOneWidget);
      expect(find.text('Chapter 68').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'flushes debounced progress when the reader unmounts without a pop',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        // The reading mode is app-wide; these readers open paged.
        DBKeys.readerMode.name: ReaderMode.singleHorizontalLTR.index,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = _RecordingRepo();

      await tester.pumpWidget(
        StillLoaders(
          child: ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              mangaBookRepositoryProvider.overrideWithValue(repo),
              mangaWithIdProvider(
                mangaId: 1,
              ).overrideWith(() => _FakeMangaWithId(_manga())),
              chapterProvider(
                chapterId: 1,
              ).overrideWithBuild((ref, _) => _chapter()),
              chapterPagesProvider(
                chapterId: 1,
              ).overrideWith((ref) => _chapterPages()),
              getNextAndPreviousChaptersProvider(
                mangaId: 1,
                chapterId: 1,
              ).overrideWithValue(null),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ReaderScreen(mangaId: 1, chapterId: 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.timedDrag(
        find.byType(PagedReaderViewport),
        const Offset(-320, 0),
        const Duration(milliseconds: 80),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 / 3'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));

      expect(tester.takeException(), isNull);
      // Chapter-skip transitions dispose the reader via pushReplacement, without
      // a PopScope pop — the pending page must be flushed here, not dropped.
      expect(repo.putChapterCalls, hasLength(1));
      expect(repo.putChapterCalls.single.chapterId, 1);
      expect(repo.putChapterCalls.single.patch.lastPageRead, 1);
      // A partial read records position but sends NO read-state — reading
      // forward must never be able to un-read a chapter another client finished.
      expect(repo.putChapterCalls.single.patch.isRead, isNull);
    },
  );

  testWidgets('opening at the end does not mark an unread chapter read', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      // The reading mode is app-wide; these readers open paged.
      DBKeys.readerMode.name: ReaderMode.singleHorizontalLTR.index,
    });
    final prefs = await SharedPreferences.getInstance();
    final repo = _RecordingRepo();

    await tester.pumpWidget(
      StillLoaders(
        child: ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            mangaBookRepositoryProvider.overrideWithValue(repo),
            mangaWithIdProvider(
              mangaId: 1,
            ).overrideWith(() => _FakeMangaWithId(_manga())),
            chapterProvider(
              chapterId: 1,
            ).overrideWithBuild((ref, _) => _partReadChapter()),
            chapterPagesProvider(
              chapterId: 1,
            ).overrideWith((ref) => _chapterPages()),
            getNextAndPreviousChaptersProvider(
              mangaId: 1,
              chapterId: 1,
            ).overrideWithValue(null),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ReaderScreen(mangaId: 1, chapterId: 1, openAtEnd: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Paging back into a chapter opens it on its last page. The on-mount emit
    // must not count as reading — otherwise the chapter is marked read and its
    // resume position wiped just by navigating to it.
    expect(find.text('3 / 3'), findsOneWidget);
    expect(repo.putChapterCalls, isEmpty);
  });

  testWidgets("another device's place is offered though it comes after the "
      'pages', (tester) async {
    await _openReader(
      tester,
      serverAnswers: true,
      chapterPages: (_) => _chapterPages(),
    );
    expect(find.textContaining('Kobo'), findsNothing);

    final recent = ProviderScope.containerOf(
      tester.element(find.byType(ReaderScreen)),
    ).read(recentChapterPagesProvider);
    recent.late[1] = Fragment$ChapterPagesDto$syncConflict(
      deviceName: 'Kobo',
      remotePage: 2,
    );
    recent.arrived.value++;
    await tester.pumpAndSettle();
    expect(find.textContaining('Kobo'), findsOneWidget);
  });

  testWidgets('a chapter with no pages can be backed out of', (tester) async {
    await _openReader(tester, chapterPages: (ref) => _emptyChapterPages());

    // A locked chapter has no pages, so the reader (and the back button in its
    // top bar) is never mounted. The no-pages view must offer its own way out.
    expect(tester.takeException(), isNull);
    expect(find.byType(PagedReaderViewport), findsNothing);
    expect(find.text('No pages found'), findsOneWidget);
    await _goBack(tester);
  });

  testWidgets(
    'page loading shows the loader and back; a failed fetch has back and retry',
    (tester) async {
      final firstFetch = Completer<ChapterPagesDto?>();
      var fetchCount = 0;
      await _openReader(
        tester,
        chapterPages: (ref) {
          fetchCount++;
          return fetchCount == 1 ? firstFetch.future : _chapterPages();
        },
        settle: false,
      );

      expect(fetchCount, 1);
      // The loader and the floating back button while the chapter loads.
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
      // Pages turned one by one don't show the name, so neither does this.
      expect(find.text('Current:'), findsNothing);
      expect(find.byType(PagedReaderViewport), findsNothing);

      firstFetch.completeError(Exception('Chapter is locked'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter is locked'), findsOneWidget);
      // No bar on an error either: only the floating back button.
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);

      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();

      expect(fetchCount, 2);
      expect(find.text('Chapter is locked'), findsNothing);
      expect(find.text('Refresh'), findsNothing);
      expect(find.byType(PagedReaderViewport), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the chapter name shows while the chapter itself loads', (
    tester,
  ) async {
    final chapter = Completer<ChapterDto?>();
    await _openReader(
      tester,
      chapterPages: (_) => _chapterPages(),
      chapterFetch: chapter.future,
      onChapterList: () {},
      chapterListLoaded: true,
      mode: ReaderMode.webtoon,
      settle: false,
    );

    expect(find.text('Current:'), findsOneWidget);
    expect(find.text('Chapter 1'), findsOneWidget);
    chapter.complete(_chapter());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // It stays above the first page.
    expect(find.text('Current:'), findsOneWidget);
  });

  testWidgets('system back leaves the reader while pages are pending', (
    tester,
  ) async {
    final fetch = Completer<ChapterPagesDto?>();
    await _openReader(tester, chapterPages: (_) => fetch.future, settle: false);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ReaderScreen), findsNothing);
    expect(fetch.isCompleted, isFalse);
    fetch.complete(_emptyChapterPages());
    await tester.pumpAndSettle();
    expect(find.text('Open reader'), findsOneWidget);
    expect(find.byType(ReaderScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('the system bars', () {
    /// The last thing the reader asked of the phone's own bars.
    List<String> watchBars(WidgetTester tester) {
      final asked = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            asked.add(call.arguments as String);
          } else if (call.method == 'SystemChrome.setEnabledSystemUIOverlays') {
            asked.add('all');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      return asked;
    }

    testWidgets('come back though the pages arrive while it slides away', (
      tester,
    ) async {
      final asked = watchBars(tester);
      final fetch = Completer<ChapterPagesDto?>();
      await _openReader(
        tester,
        chapterPages: (_) => fetch.future,
        settle: false,
      );
      expect(asked.last, 'SystemUiMode.immersiveSticky');

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(asked.last, 'all');
      fetch.complete(_chapterPages());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      // The case at hand: its controls are built while it leaves.
      expect(find.byType(ReaderChrome), findsOneWidget);
      expect(asked.last, 'all');
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsNothing);
      expect(asked.last, 'all');
    });

    testWidgets('come back when a tapped notification leaves the reader', (
      tester,
    ) async {
      final asked = watchBars(tester);
      await _openReader(tester, chapterPages: (_) => _chapterPages());
      expect(asked.last, 'SystemUiMode.immersiveSticky');

      final reader = tester.element(find.byType(ReaderScreen));
      Navigator.of(reader).removeRoute(ModalRoute.of(reader)!);
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsNothing);
      expect(asked.last, 'all');
    });

    testWidgets('stay hidden from one chapter to the next', (tester) async {
      final asked = watchBars(tester);
      await _openReader(tester, chapterPages: (_) => _chapterPages());

      unawaited(
        Navigator.of(tester.element(find.byType(ReaderScreen))).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => const ReaderScreen(mangaId: 1, chapterId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(asked, isNot(contains('all')));
      expect(asked.last, 'SystemUiMode.immersiveSticky');
    });
  });

  group("the reader's own rotation, brightness, cutout and awake screen", () {
    /// The last thing asked of the phone, by kind.
    Map<String, Object?> watchPhone(WidgetTester tester) {
      final asked = <String, Object?>{};
      final messenger = tester.binding.defaultBinaryMessenger;
      void watch(MethodChannel channel, void Function(MethodCall) heard) {
        messenger.setMockMethodCallHandler(channel, (call) async {
          heard(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }

      watch(SystemChannels.platform, (call) {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          asked['rotation'] = (call.arguments as List).length;
        }
      });
      watch(const MethodChannel('kuchie/display_cutout'), (call) {
        asked['cutout'] = (call.arguments as Map)['enable'];
      });
      watch(
        const MethodChannel('github.com/aaassseee/screen_brightness'),
        (call) => asked['brightness'] = (call.arguments as Map?)?['brightness'],
      );
      const awake =
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';
      const codec = StandardMessageCodec();
      messenger.setMockMessageHandler(awake, (message) async {
        // The one flag in it, whatever the message is wrapped in.
        final bytes = message!.buffer.asUint8List(
          message.offsetInBytes,
          message.lengthInBytes,
        );
        asked['awake'] = bytes.last == 1;
        return codec.encodeMessage(<Object?>[null]);
      });
      addTearDown(() => messenger.setMockMessageHandler(awake, null));
      return asked;
    }

    final settings = {
      DBKeys.readerOrientation.name: ReaderOrientation.lockedLandscape.index,
      DBKeys.keepScreenOn.name: true,
      DBKeys.customBrightness.name: true,
      DBKeys.customBrightnessValue.name: 50,
    };
    const reading = {
      'rotation': 1,
      'cutout': true,
      'brightness': .5,
      'awake': true,
    };

    testWidgets('go on in the next chapter and end with the reader', (
      tester,
    ) async {
      final asked = watchPhone(tester);
      await _openReader(
        tester,
        chapterPages: (_) => _chapterPages(),
        settings: settings,
      );
      expect(asked, reading);

      unawaited(
        Navigator.of(tester.element(find.byType(ReaderScreen))).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => const ReaderScreen(mangaId: 1, chapterId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(asked, reading);

      Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
      await tester.pumpAndSettle();
      expect(asked, {
        'rotation': DeviceOrientation.values.length,
        'cutout': false,
        'brightness': null,
        'awake': false,
      });
    });

    testWidgets('follow a change made while reading', (tester) async {
      final asked = watchPhone(tester);
      await _openReader(
        tester,
        chapterPages: (_) => _chapterPages(),
        settings: {...settings, DBKeys.drawUnderCutout.name: false},
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ReaderScreen)),
      );
      expect(asked['cutout'], isFalse);
      container.read(drawUnderCutoutProvider.notifier).update(true);
      container
          .read(readerOrientationKeyProvider.notifier)
          .update(ReaderOrientation.free);
      await tester.pumpAndSettle();
      expect(asked['cutout'], isTrue);
      container
          .read(readerOrientationKeyProvider.notifier)
          .update(ReaderOrientation.lockedPortrait);
      container.read(keepScreenOnProvider.notifier).update(false);
      await tester.pumpAndSettle();
      expect(asked['rotation'], 1);
      expect(asked['awake'], isFalse);
    });
  });

  testWidgets('back leaves the reader without waiting for page data', (
    tester,
  ) async {
    final fetch = Completer<ChapterPagesDto?>();
    await _openReader(tester, chapterPages: (_) => fetch.future, settle: false);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(fetch.isCompleted, isFalse);
    expect(find.text('Open reader'), findsOneWidget);
  });

  testWidgets('a null page response leaves a way back', (tester) async {
    await _openReader(tester, chapterPages: (_) => null);

    expect(find.text('No pages found'), findsOneWidget);
    await _goBack(tester);
  });

  for (final mode in [ReaderMode.singleHorizontalLTR, ReaderMode.webtoon]) {
    testWidgets('leaving right after a move saves the page before the chapter '
        'list refreshes (${mode.name})', (tester) async {
      final repo = _RecordingRepo();
      final savedAtRefresh = <int>[];
      await _openReader(
        tester,
        chapterPages: (_) => ChapterPagesDto(
          chapter: ChapterPagesChapterDto(id: 1, pageCount: 10),
          pages: _localPages(10),
        ),
        settle: mode != ReaderMode.webtoon,
        mode: mode,
        repo: repo,
        onChapterList: () => savedAtRefresh.add(repo.saved),
        // Re-reading: the page is saved, the chapter stays read.
        chapter: _chapter().copyWith(
          user: _chapter().user.copyWith(isRead: true),
        ),
      );
      final list = ProviderScope.containerOf(
        tester.element(find.byType(ReaderScreen)),
      ).listen(mangaChapterListProvider(mangaId: 1), (_, _) {});
      addTearDown(list.close);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      savedAtRefresh.clear();

      if (mode == ReaderMode.webtoon) {
        await tester.timedDrag(
          find.byType(Scrollable).first,
          const Offset(0, -500),
          const Duration(milliseconds: 80),
        );
      } else {
        await tester.timedDrag(
          find.byType(PagedReaderViewport),
          const Offset(-300, 0),
          const Duration(milliseconds: 80),
        );
      }
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Still inside the two seconds the reader waits before saving.
      expect(repo.putChapterCalls, isEmpty);

      Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ReaderScreen), findsNothing);
      final patch = repo.putChapterCalls.single.patch;
      expect(patch.lastPageRead, inInclusiveRange(1, 8));
      expect(patch.isRead, isNull);
      expect(savedAtRefresh, [1]);
    });
  }

  testWidgets('the series page shows the place at once on a slow server', (
    tester,
  ) async {
    final repo = _RecordingRepo()..delay = const Duration(seconds: 5);
    var refreshed = 0;
    await _openReader(
      tester,
      chapterPages: (_) => ChapterPagesDto(
        chapter: ChapterPagesChapterDto(id: 1, pageCount: 10),
        pages: _localPages(10),
      ),
      repo: repo,
      onChapterList: () => refreshed++,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ReaderScreen)),
    );
    final list = container.listen(
      mangaChapterListProvider(mangaId: 1),
      (_, _) {},
    );
    addTearDown(list.close);
    await tester.pump();
    refreshed = 0;
    await tester.timedDrag(
      find.byType(PagedReaderViewport),
      const Offset(-300, 0),
      const Duration(milliseconds: 80),
    );
    await tester.pumpAndSettle();
    int place() => list.read().value!.single.user.lastPageRead;
    expect(place(), 0);

    Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Nothing is built again while the reader slides away.
    expect(place(), 0);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderScreen), findsNothing);
    expect((place(), repo.saved, refreshed), (1, 0, 0));

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect((repo.saved, refreshed), (1, 1));
  });

  for (final mode in [ReaderMode.singleHorizontalLTR, ReaderMode.webtoon]) {
    for (final pages in [1, 10]) {
      testWidgets('opening a $pages-page chapter and going back leaves it '
          'unread (${mode.name})', (tester) async {
        final repo = _RecordingRepo();
        await _openReader(
          tester,
          chapterPages: (_) => ChapterPagesDto(
            chapter: ChapterPagesChapterDto(id: 1, pageCount: pages),
            pages: _localPages(pages),
          ),
          settle: false,
          mode: mode,
          repo: repo,
        );
        Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(ReaderScreen), findsNothing);
        expect(repo.putChapterCalls, isEmpty);
      });
    }
  }

  group('opened again right after leaving it', () {
    for (final mode in [ReaderMode.singleHorizontalLTR, ReaderMode.webtoon]) {
      /// Reads on from page 1, leaves and opens the chapter again. The server
      /// then answers nothing until [server] is completed.
      Future<({Completer<ChapterDto?> server, _RecordingRepo repo})> reopen(
        WidgetTester tester, {
        bool saveFails = false,
        bool incognito = false,
      }) async {
        final server = Completer<ChapterDto?>();
        final series = Completer<MangaDto?>();
        final repo = _RecordingRepo()..fails = saveFails;
        var opened = false;
        final pages = ChapterPagesDto(
          chapter: ChapterPagesChapterDto(id: 1, pageCount: 10),
          pages: _localPages(10),
        );
        final chapter = _chapter().copyWith(pageCount: 10);
        await _openReader(
          tester,
          chapterPages: (_) => pages,
          settle: false,
          mode: mode,
          repo: repo,
          chapterAnswer: () => opened ? server.future : chapter,
          mangaAnswer: () => opened ? series.future : _manga(mode),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ReaderScreen)),
        );
        container.read(incognitoModeProvider.notifier).set(incognito);
        await tester.pump();
        await tester.timedDrag(
          mode == ReaderMode.webtoon
              ? find.byType(Scrollable).first
              : find.byType(PagedReaderViewport),
          mode == ReaderMode.webtoon
              ? const Offset(0, -500)
              : const Offset(-300, 0),
          const Duration(milliseconds: 80),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(ReaderScreen), findsNothing);

        opened = true;
        container
          ..invalidate(chapterProvider(chapterId: 1))
          ..invalidate(mangaWithIdProvider(mangaId: 1));
        await tester.tap(find.text('Open reader'));
        await tester.pump();
        await tester.pump();
        return (server: server, repo: repo);
      }

      int shownPage(WidgetTester tester) =>
          tester.widget<ReaderWrapper>(find.byType(ReaderWrapper)).currentIndex;

      Future<void> answer(
        WidgetTester tester,
        Completer<ChapterDto?> server,
        int page,
      ) async {
        final chapter = _chapter().copyWith(pageCount: 10);
        server.complete(
          chapter.copyWith(user: chapter.user.copyWith(lastPageRead: page)),
        );
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      testWidgets('it shows its page before the server answers '
          '(${mode.name})', (tester) async {
        final (:server, :repo) = await reopen(tester);
        // At once: the reader, not a loading page.
        expect(find.byType(ReaderWrapper), findsOneWidget);
        final left = repo.putChapterCalls.single.patch.lastPageRead!;
        expect(left, greaterThan(0));
        await tester.pump(const Duration(milliseconds: 600));
        expect(shownPage(tester), left);

        // The server agrees: nothing moves, nothing is saved again.
        await answer(tester, server, left);
        expect(shownPage(tester), left);
        expect(repo.putChapterCalls, hasLength(1));
      });

      testWidgets('another device that read on is followed (${mode.name})', (
        tester,
      ) async {
        final (:server, repo: _) = await reopen(tester);
        await tester.pump(const Duration(milliseconds: 600));
        await answer(tester, server, 7);
        expect(shownPage(tester), 7);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('a place the server never got stays (${mode.name})', (
        tester,
      ) async {
        final (:server, :repo) = await reopen(tester, saveFails: true);
        final left = repo.putChapterCalls.first.patch.lastPageRead!;
        await tester.pump(const Duration(milliseconds: 600));
        await answer(tester, server, 0);
        expect(shownPage(tester), left);
      });

      testWidgets('incognito leaves no place behind (${mode.name})', (
        tester,
      ) async {
        final (server: _, :repo) = await reopen(tester, incognito: true);
        expect(find.byType(ReaderWrapper), findsOneWidget);
        expect(repo.putChapterCalls, isEmpty);
        await tester.pump(const Duration(milliseconds: 600));
        expect(shownPage(tester), 0);
      });
    }

    testWidgets('a page turned meanwhile is not taken back', (tester) async {
      final server = Completer<ChapterDto?>();
      var opened = false;
      final pages = ChapterPagesDto(
        chapter: ChapterPagesChapterDto(id: 1, pageCount: 10),
        pages: _localPages(10),
      );
      await _openReader(
        tester,
        chapterPages: (_) => pages,
        chapterAnswer: () => opened ? server.future : _partReadChapter(),
      );
      Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
      await tester.pumpAndSettle();
      opened = true;
      ProviderScope.containerOf(
        tester.element(find.text('Open reader')),
      ).invalidate(chapterProvider(chapterId: 1));
      await tester.tap(find.text('Open reader'));
      await tester.pumpAndSettle();
      await tester.timedDrag(
        find.byType(PagedReaderViewport),
        const Offset(-300, 0),
        const Duration(milliseconds: 80),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 / 10'), findsOneWidget);
      final chapter = _chapter();
      server.complete(
        chapter.copyWith(user: chapter.user.copyWith(lastPageRead: 8)),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 / 10'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
