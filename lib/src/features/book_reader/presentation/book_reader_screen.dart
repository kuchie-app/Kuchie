// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_android_volume_keydown/flutter_android_volume_keydown.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/db_keys.dart';
import '../../../constants/enum.dart';
import '../../../routes/reader_swipe_back_route.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../utils/platform/platform_runtime.dart';
import '../../../widgets/emoticons.dart';
import '../../../widgets/in_app_web_view.dart';
import '../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../widgets/kuchie_character_motion.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../local_collection/data/files/local_document.dart';
import '../../local_collection/data/local_manga_book_repository.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../manga_book/domain/manga/manga_model.dart';
import '../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../manga_book/presentation/reader/utils/reader_mode_kind.dart';
import '../../manga_book/presentation/reader/utils/reader_window.dart';
import '../../manga_book/presentation/reader/utils/tap_zones.dart';
import '../../manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import '../../manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import '../../manga_book/presentation/reader/widgets/chrome/reader_top_bar.dart';
import '../../manga_book/presentation/reader/widgets/reader_page_loader.dart';
import '../../settings/presentation/incognito/incognito_mode.dart';
import '../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../settings/presentation/reader/widgets/reader_initial_overlay_tile/reader_initial_overlay_tile.dart';
import '../../settings/presentation/reader/widgets/reader_paged_prefs/reader_paged_prefs.dart';
import '../../settings/presentation/reader/widgets/reader_swipe_toggle_tile/reader_swipe_chapter_toggle_tile.dart';
import '../../settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import '../../settings/presentation/reader/widgets/reader_volume_tap_invert_tile/reader_volume_tap_invert_tile.dart';
import '../../settings/presentation/reader/widgets/reader_volume_tap_tile/reader_volume_tap_tile.dart';
import '../../sync/controller/server_mode.dart';
import '../../tracking/domain/track_progress_gate.dart';
import '../data/book_server.dart';
import '../data/books.dart';
import '../domain/book_look.dart';
import '../domain/book_progress.dart';
import '../domain/book_spot.dart';
import 'book_look_providers.dart';
import 'book_search.dart';
import 'widgets/book_look_sheet.dart';
import 'widgets/book_places_sheet.dart';
import 'widgets/book_search_sheet.dart';
import 'widgets/book_web_view.dart';

/// Reads a book kept on this device: the text reader beside the page reader
/// for comics, with the same bars, taps and settings.
class BookReaderScreen extends HookConsumerWidget {
  const BookReaderScreen({
    super.key,
    required this.mangaId,
    required this.chapterId,
  });

  final int mangaId;
  final int chapterId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final container = ProviderScope.containerOf(context, listen: false);
    final series = ref
        .watch(mangaWithIdProvider(mangaId: mangaId))
        .value
        ?.withEdits();
    useReadingTime(
      context,
      ref,
      mangaId: mangaId,
      title: series?.title,
      cover: series?.thumbnailUrl,
    );
    useReaderWindow(ref, loaded: true);
    // Read once: what is saved while reading must not open the book again.
    final opening = useMemoized(
      () => ref.read(booksProvider).open(mangaId, chapterId),
      [mangaId, chapterId],
    );
    final opened = useFuture(opening);
    final saveOnExit = useRef<Future<void> Function()?>(null);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) return;
        showSystemBars();
        try {
          await saveOnExit.value?.call();
        } finally {
          refreshAfterReading(
            container,
            chapterId: chapterId,
            mangaIds: [mangaId],
          );
        }
      },
      child: switch (opened) {
        AsyncSnapshot(:final data?) => _BookReader(
          key: ValueKey(chapterId),
          mangaId: mangaId,
          chapterId: chapterId,
          book: data,
          saveOnExit: saveOnExit,
        ),
        AsyncSnapshot(connectionState: ConnectionState.done) =>
          const _BookFailed(outdated: false),
        _ => ColoredBox(color: watchBookLook(context, ref).paper.background),
      },
    );
  }
}

class _BookReader extends ConsumerStatefulWidget {
  const _BookReader({
    super.key,
    required this.mangaId,
    required this.chapterId,
    required this.book,
    required this.saveOnExit,
  });

