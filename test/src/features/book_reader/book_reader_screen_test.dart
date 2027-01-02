import 'dart:async';
import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/book_reader/data/books.dart';
import 'package:kuchie/src/features/book_reader/domain/book_spot.dart';
import 'package:kuchie/src/features/book_reader/presentation/book_reader_screen.dart';
import 'package:kuchie/src/features/book_reader/presentation/reader_gate.dart';
import 'package:kuchie/src/features/book_reader/presentation/widgets/book_web_view.dart';
import 'package:kuchie/src/features/local_collection/data/files/local_document.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/reader_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/brand_page_seekbar.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:kuchie/src/widgets/ios/side_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/iphone_duo.dart';
import '../manga_book/reader/reader_test_fixtures.dart';

/// Too large for a server, so it is a file on this device.
const _chapterId = 0x80000001;

class _MangaWithId extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => testManga();
}

class _Books extends Fake implements Books {
  _Books({this.place, this.percent = 0, this.missing = false});

  final String? place;
  final int percent;
  final bool missing;
  final file = File('pubspec.yaml');
  final saved = <int>[];
  final marks = <BookBookmark>[];
  int opened = 0;

  @override
  Future<OpenBook?> open(int mangaId, int chapterId) async {
    opened++;
    if (missing) return null;
    return (
      seriesId: 's',
      chapterId: 'c',
      title: 'A Book',
      document: LocalDocument(kind: DocumentKind.epub, file: file),
      place: place,
      percent: percent,
      read: false,
    );
  }

  @override
  Future<void> save(OpenBook book, BookSpot spot) async =>
      saved.add(spot.percent);

  @override
  Future<List<BookBookmark>> bookmarks(OpenBook book) async => [...marks];

  @override
  Future<void> addBookmark(OpenBook book, BookBookmark bookmark) async =>
      marks.add(bookmark);

  @override
  Future<void> removeBookmark(OpenBook book, String place) async =>
      marks.removeWhere((mark) => mark.place == place);
}

/// Stands in for the web view, and remembers what it was asked.
class _Page implements BookPage {
  static const text = Key('text');

  late BookMessage _onMessage;
  final calls = <(String, List<Object?>)>[];
  int built = 0;

  Widget build({
    required Key key,
    required Object server,
    required BookMessage onMessage,
  }) {
    built++;
    _onMessage = onMessage;
    return SizedBox.expand(
      key: key,
      child: const SizedBox.expand(key: text),
    );
  }

  @override
  void call(String method, [List<Object?> arguments = const []]) =>
      calls.add((method, arguments));

  void say(String type, [Object? data]) => _onMessage(this, type, data);

  void place(int percent, {String chapter = 'One', String? mark}) =>
      say('place', {
        'place': 'p$percent',
        'percent': percent,
        'chapter': chapter,
        'href': chapter.toLowerCase(),
        'text': 'Words at $percent',
        'mark': mark,
      });

  /// As the engine opens a book: it finds the place, then says it is there.
  void open({int percent = 0, bool rightToLeft = false}) {
    say('ready');
    place(percent);
    say('opened', {
      'contents': [
        {'label': 'One', 'href': 'one'},
        {'label': 'Two', 'href': 'two'},
      ],
      'rightToLeft': rightToLeft,
      'fixed': false,
    });
  }

  List<Object?>? last(String method) =>
      calls.where((call) => call.$1 == method).lastOrNull?.$2;

  int count(String method) => calls.where((call) => call.$1 == method).length;
}

ChapterDto _chapter({required bool book}) =>
    testChapter(id: _chapterId).copyWith(
      meta: [
        if (book)
          Fragment$ChapterDto$meta(key: bookChapterMetaKey, value: 'true'),
      ],
    );

