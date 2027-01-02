// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/chapter_list_entry.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/next_update_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_details_screen.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/theme/brand.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/legacy_account_access.dart';
import '../../../../../helpers/native_toolbars.dart';

GraphQLClient _dummyClient() =>
    GraphQLClient(link: HttpLink('http://localhost:0'), cache: GraphQLCache());

class _RecordingBook extends MangaBookRepository {
  _RecordingBook() : super(_dummyClient());

  final batches = <ChapterBatch>[];
  final putCalls = <({int id, ChapterChange patch})>[];
  final deleted = <List<int>>[];

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) async {
    batches.add(batch);
  }

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) async {
    putCalls.add((id: chapterId, patch: patch));
  }

  @override
  Future<void> deleteChapters(List<int> chapterIds) async {
    deleted.add(chapterIds);
  }
}

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

ChapterDto _chapter({
  required int id,
  bool read = false,
  bool bookmarked = false,
  bool downloaded = false,
}) => ChapterDto(
  chapterNumber: id.toDouble(),
  fetchedAt: '0',
  id: id,
  mangaId: 1,
  name: 'Chapter $id',
  pageCount: 20,
  realUrl: null,
  scanlator: 'Group A',
  sourceOrder: id,
  uploadDate: '0',
  url: '',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: bookmarked,
    isDownloaded: downloaded,
    isRead: read,
    lastPageRead: 0,
    lastReadAt: read ? '1' : '0',
  ),
);

final _chapters = [
  _chapter(id: 1, read: true),
  _chapter(id: 2),
  _chapter(id: 3, bookmarked: true, downloaded: true),
  _chapter(id: 4),
  _chapter(id: 5),
  _chapter(id: 6),
];

final _manga = MangaDto.fromJson({
  '__typename': 'MangaType',
  'id': 1,
  'title': 'Test series',
  'author': 'An author',
  'user': {
    '__typename': 'MangaUserType',
    'bookmarkCount': 0,
    'downloadCount': 0,
    'inLibrary': true,
    'inLibraryAt': '0',
    'unreadCount': 5,
  },
  'chapters': {'totalCount': 6, '__typename': 'ChapterNodeList'},
  'genre': ['Action'],
  'initialized': true,
  'meta': [],
  'sourceId': '0',
  'status': 'ONGOING',
  'categories': {'nodes': [], '__typename': 'CategoryNodeList'},
  'trackRecords': {'nodes': [], '__typename': 'TrackRecordNodeList'},
  'updateStrategy': 'ALWAYS_UPDATE',
  'url': '',
});

class _Manga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => _manga;
  @override
  Future<void> refresh([bool onlineFetch = false]) async {}
}

class _Chapters extends MangaChapterList {
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => _chapters;
  @override
  Future<void> refresh([bool onlineFetch = false]) async {}
}

