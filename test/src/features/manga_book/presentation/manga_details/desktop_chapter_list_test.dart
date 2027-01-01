// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/chapter_list_entry.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/next_update_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/manga_details_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/big_screen_manga_details.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/chapter_list_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/manga_chapter_organizer.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/small_screen_manga_details.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:kuchie/src/utils/theme/brand.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/iphone_duo.dart';

ChapterDto _chapter({
  required int id,
  bool read = false,
  bool bookmarked = false,
  bool downloaded = false,
  String? scanlator = 'Group A',
  int lastPageRead = 0,
  int pageCount = 20,
  String? realUrl,
}) => ChapterDto(
  chapterNumber: id.toDouble(),
  fetchedAt: '0',
  id: id,
  mangaId: 1,
  name: 'Chapter $id',
  pageCount: pageCount,
  realUrl: realUrl,
  scanlator: scanlator,
  sourceOrder: id,
  uploadDate: '0',
  url: '',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: bookmarked,
    isDownloaded: downloaded,
    isRead: read,
    lastPageRead: lastPageRead,
    lastReadAt: read ? '1' : '0',
  ),
);

final _chapters = [
  _chapter(id: 1, read: true),
  // Current chapter: first unread, with reading progress.
  _chapter(id: 2, lastPageRead: 4, realUrl: 'https://example.com/c2'),
  // Downloaded + bookmarked + unknown scanlator.
  _chapter(
    id: 3,
    bookmarked: true,
    downloaded: true,
    scanlator: null,
    lastPageRead: 5,
    pageCount: 30,
    realUrl: 'https://example.com/c3',
  ),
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
    // Reading progress, so the header offers Resume rather than Start.
    'lastReadChapter': {
      'id': 2,
      'user': {
        'isRead': false,
        'lastPageRead': 4,
        'lastReadAt': '1',
        '__typename': 'ChapterUserType',
      },
      '__typename': 'ChapterType',
    },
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
  _Chapters(this.chapters);
  final List<ChapterDto> chapters;
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => chapters;
  @override
  Future<void> refresh([bool onlineFetch = false]) async {}
}

class _RecordingBook extends MangaBookRepository {
  _RecordingBook()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final batches = <ChapterBatch>[];
  final putCalls = <({int id, ChapterChange patch})>[];

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) async =>
      batches.add(batch);

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) async => putCalls.add((id: chapterId, patch: patch));
}

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

class _FakeToast implements Toast {
  String? undoLabel;
  VoidCallback? undo;

  @override
  void showWithAction(
    String msg, {
    required String actionLabel,
    required VoidCallback onAction,
    Duration duration = const Duration(seconds: 5),
    BuildContext? overlayContext,
  }) {
    undoLabel = actionLabel;
    undo = onAction;
  }

  @override
  void show(
    String msg, {
    bool withMicrotask = false,
    bool instantShow = false,
    IconData? icon,
  }) {}