Future<void> _open(
  WidgetTester tester, {
  required _Books books,
  required _Page page,
  bool isBook = true,
  bool floating = false,
  Map<String, Object> settings = const {},
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    DBKeys.readerOverlay.name: true,
    ...settings,
  });
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWithValue(false),
        booksProvider.overrideWithValue(books),
        bookViewBuilderProvider.overrideWithValue(page.build),
        mangaWithIdProvider(mangaId: 1).overrideWith(_MangaWithId.new),
        chapterProvider(
          chapterId: _chapterId,
        ).overrideWithBuild((ref, _) => _chapter(book: isBook)),
        chapterPagesProvider(chapterId: _chapterId).overrideWith((ref) => null),
        getNextAndPreviousChaptersProvider(
          mangaId: 1,
          chapterId: _chapterId,
        ).overrideWithValue(null),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (_, child) => AppleGlassScope(
          available: floating,
          child: SideBarHost(child: child!),
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ReaderGate(
                  pages: ReaderScreen(mangaId: 1, chapterId: _chapterId),
                ),
              ),
            ),
            child: const Text('Open reader'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open reader'));
  await _settle(tester);
}

/// The loading animation never ends, so nothing here waits for stillness.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _close(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(BookReaderScreen))).pop();
  await _settle(tester);
  expect(find.byType(BookReaderScreen), findsNothing);
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('a book opens where it was left, and saves where it is', (
    tester,
  ) async {
    final books = _Books(place: 'p30', percent: 30);
    final page = _Page();
    await _open(tester, books: books, page: page);
    expect(find.byType(ReaderScreen), findsNothing);
    page.open(percent: 30);
    await _settle(tester);

    final request = page.last('open')!.single! as Map;
    expect(request['kind'], 'epub');
    expect(request['place'], 'p30');
    expect(request['percent'], 30);
    expect((request['look'] as Map)['fontSize'], 19);
    expect(find.text('A Book'), findsWidgets);
    expect(find.text('30%'), findsWidgets);
    expect(find.text('100%'), findsWidgets);

    page.place(42);
    await tester.pump();
    expect(find.text('42%'), findsWidgets);
    expect(books.saved, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(books.saved, [42]);

    page.place(50);
    await _close(tester);
    expect(books.saved, [42, 50]);
    expect(books.opened, 1);
  });

  testWidgets('only looking at a book saves nothing', (tester) async {
    final books = _Books(place: 'p30', percent: 30);
    final page = _Page();
    await _open(tester, books: books, page: page);
    page.open(percent: 30);
    await _settle(tester);
    await _close(tester);
    expect(books.saved, isEmpty);
  });

  testWidgets('a file with pages keeps the page reader', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page, isBook: false);
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.byType(BookReaderScreen), findsNothing);
    expect(page.built, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('taps turn pages and show the bars, in the book\'s direction', (
    tester,
  ) async {
    final page = _Page();
    await _open(
      tester,
      books: _Books(),
      page: page,
      settings: {
        DBKeys.readerNavigationLayout.name:
            ReaderNavigationLayout.rightAndLeft.index,
      },
    );
    page.open();
    await _settle(tester);
    page.say('tap', {'x': .95, 'y': .5});
    expect((page.count('next'), page.count('previous')), (1, 0));
    page.say('tap', {'x': .05, 'y': .5});
    expect((page.count('next'), page.count('previous')), (1, 1));
    page.say('tap', {'x': .5, 'y': .5});
    await _settle(tester);
    expect((page.count('next'), page.count('previous')), (1, 1));
    await _close(tester);
  });

  testWidgets('the slider goes to a percent once it rests', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open();
    await _settle(tester);
    await tester.drag(find.byType(BrandPageSeekBar), const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(page.count('goToPercent'), 1);
    expect(page.last('goToPercent')!.single, inInclusiveRange(1, 100));
    await _close(tester);
  });

  testWidgets('a bookmark is set on the page, listed and removed', (
    tester,
  ) async {
    final books = _Books();
    final page = _Page();
    await _open(tester, books: books, page: page);
    page.open();
    page.place(40);
    await _settle(tester);
    await tester.tap(find.byTooltip('Bookmark').last);
    await _settle(tester);
    expect(books.marks.single.place, 'p40');
    expect(books.marks.single.label, 'Words at 40');
    expect(page.last('marks')!.single, ['p40']);
    page.say('mark', 'p40');
    await _settle(tester);
    await tester.tap(find.byTooltip('Remove bookmark').last);
    await _settle(tester);
    expect(books.marks, isEmpty);
    await _close(tester);
  });

  testWidgets('text settings change the open book', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open();
    await _settle(tester);
    await tester.tap(find.byTooltip('Text settings').last);
    await _settle(tester);
    await tester.tap(find.byTooltip('Larger text'));
    await _settle(tester);
    expect((page.last('look')!.single! as Map)['fontSize'], 20);
    await tester.tap(find.bySemanticsLabel('Sepia paper'));
    await tester.tap(find.text('Serif'));
    await tester.tap(find.text('Scroll'));
    await _settle(tester);
    final look = page.last('look')!.single! as Map;
    expect((look['colors'] as Map)['background'], '#f5ecd9');
    expect((look['font'], look['scroll']), ('serif', true));
    expect(page.count('open'), 1, reason: 'the book stays open');
    Navigator.of(tester.element(find.text('Serif'))).pop();
    await _settle(tester);
    await _close(tester);
  });

  testWidgets('the contents open at a chapter', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open();
    await _settle(tester);
    await tester.tap(find.text('One').first);
    await _settle(tester);
    await tester.tap(find.text('Two'));
    await _settle(tester);
    expect(page.last('goTo'), ['two']);
    await _close(tester);
  });

  testWidgets('a page the system closed comes back where it was', (
    tester,
  ) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open();
    page.place(60);
    await _settle(tester);
    page.say('gone');
    await _settle(tester);
    page.open(percent: 60);
    await _settle(tester);
    expect((page.last('open')!.single! as Map)['place'], 'p60');
    expect(page.count('open'), 2);

    // One that never gets to show the book is given up.
    for (var i = 0; i < 4; i++) {
      if (find.text('This book could not be opened').evaluate().isEmpty) {
        page.say('gone');
        await _settle(tester);
      }
    }
    expect(find.text('This book could not be opened'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a book that takes long still has a way out', (tester) async {
    final page = _Page();
    await _open(
      tester,
      books: _Books(),
      page: page,
      settings: {DBKeys.readerOverlay.name: false},
    );
    bool shown() => tester
        .widget<ReaderChromeLayout>(find.byType(ReaderChromeLayout))
        .visibility
        .value;

    // The page can't hear taps yet.
    expect(shown(), isFalse);
    await tester.tapAt(const Offset(195, 420));
    expect(shown(), isTrue);
    await tester.tapAt(const Offset(195, 420));
    expect(shown(), isFalse);

    await tester.pump(const Duration(seconds: 9));
    expect(shown(), isTrue);
    page.open();
    await tester.pump();
    expect(find.text('Taking longer than usual'), findsNothing);
  });

  testWidgets('scrolling on puts the bars away', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open(percent: 30);
    await _settle(tester);
    // The slider says it while it shows.
    final below = find.text('30%');
    expect(below, findsOneWidget);

    page.say('scrolled');
    await _settle(tester);
    expect(
      tester
          .widget<ReaderChromeLayout>(find.byType(ReaderChromeLayout))
          .visibility
          .value,
      isFalse,
    );
    expect(below.hitTestable(), findsNothing);
    expect(below, findsWidgets);
    await _close(tester);
  });

  testWidgets('the status bar hides again when another page has closed', (
    tester,
  ) async {
    final modes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          modes.add(call.arguments);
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
    final page = _Page();
    await _open(
      tester,
      books: _Books(),
      page: page,
      settings: {DBKeys.readerOverlay.name: false},
    );
    page.open();
    await _settle(tester);
    expect(modes.last, 'SystemUiMode.immersiveSticky');

    final navigator = Navigator.of(
      tester.element(find.byType(BookReaderScreen)),
    );
    unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('x'))),
    );
    await _settle(tester);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    navigator.pop();
    await _settle(tester);
    expect(modes.last, 'SystemUiMode.immersiveSticky');
    await _close(tester);
  });

  testWidgets('a damaged book says so, and closes', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page
      ..say('ready')
      ..say('failed', {'old': false, 'message': 'x'});
    await _settle(tester);
    expect(find.text('This book could not be opened'), findsOneWidget);
    expect(find.text('It may be damaged. Import it again.'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a book that is gone says so too', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(missing: true), page: page);
    expect(find.text('This book could not be opened'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('the keyboard turns pages', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open();
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect((page.count('next'), page.count('left')), (1, 1));
    await _close(tester);
  });

  testWidgets('floating bars hold the same buttons', (tester) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page, floating: true);
    page.open();
    await _settle(tester);
    expect(find.byTooltip('Bookmark'), findsWidgets);
    expect(find.byTooltip('Text settings'), findsWidgets);
    expect(find.text('100%'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  for (final glass in [true, false]) {
    testWidgets('on an iPhone Duo nothing of a book is under the camera'
        '${glass ? '' : ', without glass'}', (tester) async {
      final page = _Page();
      await _open(tester, books: _Books(), page: page, floating: glass);
      page.open(percent: 30);
      for (final pose in [DuoPose.closed, ...DuoPose.trip]) {
        pose.apply(tester);
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: '$pose');

        final text = tester.getRect(find.byKey(_Page.text));
        expect(text.left, pose.free.left, reason: '$pose');
        expect(text.right, pose.free.right, reason: '$pose');
        expect(text.top, pose.free.top, reason: '$pose');

        final buttons = find.byWidgetPredicate(
          (widget) => widget is AppleGlassToolbarButton || widget is IconButton,
        );
        expect(buttons, findsAtLeastNWidgets(3), reason: '$pose');
        for (final element in buttons.evaluate()) {
          final rect = tester.getRect(
            find.byElementPredicate((other) => other == element),
          );
          expect(
            (Offset.zero & pose.size).contains(rect.center),
            isTrue,
            reason: '$pose $rect',
          );
        }
      }
      // One book all along: folding doesn't open it again.
      expect(page.count('open'), 1);
      await _close(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('text leaves the camera free when a Duo turns over', (
    tester,
  ) async {
    final page = _Page();
    await _open(tester, books: _Books(), page: page, floating: true);
    page.open();
    DuoPose.closedTurned.apply(tester);
    await _settle(tester);
    expect(tester.getRect(find.byKey(_Page.text)).left, 84);

    const over = FakeViewPadding(right: 84, bottom: 34);
    tester.view
      ..padding = over
      ..viewPadding = over;
    await _settle(tester);
    final text = tester.getRect(find.byKey(_Page.text));
    expect((text.left, text.right), (0, 678 - 84));
    await _close(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('on Android text leaves the camera free when the phone turns '
      'over, and stays still when the system bars come and go', (tester) async {
    debugAndroidOverride = true;
    addTearDown(() => debugAndroidOverride = null);
    final page = _Page();
    await _open(tester, books: _Books(), page: page);
    page.open();

    void turn({required bool cameraLeft, required bool bars}) {
      // The buttons of Android stand across from the camera.
      final safe = FakeViewPadding(
        left: cameraLeft ? 40 : (bars ? 48 : 0),
        right: cameraLeft ? (bars ? 48 : 0) : 40,
      );
      tester.view
        ..physicalSize = const Size(844, 390)
        ..padding = safe
        ..viewPadding = safe
        ..displayFeatures = [
          DisplayFeature(
            bounds: Rect.fromLTWH(cameraLeft ? 0 : 804, 175, 40, 40),
            type: DisplayFeatureType.cutout,
            state: DisplayFeatureState.unknown,
          ),
        ];
    }

    Future<(double, double)> text() async {
      await _settle(tester);
      final rect = tester.getRect(find.byKey(_Page.text));
      return (rect.left, rect.right);
    }

    turn(cameraLeft: true, bars: false);
    expect(await text(), (40, 844));
    turn(cameraLeft: true, bars: true);
    expect(await text(), (40, 844));
    turn(cameraLeft: false, bars: false);
    expect(await text(), (0, 804));
    await _close(tester);
  });
}
