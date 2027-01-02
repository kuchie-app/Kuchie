// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/chapter_page_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/recent_chapter_pages.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/reader_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_settings_dialog.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_wrapper.dart';
import 'package:kuchie/src/features/offline/data/offline_download_providers.dart';
import 'package:kuchie/src/features/settings/presentation/incognito/incognito_mode.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_mode_tile/reader_mode_tile.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/features/tracking/domain/tracking_settings_providers.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_test_fixtures.dart';

const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII=';

class _Series extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => testManga();
}

class _NoTrackers extends TrackerRepository {
  _NoTrackers()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  @override
  Future<void> trackProgress(int mangaId) async {}
}

class _TrackingOff extends UpdateProgressAfterReading {
  @override
  bool? build() => false;
}

class _Repo extends Fake implements MangaBookRepository {
  final saves = <({int chapterId, ChapterChange patch})>[];

  /// What the server takes to answer.
  Duration delay = Duration.zero;

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) async {
    saves.add((chapterId: chapterId, patch: patch));
    await Future<void>.delayed(delay);
  }

  List<(int, int?)> get places => [
    for (final save in saves) (save.chapterId, save.patch.lastPageRead),
  ];
}

ChapterDto _chapter(int id) {
  final chapter = testChapter(id: id, name: 'Chapter $id');
  return chapter.copyWith(
    chapterNumber: id.toDouble(),
    sourceOrder: id,
    pageCount: 10,
  );
}

late List<String> _files;

ChapterPagesDto _pages(int id, {int? elsewhere}) => ChapterPagesDto(
  chapter: ChapterPagesChapterDto(id: id, pageCount: 10),
  pages: [for (final file in _files.skip((id - 1) * 10).take(10)) file],
  syncConflict: elsewhere == null
      ? null
      : Fragment$ChapterPagesDto$syncConflict(
          deviceName: 'Kobo',
          remotePage: elsewhere,
        ),
);

Future<void> _steps(WidgetTester tester, [int tenths = 8]) async {
  for (var i = 0; i < tenths; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ReaderScreen)));

ReaderWrapper _reader(WidgetTester tester) =>
    tester.widget<ReaderWrapper>(find.byType(ReaderWrapper));

/// The chapter and page the reader shows.
(int, int) _shown(WidgetTester tester) {
  final reader = _reader(tester);
  return (reader.chapter.id, reader.currentIndex);
}

/// Opens chapter 1 of two with ten pages each, over a page to go back to.
Future<_Repo> _open(
  WidgetTester tester, {
  required ReaderMode mode,
  int? openAt,
  bool openAtEnd = false,
  int? elsewhere,
  Map<String, Object> settings = const {},
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    DBKeys.readerMode.name: mode.index,
    'alwaysShowChapterTransition': false,
    ...settings,
  });
  final prefs = await SharedPreferences.getInstance();
  final repo = _Repo();
  final (first, second) = (_chapter(1), _chapter(2));
  await tester.pumpWidget(
    StillLoaders(
      child: ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          pageTranslationActiveProvider.overrideWithValue(false),
          mangaBookRepositoryProvider.overrideWithValue(repo),
          mangaWithIdProvider(mangaId: 1).overrideWith(_Series.new),
          chapterProvider(chapterId: 1).overrideWithBuild((_, _) => first),
          chapterProvider(chapterId: 2).overrideWithBuild((_, _) => second),
          chapterPagesProvider(
            chapterId: 1,
          ).overrideWith((_) => _pages(1, elsewhere: elsewhere)),
          chapterPagesProvider(chapterId: 2).overrideWith((_) => _pages(2)),
          getNextAndPreviousChaptersProvider(
            mangaId: 1,
            chapterId: 1,
            readerScanlatorGroup: '',
          ).overrideWithValue((first: second, second: null)),
          getNextAndPreviousChaptersProvider(
            mangaId: 1,
            chapterId: 2,
            readerScanlatorGroup: '',
          ).overrideWithValue((first: null, second: first)),
          trackerRepositoryProvider.overrideWithValue(_NoTrackers()),
          updateProgressAfterReadingProvider.overrideWith(_TrackingOff.new),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ReaderScreen(
                    mangaId: 1,
                    chapterId: 1,
                    openAt: openAt,
                    openAtEnd: openAtEnd,
                  ),
                ),
              ),
              child: const Text('Open reader'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open reader'));
  await _steps(tester);
  return repo;
}