  @override
  void showError(
    String error, {
    bool withMicrotask = false,
    bool instantShow = false,
  }) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Mirrors the desktop shell: the sidebar takes layout width from the page
/// (60 px collapsed, 208 px expanded) without changing the window size class.
class _ShellInset extends StatelessWidget {
  const _ShellInset({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final inset = width >= 1200 ? 208.0 : (width >= 840 ? 60.0 : 0.0);
    return Padding(
      padding: EdgeInsets.only(left: inset),
      child: child,
    );
  }
}

Widget _app(
  SharedPreferences preferences, {
  List<Override> overrides = const [],
  List<ChapterDto>? chapters,
}) {
  final list = chapters ?? _chapters;
  return ProviderScope(
    overrides: [
      ...overrides,
      sharedPreferencesProvider.overrideWithValue(preferences),
      offlineEnabledProvider.overrideWithValue(false),
      mangaWithIdProvider(mangaId: 1).overrideWith(_Manga.new),
      mangaChapterListProvider(mangaId: 1).overrideWith(() => _Chapters(list)),
      mangaChapterListWithFilterProvider(
        mangaId: 1,
      ).overrideWith((ref) => AsyncData(list)),
      mangaChapterListEntriesProvider(mangaId: 1).overrideWith(
        (ref) => AsyncData([for (final c in list) MangaChapterEntry(c)]),
      ),
      firstUnreadInFilteredChapterListProvider(
        mangaId: 1,
      ).overrideWith((ref) => list[list.length > 1 ? 1 : 0]),
      mangaNextUpdateProvider(mangaId: 1).overrideWith((ref) => null),
      // Kuchie's trackers read the keychain, which tests cannot reach.
      trackersProvider.overrideWith((ref) async => const []),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Native desktop draws the back button and title in the shell bar
      // above the page.
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              if (showsMergedTopBar(context)) const DesktopTopBar(),
              const Expanded(
                child: _ShellInset(child: MangaDetailsScreen(mangaId: 1)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void _mockWindowManager() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('window_manager'), (
        call,
      ) async {
        if (call.method == 'isMaximized') return false;
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
  );
}

Future<void> _pumpDesktop(
  WidgetTester tester, {
  Size size = const Size(1400, 980),
  List<Override> overrides = const [],
  List<ChapterDto>? chapters,
  bool glass = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _mockWindowManager();
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    AppleGlassScope(
      available: glass,
      child: _app(preferences, overrides: overrides, chapters: chapters),
    ),
  );
  await tester.pumpAndSettle();
}

bool _oneLineRows(WidgetTester tester) =>
    tester.widget<ChapterListTile>(find.byType(ChapterListTile).first).desktop;

/// A present label can still be ellipsised, so check the laid-out text.
void _expectFullLabel(WidgetTester tester, String label) {
  final finder = find.text(label);
  expect(finder, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  expect(
    paragraph.didExceedMaxLines,
    isFalse,
    reason: '"$label" is ellipsised',
  );
  final painter = TextPainter(
    text: TextSpan(text: label, style: (paragraph.text as TextSpan).style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(tester.element(finder)),
    maxLines: 1,
  )..layout();
  expect(paragraph.size.width, greaterThanOrEqualTo(painter.width));
  painter.dispose();
}

Future<void> _selectRange(WidgetTester tester, String from, String to) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.tap(find.text(from));
  await tester.tap(find.text(to));
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

/// The chapter whose row is the first one wholly in view.
int _topChapter(WidgetTester tester) {
  final rows = [
    for (final element in find.byType(ChapterListTile).evaluate())
      (
        id: (element.widget as ChapterListTile).chapter.id,
        top: (element.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
      ),
  ]..sort((a, b) => a.top.compareTo(b.top));
  // Rows under the bar do not count.
  final bar = kToolbarHeight + tester.view.padding.top;
  return rows.firstWhere((row) => row.top >= bar - 1).id;
}

Future<void> _fold(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Folding and unfolding keep the chapter that was on top', (
    tester,
  ) async {
    const closed = Size(411, 900);
    const open = Size(852, 883);
    await _pumpDesktop(
      tester,
      size: closed,
      chapters: [for (var id = 1; id <= 80; id++) _chapter(id: id)],
    );
    final page = find
        .descendant(
          of: find.byType(SmallScreenMangaDetails),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.drag(page, const Offset(0, -2600));
    await tester.pumpAndSettle();
    final top = _topChapter(tester);
    expect(top, greaterThan(15));

    await _fold(tester, open);
    expect(find.byType(BigScreenMangaDetails), findsOneWidget);
    expect(_topChapter(tester), closeTo(top, 1));

    await _fold(tester, closed);
    expect(find.byType(SmallScreenMangaDetails), findsOneWidget);
    expect(_topChapter(tester), closeTo(top, 1));

    // On its side the phone has two columns of its own.
    await _fold(tester, const Size(900, 411));
    expect(_topChapter(tester), closeTo(top, 1));
    await _fold(tester, closed);
    expect(_topChapter(tester), closeTo(top, 1));
  });

  testWidgets('Folding and turning an iPhone Duo keep the chapter on top and '
      'an open filter sheet', (tester) async {
    addTearDown(tester.view.reset);
    DuoPose.closed.apply(tester);
    await _pumpDesktop(
      tester,
      size: DuoPose.closed.size,
      chapters: [for (var id = 1; id <= 80; id++) _chapter(id: id)],
    );
    await tester.drag(
      find
          .descendant(
            of: find.byType(MangaDetailsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -2600),
    );
    await tester.pumpAndSettle();
    final top = _topChapter(tester);
    expect(top, greaterThan(15));
    for (final pose in DuoPose.trip) {
      pose.apply(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: pose.name);
      expect(_topChapter(tester), closeTo(top, 1), reason: pose.name);
    }

    await tester.tap(find.byIcon(FluentIcons.filter_24_regular).hitTestable());
    await tester.pumpAndSettle();
    for (final pose in [DuoPose.closed, ...DuoPose.trip]) {
      pose.apply(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: pose.name);
      final sheet = find.byType(MangaChapterOrganizer);
      expect(sheet, findsOneWidget, reason: pose.name);
      final texts = find
          .descendant(of: sheet, matching: find.byType(Text))
          .hitTestable();
      expect(texts, findsAtLeastNWidgets(3), reason: pose.name);
      for (final text in texts.evaluate()) {
        final box = text.renderObject! as RenderBox;
        final at = box.localToGlobal(Offset.zero) & box.size;
        expect(at.left, greaterThanOrEqualTo(pose.free.left - .1));
        expect(at.right, lessThanOrEqualTo(pose.free.right + .1));
      }
    }

    // Unfolded with the sheet open, the page's title and buttons are in
    // the top bar again once the sheet is closed.
    DuoPose.open.apply(tester);
    await tester.pumpAndSettle();
    await tester.tapAt(DuoPose.open.free.topLeft + const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(MangaChapterOrganizer), findsNothing);
    expect(
      find.descendant(
        of: find.byType(DesktopTopBar),
        matching: find.text('Test series'),
      ),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Folding under the reader keeps the chapter for the way back', (
    tester,
  ) async {
    await _pumpDesktop(
      tester,
      size: const Size(411, 900),
      chapters: [for (var id = 1; id <= 80; id++) _chapter(id: id)],
    );
    await tester.drag(
      find
          .descendant(
            of: find.byType(SmallScreenMangaDetails),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -2600),
    );
    await tester.pumpAndSettle();
    final top = _topChapter(tester);

    // Any opaque page on top, as the reader is, leaves this one without a size.
    final navigator = Navigator.of(
      tester.element(find.byType(MangaDetailsScreen)),
    );
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('r'))),
    );
    await tester.pumpAndSettle();
    await _fold(tester, const Size(852, 883));
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(BigScreenMangaDetails), findsOneWidget);
    expect(_topChapter(tester), closeTo(top, 1));
  });

  testWidgets('Folding a page that was not scrolled leaves it at the top', (
    tester,
  ) async {
    await _pumpDesktop(
      tester,
      size: const Size(411, 900),
      chapters: [for (var id = 1; id <= 80; id++) _chapter(id: id)],
    );
    await _fold(tester, const Size(852, 883));
    expect(find.text('Chapter 1'), findsOneWidget);
    await _fold(tester, const Size(411, 900));
    final page = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SmallScreenMangaDetails),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(page.position.pixels, 0);
  });

  // A closed iPhone Duo keeps its camera and the status bar in 84 points at
  // the right, from the top down.
  for (final glass in [true, false]) {
    testWidgets('On a closed iPhone Duo only the cover runs under the camera, '
        'glass: $glass', (tester) async {
      const strip = FakeViewPadding(right: 84, bottom: 34);
      tester.view
        ..padding = strip
        ..viewPadding = strip;
      addTearDown(tester.view.reset);
      await _pumpDesktop(
        tester,
        size: const Size(466, 678),
        chapters: [for (var id = 1; id <= 40; id++) _chapter(id: id)],
        glass: glass,
      );

      void expectClear() {
        final parts = find
            .descendant(
              of: find.byType(MangaDetailsScreen),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Text ||
                    widget is Icon ||
                    widget is ButtonStyleButton ||
                    widget is FloatingActionButton,
              ),
            )
            .hitTestable();
        expect(parts, findsAtLeastNWidgets(8));
        for (final element in parts.evaluate()) {
          final box = element.renderObject! as RenderBox;
          final right = box.localToGlobal(box.size.topRight(Offset.zero)).dx;
          expect(
            right,
            lessThanOrEqualTo(466 - 84),
            reason: '${element.widget}',
          );
        }
      }

      expectClear();
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();
      expectClear();
      await tester.longPress(find.byType(ChapterListTile).hitTestable().at(1));
      await tester.pumpAndSettle();
      expectClear();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('Series page follows the window size classes', (tester) async {
    await _pumpDesktop(tester, size: const Size(839, 900));
    expect(find.byType(SmallScreenMangaDetails), findsOneWidget);
    expect(find.byType(BigScreenMangaDetails), findsNothing);
    expect(find.byType(BrandFab), findsOneWidget);

    // The phone body has no bar of its own at this width, so the merged bar
    // carries the page's toolbar: filter and the overflow menu (Migrate).
    final topBar = find.byType(DesktopTopBar);
    expect(topBar, findsOneWidget);
    expect(
      find.descendant(
        of: topBar,
        matching: find.byIcon(FluentIcons.filter_24_regular),
      ),
      findsOneWidget,
    );
    final overflow = find.descendant(
      of: topBar,
      matching: find.byIcon(FluentIcons.more_vertical_24_regular),
    );
    expect(overflow, findsOneWidget);
    await tester.tap(overflow);
    await tester.pumpAndSettle();
    expect(find.text('Migrate'), findsOneWidget);
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();

    // Long-press starts a selection, with its bar below the chapters.
    await tester.scrollUntilVisible(
      find.text('Chapter 2'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(SmallScreenMangaDetails),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // Bring the row fully on screen; the scroll above stops at its edge.
    await tester.ensureVisible(find.text('Chapter 2'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Chapter 2'));
    await tester.pumpAndSettle();
    // The bar below counts and closes; the top bar keeps the page's title
    // and has the tools for picking.
    final bar = find.byType(SelectionActionBar);
    expect(find.descendant(of: bar, matching: find.text('1')), findsOneWidget);
    expect(
      find.descendant(of: topBar, matching: find.byTooltip('Invert selection')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: bar,
        matching: find.byIcon(FluentIcons.select_all_on_24_regular),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.descendant(of: bar, matching: find.text('6')), findsOneWidget);
    // Close the selection so the two-column checks below start clean.
    await tester.tap(find.byTooltip('Clear selection'));
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(find.byTooltip('Invert selection'), findsNothing);

    tester.view.physicalSize = const Size(840, 900);
    await tester.pumpAndSettle();
    expect(find.byType(BigScreenMangaDetails), findsOneWidget);
    expect(find.byType(SmallScreenMangaDetails), findsNothing);
    expect(find.byType(BrandFab), findsNothing);
    // The info column beside the cover is too narrow for both pills, so they
    // move to their own full-width row and keep their labels.
    expect(
      find.byKey(const ValueKey('series-header-stacked-controls')),
      findsOneWidget,
    );
    _expectFullLabel(tester, 'Resume');
    _expectFullLabel(tester, 'In library');

    tester.view.physicalSize = const Size(1199, 900);
    await tester.pumpAndSettle();
    expect(_oneLineRows(tester), isFalse);
    expect(
      find.byKey(const ValueKey('series-header-stacked-controls')),
      findsNothing,
    );
    _expectFullLabel(tester, 'Resume');
    _expectFullLabel(tester, 'In library');

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(_oneLineRows(tester), isTrue);
    expect(
      find.byKey(const ValueKey('series-header-stacked-controls')),
      findsOneWidget,
    );
    _expectFullLabel(tester, 'Resume');
    _expectFullLabel(tester, 'In library');
  });

  testWidgets('Undo after bulk mark read restores once the bar is gone', (
    tester,
  ) async {
    final book = _RecordingBook();
    final toast = _FakeToast();
    await _pumpDesktop(
      tester,
      overrides: [
        mangaBookRepositoryProvider.overrideWith((ref) => book),
        toastProvider.overrideWith((ref) => toast),
        authCredentialsStoreProvider.overrideWith(_Session.new),
      ],
    );
    await _selectRange(tester, 'Chapter 2', 'Chapter 4');
    expect(find.byType(Checkbox), findsWidgets);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('chapterSelectionHeader')),
        matching: find.byTooltip('Mark as read'),
      ),
    );
    await tester.pumpAndSettle();
    // The action cleared the selection, disposing the header whose ref the
    // Undo callback used to capture.
    expect(find.byType(Checkbox), findsNothing);
    expect(book.batches, hasLength(1));
    expect(toast.undo, isNotNull);

    toast.undo!();
    await tester.pumpAndSettle();

    // Each goes back to its own place, those alike in one request.
    final restored = {
      for (final batch in book.batches.skip(1))
        for (final id in batch.ids) id: batch.patch,
    };
    expect(restored.keys, unorderedEquals([2, 3, 4]));
    expect(restored[2]!.isRead, isFalse);
    expect(restored[2]!.lastPageRead, 4);
    expect(restored[3]!.isRead, isFalse);
    expect(restored[3]!.lastPageRead, 5);
    expect(restored[4]!.isRead, isFalse);
    expect(restored[4]!.lastPageRead, 0);
    expect(book.putCalls, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