  final int mangaId;
  final int chapterId;
  final OpenBook book;
  final ObjectRef<Future<void> Function()?> saveOnExit;

  @override
  ConsumerState<_BookReader> createState() => _BookReaderState();
}

class _BookReaderState extends ConsumerState<_BookReader> {
  late final ProviderContainer _container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  late final Books _books = ref.read(booksProvider);
  late final BookServer _server = BookServer(
    document: widget.book.document,
    loadAsset: (name) async =>
        (await rootBundle.load('assets/book/$name')).buffer.asUint8List(),
  );
  late final BookProgress _progress = BookProgress(
    save: _save,
    isPrivate: () => _container.read(incognitoModeProvider),
    read: widget.book.read,
  );
  late final AppLifecycleListener _lifecycle;
  late final VoidCallback _serverModeReleased;

  late final _visible = ValueNotifier(
    ref.read(readerInitialOverlayProvider).ifNull(),
  );
  late final _spot = ValueNotifier(
    BookSpot(place: widget.book.place ?? '', percent: widget.book.percent),
  );
  final _bookmarks = ValueNotifier<List<BookBookmark>>(const []);
  final _search = BookSearch();
  final _keys = FocusNode(debugLabel: 'book');

  BookPage? _page;
  BookLook? _look;
  List<BookChapter> _contents = const [];
  bool _rightToLeft = false;
  bool _fixed = false;
  bool _opened = false;
  bool _canGoBack = false;

  /// Set when the book did not open; true when the system's web view is too
  /// old for it.
  bool? _failed;

  /// Counts web views: the system may close one, and the book goes on in the
  /// next.
  int _view = 0;

  /// Web views closed in a row before they showed the book.
  int _lost = 0;

  /// Pages turned, for the flash of an e-ink screen.
  int _turns = 0;
  bool _finished = false;

  Timer? _seeking;
  StreamSubscription<HardwareButton>? _volumeKeys;

  (Size, bool)? _insetsFor;
  EdgeInsets _insets = EdgeInsets.zero;