Future<void> _goTo(WidgetTester tester, int page) async {
  _reader(tester).onChanged(page);
  await _steps(tester);
}

Future<void> _change(WidgetTester tester, ReaderMode mode) async {
  _container(tester).read(readerModeKeyProvider.notifier).update(mode);
  await _steps(tester);
  expect(_reader(tester).effectiveReaderMode, mode);
}

Future<void> _leave(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(ReaderScreen))).pop();
  await _steps(tester, 12);
  expect(find.byType(ReaderScreen), findsNothing);
}

void main() {
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('kuchie-mode-change-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = base64Decode(_png1x1);
    _files = [
      for (var i = 0; i < 20; i++)
        (File('${dir.path}/$i.png')..writeAsBytesSync(bytes)).uri.toString(),
    ];
  });

  const modes = [
    ReaderMode.webtoon,
    ReaderMode.continuousVertical,
    ReaderMode.continuousHorizontalLTR,
    ReaderMode.continuousHorizontalRTL,
    ReaderMode.singleHorizontalLTR,
    ReaderMode.singleHorizontalRTL,
    ReaderMode.singleVertical,
  ];
  for (final from in modes) {
    testWidgets('${from.name}: another mode stays on the page', (tester) async {
      final repo = await _open(tester, mode: from);
      await _goTo(tester, 6);
      expect(_shown(tester), (1, 6));
      for (final to in [...modes.where((mode) => mode != from), from]) {
        await _change(tester, to);
        expect(_shown(tester), (1, 6), reason: 'in ${to.name}');
      }
      await _steps(tester, 25);
      await _leave(tester);
      expect(repo.places.toSet(), {(1, 6)});
    });
  }

  for (final (from, to) in [
    (ReaderMode.webtoon, ReaderMode.singleHorizontalRTL),
    (ReaderMode.singleHorizontalRTL, ReaderMode.webtoon),
  ]) {
    group('${from.name} to ${to.name}', () {
      /// Reads past the end of chapter 1.
      Future<void> intoNext(WidgetTester tester) async {
        for (final page in [6, 7, 8, 9]) {
          await _goTo(tester, page);
        }
        final drag = from == ReaderMode.webtoon
            ? const Offset(0, -300)
            : const Offset(300, 0);
        for (var i = 0; i < 12 && _shown(tester).$1 == 1; i++) {
          await tester.dragFrom(const Offset(195, 420), drag);
          await _steps(tester, 6);
        }
        expect(_shown(tester).$1, 2);
      }

      testWidgets('stays in the chapter read on into', (tester) async {
        final repo = await _open(tester, mode: from);
        await intoNext(tester);
        await _goTo(tester, 4);
        await _change(tester, to);
        expect(_shown(tester), (2, 4));
        expect(_reader(tester).chapterPages.chapter.id, 2);

        // Chapter 1 is read and stays so; chapter 2 keeps its page.
        await _goTo(tester, 5);
        await _leave(tester);
        expect(repo.places.last, (2, 5));
        expect(
          repo.saves.where((save) => save.chapterId == 1).last.patch.isRead,
          isTrue,
        );
        final recent = ProviderScope.containerOf(
          tester.element(find.text('Open reader')),
        ).read(recentChapterPagesProvider);
        expect(recent.left(1)?.user.isRead, isTrue);
        expect(recent.left(2)?.user.lastPageRead, 5);
      });

      testWidgets('a bookmark opened first does not take it back', (
        tester,
      ) async {
        await _open(tester, mode: from, openAt: 3);
        await _change(tester, to);
        expect(_shown(tester), (1, 3));
        await _goTo(tester, 7);
        await _change(tester, from);
        expect(_shown(tester), (1, 7));
      });

      testWidgets('nor does a chapter opened at its end', (tester) async {
        await _open(tester, mode: from, openAtEnd: true);
        expect(_shown(tester), (1, 9));
        await _goTo(tester, 2);
        await _change(tester, to);
        expect(_shown(tester), (1, 2));
      });

      testWidgets('the page is saved though the mode changes at once', (
        tester,
      ) async {
        final repo = await _open(tester, mode: from);
        _reader(tester).onChanged(5);
        await tester.pump();
        await tester.pump();
        await _change(tester, to);
        expect(_shown(tester), (1, 5));
        await _leave(tester);
        expect(repo.places.toSet(), {(1, 5)});
      });

      testWidgets('opened again it is at the page it was left at', (
        tester,
      ) async {
        await _open(tester, mode: from);
        await _goTo(tester, 6);
        await _steps(tester, 25);
        await _change(tester, to);
        await _leave(tester);
        await tester.tap(find.text('Open reader'));
        await _steps(tester, 4);
        expect(_shown(tester), (1, 6));
      });

      testWidgets('opening and changing the mode saves nothing', (
        tester,
      ) async {
        final repo = await _open(tester, mode: from);
        await _change(tester, to);
        await _steps(tester, 25);
        await _leave(tester);
        expect(repo.saves, isEmpty);
      });

      testWidgets('incognito stays on the page and leaves none behind', (
        tester,
      ) async {
        final repo = await _open(tester, mode: from);
        final container = _container(tester);
        container.read(incognitoModeProvider.notifier).set(true);
        await tester.pump();
        await _goTo(tester, 6);
        await _change(tester, to);
        expect(_shown(tester), (1, 6));
        await _leave(tester);
        expect(repo.saves, isEmpty);
        expect(
          container.read(recentChapterPagesProvider).left(1)?.user.lastPageRead,
          0,
        );
      });

      testWidgets("another device's page is offered once", (tester) async {
        await _open(tester, mode: from, elsewhere: 8);
        final offer = find.textContaining('Kobo');
        expect(offer, findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await _steps(tester);
        expect(offer, findsNothing);
        await _goTo(tester, 4);
        await _change(tester, to);
        expect(offer, findsNothing);
        expect(_shown(tester), (1, 4));
      });

      testWidgets('the chapter stays kept from being cleaned up', (
        tester,
      ) async {
        await _open(tester, mode: from);
        final container = _container(tester);
        expect(container.read(sessionReadChaptersProvider), {1});
        await _change(tester, to);
        expect(container.read(sessionReadChaptersProvider), {1});
        await _leave(tester);
        expect(container.read(sessionReadChaptersProvider), isEmpty);
      });

      testWidgets('Advanced opens after the change and the bars come back', (
        tester,
      ) async {
        await _open(
          tester,
          mode: from,
          settings: {DBKeys.readerOverlay.name: true},
        );
        final container = _container(tester);
        bool bars() => container.read(readerChromeVisibleProvider) ?? false;
        expect(bars(), isTrue);
        await tester.tap(find.byTooltip('Settings').first);
        await _steps(tester);
        expect(bars(), isFalse);

        await _change(tester, to);
        await tester.ensureVisible(find.text('Advanced'));
        await tester.pump();
        await tester.tap(find.text('Advanced'));
        await _steps(tester);
        expect(find.byType(ReaderSettingsDialog), findsOneWidget);
        expect(bars(), isFalse);

        // And once more from inside Advanced itself.
        await _change(tester, from);
        Navigator.of(tester.element(find.byType(ReaderSettingsDialog))).pop();
        await _steps(tester);
        expect(find.byType(ReaderSettingsDialog), findsNothing);
        expect(bars(), isTrue);

        // The short panel closed without Advanced.
        await tester.tap(find.byTooltip('Settings').first);
        await _steps(tester);
        await _change(tester, to);
        expect(bars(), isFalse);
        Navigator.of(tester.element(find.text('Advanced'))).pop();
        await _steps(tester);
        expect(bars(), isTrue);
      });
    });
  }

  testWidgets('two pages side by side to webtoon and back', (tester) async {
    await _open(
      tester,
      mode: ReaderMode.singleHorizontalLTR,
      size: const Size(1200, 800),
      settings: {DBKeys.pageLayout.name: PageLayout.doublePages.index},
    );
    await _goTo(tester, 6);
    final (_, page) = _shown(tester);
    expect(_reader(tester).spreadPageIndexes, contains(page));
    await _change(tester, ReaderMode.webtoon);
    expect(_shown(tester), (1, page));
    await _change(tester, ReaderMode.singleHorizontalLTR);
    expect(_shown(tester), (1, page));
  });
}