Future<void> _pumpPhone(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  _RecordingBook? book,
  bool glass = false,
  Size size = const Size(412, 915),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    'showRecommendations': false,
    ...prefs,
  });
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        offlineEnabledProvider.overrideWithValue(false),
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        authCredentialsStoreProvider.overrideWith(_Session.new),
        downloadUpdatesProvider.overrideWith((ref) => const Stream.empty()),
        downloadStatusProvider.overrideWith((ref) async => null),
        if (book != null)
          mangaBookRepositoryProvider.overrideWith((ref) => book),
        mangaWithIdProvider(mangaId: 1).overrideWith(_Manga.new),
        mangaChapterListProvider(mangaId: 1).overrideWith(_Chapters.new),
        mangaChapterListWithFilterProvider(
          mangaId: 1,
        ).overrideWith((ref) => AsyncData(_chapters)),
        mangaChapterListEntriesProvider(mangaId: 1).overrideWith(
          (ref) => AsyncData([for (final c in _chapters) MangaChapterEntry(c)]),
        ),
        firstUnreadInFilteredChapterListProvider(
          mangaId: 1,
        ).overrideWith((ref) => _chapters[1]),
        mangaNextUpdateProvider(mangaId: 1).overrideWith((ref) => null),
      ],
      child: MaterialApp(
        builder: (_, child) => AppleGlassScope(available: glass, child: child!),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: MangaDetailsScreen(mangaId: 1)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _swipe(WidgetTester tester, String label, Offset delta) async {
  await tester.drag(find.text(label), delta);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the bar marks the chapters before one as read from its menu', (
    tester,
  ) async {
    final book = _RecordingBook();
    await _pumpPhone(tester, book: book);
    await tester.longPress(find.text('Chapter 4'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SelectionActionBar),
        matching: find.byTooltip('More'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark previous as read'));
    await tester.pumpAndSettle();
    expect(book.batches.expand((batch) => batch.ids), contains(3));
    expect(book.batches.expand((batch) => batch.ids), isNot(contains(5)));
    expect(find.byType(SelectionActionBar), findsNothing);
  });

  testWidgets('holding a chapter picks it and opens the bar below', (
    tester,
  ) async {
    final toolbars = NativeToolbars(tester);
    await _pumpPhone(tester, glass: true);
    final row = find.text('Chapter 4');
    final before = tester.getTopLeft(row);
    VoidCallback? continueReading() =>
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed;
    expect(continueReading(), isNotNull);

    await tester.longPress(row);
    await tester.pumpAndSettle();
    // One capsule below, the page and its chapters where they were.
    expect(toolbars.idsWith('selection-clear').take(6), [
      'selection-clear',
      'selection-all',
      'selection-read',
      'selection-bookmark',
      'selection-download',
      'selection-more',
    ]);
    expect(toolbars.barWith('selection-clear')['joined'], isTrue);
    expect(toolbars.button('selection-clear')['title'], '1');
    expect(tester.getTopLeft(row), before);
    expect(find.text('Test series'), findsOneWidget);
    // Seen, but it would leave the page in the middle of picking.
    expect(continueReading(), isNull);

    // The bar on top has the tools for picking.
    expect(toolbars.idsWith('chapter-selection-invert'), [
      'chapter-selection-invert',
      'chapter-selection-options',
    ]);
    await toolbars.press('chapter-selection-invert');
    expect(toolbars.button('selection-clear')['title'], '5');
    await toolbars.press('selection-clear');
    expect(toolbars.has('selection-clear'), isFalse);
    expect(toolbars.has('chapter-selection-invert'), isFalse);
    expect(tester.getTopLeft(row), before);
    expect(continueReading(), isNotNull);

    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('the tools pick chapters in the order of the list', (
    tester,
  ) async {
    final chapters = [
      for (var id = 30; id > 0; id--) _chapter(id: id, read: id < 11),
    ];
    final selected = ValueNotifier<Map<int, ChapterDto>>({});
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SizedBox()),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    List<AppleGlassToolbarAction> tools() =>
        chapterSelectionTools(context, chapters: chapters, selected: selected);
    AppleGlassToolbarMenuItem entry(String id) =>
        tools().last.menu.singleWhere((item) => item.id == id);
    void pick(List<int> ids) => selected.value = {
      for (final id in ids) id: chapters.singleWhere((c) => c.id == id),
    };
    Set<int> range(int newest, int oldest) => {
      for (var id = newest; id >= oldest; id--) id,
    };

    // Nothing picked: no place to count from.
    for (final id in ['select-next-10', 'select-below', 'select-in-between']) {
      expect(entry(id).enabled, isFalse, reason: id);
    }
    entry('select-unread').onSelected!();
    expect(selected.value.keys.toSet(), range(30, 11));

    pick([25]);
    entry('select-next-10').onSelected!();
    expect(selected.value.keys.toSet(), range(25, 15));

    pick([4]);
    entry('select-below').onSelected!();
    expect(selected.value.keys.toSet(), range(4, 1));

    // Picked out of order, and three of them.
    pick([12, 20, 17]);
    entry('select-in-between').onSelected!();
    expect(selected.value.keys.toSet(), range(20, 12));

    pick([30, 29]);
    tools().first.onPressed!();
    expect(selected.value.keys.toSet(), range(28, 1));
  });

  testWidgets(
    'swipe right marks an unread chapter read and a read one unread',
    (tester) async {
      final book = _RecordingBook();
      await _pumpPhone(tester, book: book);
      await _swipe(tester, 'Chapter 4', const Offset(200, 0));
      expect(book.batches, hasLength(1));
      expect(book.batches.single.ids, contains(4));
      expect(book.batches.single.patch.isRead, isTrue);

      await _swipe(tester, 'Chapter 1', const Offset(200, 0));
      expect(book.batches, hasLength(2));
      expect(book.batches.last.ids, contains(1));
      expect(book.batches.last.patch.isRead, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a phone on its side shows the chapters beside the series', (
    tester,
  ) async {
    await _pumpPhone(
      tester,
      size: const Size(874, 402),
      prefs: {'floatingStartButton': true},
    );
    final chapter = tester.getTopLeft(find.text('Chapter 1'));
    expect(chapter.dx, greaterThan(437));
    expect(chapter.dy, lessThan(402));
    expect(tester.getTopLeft(find.text('An author')).dx, lessThan(437));
    // It would cover the chapters, so it stays in the page.
    expect(find.byType(BrandFab), findsNothing);
    expect(find.textContaining('Chapter 2'), findsNWidgets(2));

    // The series stays put while the chapters scroll.
    final author = tester.getTopLeft(find.text('An author'));
    await tester.drag(find.text('Chapter 1'), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('An author')), author);
    expect(
      tester.getTopLeft(find.text('Chapter 3')).dy,
      lessThan(chapter.dy + 150),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning the phone in the reader leaves the series page whole', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
    await _pumpPhone(tester, glass: true, size: const Size(402, 874));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF000000)),
      ),
    );
    await tester.pumpAndSettle();

    tester.view
      ..physicalSize = const Size(874, 402) * tester.view.devicePixelRatio
      ..padding = FakeViewPadding(
        left: 62 * tester.view.devicePixelRatio,
        right: 62 * tester.view.devicePixelRatio,
      );
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Chapter 1')).dx, greaterThan(437));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