  @override
  void initState() {
    super.initState();
    widget.saveOnExit.value = _progress.close;
    LocalReaderSession.opened();
    // The book is only here: nothing to sync, and a server that comes or
    // goes does not close it.
    _serverModeReleased = ref
        .read(serverModeProvider.notifier)
        .readerOpened(syncs: false);
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(_progress.flush()),
    );
    unawaited(_loadBookmarks());
  }

  @override
  void dispose() {
    // Not every way out is a pop.
    unawaited(_progress.close());
    LocalReaderSession.closed();
    _serverModeReleased();
    _lifecycle.dispose();
    _seeking?.cancel();
    unawaited(_volumeKeys?.cancel());
    _visible.dispose();
    _spot.dispose();
    _bookmarks.dispose();
    _search.dispose();
    _keys.dispose();
    super.dispose();
  }

  Future<void> _save(BookSpot spot) async {
    await _books.save(widget.book, spot);
    if (!spot.finished || widget.book.read || _finished) return;
    _finished = true;
    unawaited(
      maybeTrackProgressOnReadFetch(
        _container.read,
        mangaId: widget.mangaId,
        isRead: true,
        manual: false,
      ).catchError((Object error) => debugPrint('$error')),
    );
  }

  // --- What the page says ---------------------------------------------------

  void _heard(BookPage page, String type, Object? data) {
    switch (type) {
      case 'ready':
        _page = page;
        final spot = _spot.value;
        page.call('open', [
          {
            'kind': widget.book.document.kind == DocumentKind.mobi
                ? 'mobi'
                : 'epub',
            'size': widget.book.document.file.lengthSync(),
            'place': spot.place.isEmpty ? null : spot.place,
            'percent': spot.percent,
            'look': _look!.toJson(),
          },
        ]);
      case 'opened':
        final json = data is Map ? data : const <String, Object?>{};
        setState(() {
          _opened = true;
          _lost = 0;
          _contents = bookChaptersFrom(json['contents']);
          _rightToLeft = json['rightToLeft'] == true;
          _fixed = json['fixed'] == true;
        });
        _progress.visit(_spot.value);
        _sendBookmarks();
      case 'place':
        if (data is Map) _arrived(BookSpot.fromJson(data));
      case 'mark':
        _spot.value = _spot.value.copyWith(mark: () => data as String?);
      case 'tap':
        if (data case {'x': final num x, 'y': final num y}) {
          _tapped(Offset(x.toDouble(), y.toDouble()));
        }
      case 'scrolled':
        // As in a long strip, scrolling on puts the bars away.
        _visible.value = false;
      case 'link':
        if (data is String) _openLink(data);
      case 'history':
        if (_canGoBack != (data == true)) {
          setState(() => _canGoBack = data == true);
        }
      case 'found':
        _search.found(data);
      case 'searched':
        _search.done(data);
      case 'failed':
        if (_opened) return;
        setState(() => _failed = data is Map && data['old'] == true);
      case 'gone':
        _search.stopped();
        // A book the device can't hold would open and close for ever.
        if (!_opened && ++_lost > 2) {
          setState(() => _failed = false);
          return;
        }
        setState(() {
          _page = null;
          _opened = false;
          _canGoBack = false;
          _view++;
        });
    }
  }

  void _arrived(BookSpot spot) {
    final turned = _opened && spot.place != _spot.value.place;
    // A finger still on the slider knows better where it wants to go.
    _spot.value = (_seeking?.isActive ?? false)
        ? spot.copyWith(percent: _spot.value.percent)
        : spot;
    // While it opens, the page only finds where it was left.
    if (!_opened) return;
    _progress.visit(spot);
    if (!turned) return;
    setState(() => _turns++);
  }

  void _openLink(String href) {
    final uri = Uri.tryParse(href);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) return;
    unawaited(openInAppWebView(context, href, toast: ref.read(toastProvider)));
  }

  // --- Moving through it ----------------------------------------------------

  void _ask(String method, [List<Object?> arguments = const []]) =>
      _page?.call(method, arguments);

  ReaderMode get _mode => _look!.scroll && !_fixed
      ? ReaderMode.webtoon
      : _rightToLeft
      ? ReaderMode.singleHorizontalRTL
      : ReaderMode.singleHorizontalLTR;

  void _turn({required bool forward}) {
    if (!_opened) return;
    if (forward && _spot.value.percent >= bookProgressEnd && _openNextFile()) {
      return;
    }
    _page?.call(forward ? 'next' : 'previous');
  }

  /// The next volume, when a series has more than one file.
  bool _openNextFile() {
    final goesOn =
        ref.read(swipeChapterToggleProvider) ?? DBKeys.swipeToggle.initial;
    if (!goesOn) return false;
    final next = ref
        .read(
          getNextAndPreviousChaptersProvider(
            mangaId: widget.mangaId,
            chapterId: widget.chapterId,
          ),
        )
        ?.first;
    if (next == null) return false;
    ReaderRoute(
      mangaId: next.mangaId,
      chapterId: next.id,
    ).pushReplacement(context);
    return true;
  }

  late ReaderNavigationLayout _layout;
  late TapInvert _invert;
  late bool _smallZones;

  void _tapped(Offset at) {
    switch (tapActionForZone(
      position: at,
      size: const Size(1, 1),
      layout: _layout,
      tapInvert: _invert,
      smallerTapZones: _smallZones,
    )) {
      case TapAction.previous:
        _turn(forward: false);
      case TapAction.next:
        _turn(forward: true);
      case TapAction.menu:
        _visible.value = !_visible.value;
    }
  }

  void _seek(int percent) {
    _spot.value = _spot.value.copyWith(percent: percent);
    // Material's slider reports every step it is dragged over.
    _seeking?.cancel();
    _seeking = Timer(
      const Duration(milliseconds: 90),
      () => _ask('goToPercent', [percent]),
    );
  }

  void _useVolumeKeys({required bool on, required bool inverted}) {
    unawaited(_volumeKeys?.cancel());
    _volumeKeys = null;
    if (!on) return;
    _volumeKeys = FlutterAndroidVolumeKeydown.stream.listen(
      (button) =>
          _turn(forward: (button == HardwareButton.volume_down) != inverted),
    );
  }

  // --- Bookmarks ------------------------------------------------------------

  Future<void> _loadBookmarks() async {
    final bookmarks = await _books.bookmarks(widget.book);
    if (!mounted) return;
    _bookmarks.value = bookmarks;
    _sendBookmarks();
  }

  void _sendBookmarks() {
    if (!_opened) return;
    _page?.call('marks', [
      [for (final bookmark in _bookmarks.value) bookmark.place],
    ]);
  }

  Future<void> _toggleBookmark() async {
    final spot = _spot.value;
    if (spot.place.isEmpty) return;
    final mark = spot.mark;
    // Shown at once; the page confirms it.
    _spot.value = spot.copyWith(mark: () => mark == null ? spot.place : null);
    if (mark != null) {
      await _books.removeBookmark(widget.book, mark);
    } else {
      await _books.addBookmark(widget.book, (
        place: spot.place,
        label: spot.text.isEmpty ? spot.chapter : spot.text,
        percent: spot.percent,
        createdAt: DateTime.now(),
      ));
    }
    await _loadBookmarks();
  }

  Future<void> _removeBookmark(BookBookmark bookmark) async {
    _bookmarks.value = [
      for (final other in _bookmarks.value)
        if (other.place != bookmark.place) other,
    ];
    _sendBookmarks();
    await _books.removeBookmark(widget.book, bookmark.place);
  }

  // --- Sheets ---------------------------------------------------------------

  void _showPlaces(BookPlaces first) => unawaited(
    showBookPlaces(
      context,
      first: first,
      contents: _contents,
      current: _spot.value.href,
      bookmarks: _bookmarks,
      onOpen: (place) => _ask('goTo', [place]),
      onRemove: _removeBookmark,
    ),
  );

  void _showSearch() => unawaited(
    showBookSearch(
      context,
      search: _search,
      onSearch: (text) => _search.start(_page, text),
      onOpen: (place) {
        _visible.value = false;
        _ask('showMatch', [place]);
      },
    ),
  );

  // --- Layout ---------------------------------------------------------------

  /// Room around the text, worked out once for each size of the screen: the
  /// system bars come and go with the reader's own, and laying the book out
  /// again each time would move the text under the reader's eyes.
  EdgeInsets _room({required bool fullscreen, required bool showsPercent}) {
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.viewPaddingOf(context);
    // Turned over, the camera is at the other side of a screen of the same
    // size. Android's bars take room at the sides too, so there the camera
    // itself says where it is.
    final cameraLeft = isAndroidRuntime
        ? MediaQuery.displayFeaturesOf(context).any(
            (feature) =>
                feature.type == DisplayFeatureType.cutout &&
                feature.bounds.center.dx < size.width / 2,
          )
        : safe.left > safe.right;
    if (_insetsFor != (size, cameraLeft)) {
      _insetsFor = (size, cameraLeft);
      _insets = safe.copyWith(
        bottom: isAndroidRuntime
            ? (fullscreen ? 0 : safe.bottom)
            // The percent has room beside the home indicator.
            : math.max(0, safe.bottom - 14),
      );
    }
    return _insets.copyWith(
      bottom: showsPercent
          ? _insets.bottom + 20
          : isAndroidRuntime
          ? _insets.bottom
          : safe.bottom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = watchBookLook(context, ref);
    final paper = look.paper;
    if (_look != look) {
      _look = look;
      if (_opened) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ask('look', [look.toJson()]);
        });
      }
    }
    _layout = effectiveNavigationLayout(ref, mode: _mode);
    _invert = effectiveTapInvert(ref, mode: _mode, layout: _layout);
    _smallZones = ref.watch(smallerTapZonesProvider).ifNull();
    final showsPercent = ref.watch(showPageNumberProvider).ifNull(true);
    final fullscreen =
        ref.watch(readerFullscreenProvider) ?? DBKeys.readerFullscreen.initial;
    final room = _room(fullscreen: fullscreen, showsPercent: showsPercent);
    // Kept alive for the end of the book.
    ref.watch(
      getNextAndPreviousChaptersProvider(
        mangaId: widget.mangaId,
        chapterId: widget.chapterId,
      ),
    );

    final volumeKeys = ref.watch(volumeTapProvider).ifNull();
    final volumeInverted = ref.watch(volumeTapInvertProvider).ifNull();
    final route = ModalRoute.of(context);
    final swipeBack =
        (ref.watch(readerSwipeBackKeyProvider) ??
                DBKeys.readerSwipeBack.initial)
            .allows(horizontal: isPagedReaderMode(_mode));

    if (_failed case final outdated?) return _BookFailed(outdated: outdated);

    return _Effects(
      visible: _visible,
      volumeKeys: volumeKeys,
      volumeInverted: volumeInverted,
      onVolumeKeys: _useVolumeKeys,
      swipeBack: swipeBack,
      route: route,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _page?.call('right'),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _page?.call('left'),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _turn(forward: true),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _turn(forward: false),
          const SingleActivator(LogicalKeyboardKey.pageDown): () =>
              _turn(forward: true),
          const SingleActivator(LogicalKeyboardKey.pageUp): () =>
              _turn(forward: false),
          const SingleActivator(LogicalKeyboardKey.space): () =>
              _turn(forward: true),
        },
        child: Focus(
          focusNode: _keys,
          autofocus: true,
          child: Theme(
            data: context.theme.copyWith(
              bottomSheetTheme: const BottomSheetThemeData(
                backgroundColor: Colors.transparent,
                elevation: 0,
              ),
            ),
            child: Scaffold(
              backgroundColor: paper.background,
              // Typing in the search sheet leaves the page as it is.
              resizeToAvoidBottomInset: false,
              body: Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: room,
                      child: ref.watch(bookViewBuilderProvider)(
                        key: ValueKey(_view),
                        server: _server,
                        onMessage: _heard,
                      ),
                    ),
                  ),
                  if (showsPercent && _opened)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: room.bottom - 18,
                      child: _Percent(
                        spot: _spot,
                        bars: _visible,
                        color: paper.text,
                      ),
                    ),
                  if (!_opened)
                    _Opening(
                      onTap: () => _visible.value = !_visible.value,
                      onSlow: () => _visible.value = true,
                    ),
                  Positioned.fill(child: _chrome()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chrome() => ValueListenableBuilder(
    valueListenable: _spot,
    builder: (context, spot, _) => ReaderChromeLayout(
      currentIndex: _turns,
      // The book shows its own percent instead of a page number.
      pageCount: 0,
      visibility: _visible,
      showSideSeekBar: false,
      onChanged: _seek,
      onPreviousChapter: null,
      onNextChapter: null,
      topBar: (floating) => ReaderTopBarView(
        seriesTitle: widget.book.title,
        chapterTitle: spot.chapter,
        onBack: () => Navigator.of(context).maybePop(),
        floating: floating,
        onOpenChapters: () => _showPlaces(BookPlaces.contents),
        actions: [
          AppleGlassToolbarMenuItem(
            id: 'book-search',
            title: context.l10n.search,
            symbol: 'magnifyingglass',
            fallbackIcon: FluentIcons.search_24_regular,
            onSelected: _opened ? _showSearch : null,
          ),
          AppleGlassToolbarMenuItem(
            id: 'book-bookmarks',
            title: localText(context, 'Bookmarks', 'Penanda'),
            symbol: 'bookmark',
            fallbackIcon: FluentIcons.bookmark_24_regular,
            onSelected: () => _showPlaces(BookPlaces.bookmarks),
          ),
          if (_canGoBack)
            AppleGlassToolbarMenuItem(
              id: 'book-back',
              title: localText(
                context,
                'Back to previous place',
                'Kembali ke posisi sebelumnya',
              ),
              symbol: 'arrow.uturn.backward',
              fallbackIcon: FluentIcons.arrow_undo_24_regular,
              onSelected: () => _ask('back'),
            ),
        ],
      ),
      bottomBar: (floating) => ReaderBottomDock(
        currentIndex: spot.percent,
        pageCount: bookProgressEnd + 1,
        percent: true,
        floating: floating,
        reverseSeekBar: false,
        onChanged: _seek,
        layout: ReaderToolbarLayout.compact,
        actionFor: (button) => button == ReaderToolbarButton.bookmark
            ? AppleGlassToolbarAction(
                id: 'reader-bookmark',
                symbol: spot.mark != null ? 'bookmark.fill' : 'bookmark',
                label: spot.mark != null
                    ? context.l10n.removeBookmark
                    : context.l10n.bookmark,
                fallbackIcon: spot.mark != null
                    ? FluentIcons.bookmark_24_filled
                    : FluentIcons.bookmark_24_regular,
                onPressed: _opened ? _toggleBookmark : null,
              )
            : AppleGlassToolbarAction(
                id: 'book-look',
                symbol: 'textformat.size',
                label: localText(context, 'Text settings', 'Tampilan teks'),
                fallbackIcon: FluentIcons.text_font_size_24_regular,
                // A fixed layout is a picture of a page.
                onPressed: _fixed
                    ? null
                    : () => unawaited(showBookLook(context)),
              ),
      ),
    ),
  );
}

/// Follows what is on screen outside of the build: Android's volume keys
/// while the bars are away, and whether the edge closes the reader.
class _Effects extends HookWidget {
  const _Effects({
    required this.visible,
    required this.volumeKeys,
    required this.volumeInverted,
    required this.onVolumeKeys,
    required this.swipeBack,
    required this.route,
    required this.child,
  });

  final ValueNotifier<bool> visible;
  final bool volumeKeys;
  final bool volumeInverted;
  final void Function({required bool on, required bool inverted}) onVolumeKeys;
  final bool swipeBack;
  final ModalRoute<dynamic>? route;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shown = useValueListenable(visible);
    useEffect(() {
      onVolumeKeys(on: volumeKeys && !shown, inverted: volumeInverted);
      return null;
    }, [volumeKeys, volumeInverted, shown]);
    useEffect(() {
      if (route case final ReaderSwipeBackRoute<dynamic> reader) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) reader.swipeEnabled.value = swipeBack;
        });
      }
      return null;
    }, [route, swipeBack]);
    return child;
  }
}

/// How much was read, below the text like a printed page number.
class _Percent extends StatelessWidget {
  const _Percent({required this.spot, required this.bars, required this.color});

  final ValueNotifier<BookSpot> spot;

  /// While these show, the slider says it.
  final ValueNotifier<bool> bars;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ListenableBuilder(
      listenable: Listenable.merge([spot, bars]),
      builder: (context, _) => Text(
        bars.value ? '' : '${spot.value.percent}%',
        textAlign: TextAlign.center,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: color.withValues(alpha: .7),
          fontSize: 12,
          height: 1.3,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

/// A large book takes a moment to open; most are there before this shows.
/// The page can't answer taps yet, and one that never does still needs a way
/// out.
class _Opening extends HookWidget {
  const _Opening({required this.onTap, required this.onSlow});

  final VoidCallback onTap;
  final VoidCallback onSlow;

  @override
  Widget build(BuildContext context) {
    final late = useState(false);
    useEffect(() {
      final shown = Timer(
        const Duration(milliseconds: 400),
        () => late.value = true,
      );
      final slow = Timer(const Duration(seconds: 8), onSlow);
      return () {
        shown.cancel();
        slow.cancel();
      };
    }, const []);
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: late.value
              ? const ReaderPageLoader(size: 56)
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _BookFailed extends StatelessWidget {
  const _BookFailed({required this.outdated});

  final bool outdated;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        SafeArea(
          child: Emoticons(
            title: localText(
              context,
              'This book could not be opened',
              'Buku ini tidak bisa dibuka',
            ),
            subTitle: !outdated
                ? localText(
                    context,
                    'It may be damaged. Import it again.',
                    'Mungkin rusak. Coba impor lagi.',
                  )
                : isAndroidRuntime
                ? localText(
                    context,
                    'Update Android System WebView to read books.',
                    'Perbarui Android System WebView untuk membaca buku.',
                  )
                : localText(
                    context,
                    'Update iOS to read books.',
                    'Perbarui iOS untuk membaca buku.',
                  ),
            illustration: KuchieCharacterPhase.error,
          ),
        ),
        if (detailNavigationBackButton(context) case final back?)
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: SizedBox(height: kToolbarHeight, child: back),
            ),
          ),
      ],
    ),
  );
}
