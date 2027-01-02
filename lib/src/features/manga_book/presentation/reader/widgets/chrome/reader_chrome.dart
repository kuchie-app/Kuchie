// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../routes/reader_swipe_back_route.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../../widgets/ios/apple_glass_surface.dart';
import '../../../../../../widgets/ios/side_bar.dart';
import '../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_left_handed_seekbar_tile/reader_left_handed_seekbar_tile.dart';
import '../../../../domain/chapter/chapter_model.dart';
import '../../../../domain/chapter_page/chapter_page_model.dart';
import '../../../../domain/manga/manga_model.dart';
import '../../bookmarks/reader_bookmarks.dart';
import '../../bookmarks/reader_return.dart';
import '../reader_mode/infinity_continuous/measure_size.dart';
import 'chrome_extents.dart';
import 'reader_bottom_controls.dart';
import 'reader_color_overlays.dart';
import 'reader_flash_overlay.dart';
import 'reader_side_seekbar.dart';
import 'reader_top_bar.dart';
import 'reader_utils_bar.dart';

/// UI mode while the chrome is hidden: fullscreen hides the OS bars; with
/// fullscreen OFF they stay visible (edgeToEdge) even when the chrome goes.
SystemUiMode hiddenChromeUiMode({required bool fullscreen}) =>
    fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge;

/// Keep all chrome bars mounted and animate together; OS bars follow animation status.
class ReaderChrome extends HookConsumerWidget {
  const ReaderChrome({
    super.key,
    required this.manga,
    required this.chapter,
    required this.chapterPages,
    this.readerScanlatorGroup = '',
    required this.currentIndex,
    this.spreadPageIndexes,
    required this.totalPageCount,
    required this.visibility,
    required this.utilsBarExpanded,
    required this.useBottomSeekBar,
    required this.showSideSeekBar,
    required this.scrollDirection,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.resolvedReaderMode,
    required this.autoScrollSupported,
    required this.reverseSeekBar,
    required this.onChanged,
    required this.onOpenSettings,
    required this.onOpenReaderMode,
  });

  final MangaDto manga;
  final ChapterDto chapter;
  final ChapterPagesDto chapterPages;
  final String readerScanlatorGroup;
  final int currentIndex;

  /// For infinity-scroll mode; null means use [chapterPages.chapter.pageCount].
  final int? totalPageCount;

  /// The pages on screen in double-page view, else [currentIndex] alone.
  final List<int>? spreadPageIndexes;

  /// Tracks [visibility] without writing it; ReaderWrapper owns visibility.
  final ValueNotifier<bool> visibility;

  /// ReaderWrapper owns this notifier; the top-bar tune button toggles it.
  final ValueNotifier<bool> utilsBarExpanded;

  final bool useBottomSeekBar;

  final bool showSideSeekBar;

  final Axis scrollDirection;

  /// Null when there is no chapter that way; the button renders disabled.
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;

  final ReaderMode resolvedReaderMode;

  /// Enable only when an auto-scroll/advance engine is mounted.
  final bool autoScrollSupported;
  final bool reverseSeekBar;
  final ValueChanged<int> onChanged;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenReaderMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks = ReaderBookmarks(
      context: context,
      ref: ref,
      chapter: chapter,
      pages: (
        shown: spreadPageIndexes ?? [currentIndex],
        all: chapterPages.pages,
      ),
      page: currentIndex,
      transVertical: scrollDirection == Axis.vertical,
      onJump: onChanged,
    );
    // Moving along the chapter by hand is no jump to come back from.
    void seek(int page) {
      ref.read(readerReturnProvider.notifier).clear();
      onChanged(page);
    }

    return ReaderChromeView(
      currentIndex: currentIndex,
      pageCount: totalPageCount ?? chapterPages.chapter.pageCount,
      visibility: visibility,
      utilsBarExpanded: utilsBarExpanded,
      useBottomSeekBar: useBottomSeekBar,
      showSideSeekBar: showSideSeekBar,
      scrollDirection: scrollDirection,
      onPreviousChapter: onPreviousChapter,
      onNextChapter: onNextChapter,
      resolvedReaderMode: resolvedReaderMode,
      autoScrollSupported: autoScrollSupported,
      reverseSeekBar: reverseSeekBar,
      onChanged: seek,
      onOpenSettings: onOpenSettings,
      onOpenReaderMode: onOpenReaderMode,
      bookmarks: bookmarks,
      topBar: (floating) => ReaderTopBar(
        bookmarks: bookmarks,
        manga: manga,
        chapter: chapter,
        onBack: () => context.pop(),
        floating: floating,
        readerScanlatorGroup: readerScanlatorGroup,
        transVertical: scrollDirection == Axis.vertical,
        onOpenChapters: floating
            ? () => showReaderChapterPicker(
                context: context,
                mangaId: chapter.mangaId,
                currentChapterId: chapter.id,
                readerScanlatorGroup: readerScanlatorGroup,
                transVertical: scrollDirection == Axis.vertical,
                floating: true,
              )
            : null,
      ),
      bottomBar: (floating) => ReaderBottomControls(
        manga: manga,
        bookmarks: bookmarks,
        onHideChrome: () => visibility.value = false,
        readerScanlatorGroup: readerScanlatorGroup,
        chapter: chapter,
        chapterPages: chapterPages,
        currentIndex: currentIndex,
        totalPageCount: totalPageCount,
        useBottomSeekBar: useBottomSeekBar,
        floating: floating,
        scrollDirection: scrollDirection,
        onPreviousChapter: onPreviousChapter,
        onNextChapter: onNextChapter,
        resolvedReaderMode: resolvedReaderMode,
        reverseSeekBar: reverseSeekBar,
        onChanged: seek,
        onOpenSettings: onOpenSettings,
        onOpenReaderMode: onOpenReaderMode,
      ),
    );
  }
}

/// Builds the top bar for [ReaderChromeView].
typedef ReaderTopBarBuilder = Widget Function(bool floating);

/// The reader chrome shared by the server and Local readers: top bar,
/// auto-scroll utils bar, side seek bar and bottom dock, with one visibility
/// animation. Collection adapters only supply the two bars.
class ReaderChromeView extends StatelessWidget {
  const ReaderChromeView({
    super.key,
    required this.currentIndex,
    required this.pageCount,
    required this.visibility,
    required this.utilsBarExpanded,
    required this.useBottomSeekBar,
    required this.showSideSeekBar,
    required this.scrollDirection,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.resolvedReaderMode,
    required this.autoScrollSupported,
    required this.reverseSeekBar,
    required this.onChanged,
    required this.onOpenSettings,
    required this.onOpenReaderMode,
    required this.topBar,
    required this.bottomBar,
    this.bookmarks,
  });

  final ReaderBookmarks? bookmarks;
  final int currentIndex;
  final int pageCount;
  final ValueNotifier<bool> visibility;
  final ValueNotifier<bool> utilsBarExpanded;
  final bool useBottomSeekBar;
  final bool showSideSeekBar;
  final Axis scrollDirection;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final ReaderMode resolvedReaderMode;
  final bool autoScrollSupported;
  final bool reverseSeekBar;
  final ValueChanged<int> onChanged;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenReaderMode;
  final ReaderTopBarBuilder topBar;
  final Widget Function(bool floating) bottomBar;

  @override
  Widget build(BuildContext context) {
    return ReaderChromeLayout(
      currentIndex: currentIndex,
      pageCount: pageCount,
      visibility: visibility,
      showSideSeekBar: showSideSeekBar,
      onChanged: onChanged,
      onPreviousChapter: onPreviousChapter,
      onNextChapter: onNextChapter,
      topBar: topBar,
      utilsBar: autoScrollSupported
          ? (floating) => ReaderUtilsBar(
              expanded: utilsBarExpanded,
              readerMode: resolvedReaderMode,
              floating: floating,
            )
          : null,
      bottomBar: bottomBar,
      bookmarks: bookmarks,
      modeLabel: resolvedReaderMode.toLocale(context),
    );
  }
}

class ReaderChromeLayout extends HookConsumerWidget {
  const ReaderChromeLayout({
    super.key,
    required this.currentIndex,
    required this.pageCount,
    required this.visibility,
    required this.showSideSeekBar,
    required this.onChanged,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.topBar,
    required this.bottomBar,
    this.utilsBar,
    this.modeLabel,
    this.bookmarks,
  });

  /// For the marks on the side seek bar; the two bars have their own.
  final ReaderBookmarks? bookmarks;

  /// The reading mode's name, shown for a moment above the page number when
  /// the reader opens or the mode changes.
  final String? modeLabel;

  final int currentIndex;
  final int pageCount;
  final ValueNotifier<bool> visibility;
  final bool showSideSeekBar;
  final ValueChanged<int> onChanged;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final Widget Function(bool floating) topBar;
  final Widget Function(bool floating) bottomBar;
  final Widget Function(bool floating)? utilsBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Seed animation from visibility to avoid a flash on mount.
    final reduceMotion = context.reduceMotion;
    final floating = appleGlassEnabled(context);
    final controller = useAnimationController(
      duration: const Duration(milliseconds: 200),
      initialValue: visibility.value ? 1.0 : 0.0,
    );

    // Android 16 forces edge-to-edge and ignores bar colours; paint surfaces behind the system bars.
    final darkIcons =
        !floating && context.theme.colorScheme.brightness == Brightness.light;
    final readerOverlayStyle = SystemUiOverlayStyle(
      systemStatusBarContrastEnforced: false,
      statusBarIconBrightness: darkIcons ? Brightness.dark : Brightness.light,
      statusBarBrightness: darkIcons ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness: darkIcons
          ? Brightness.dark
          : Brightness.light,
    );

    // Pages that arrive while the reader slides away would hide the bars
    // again, and nothing shows them after that.
    final route = ModalRoute.of(context);
    void systemBars(SystemUiMode mode) {
      if (route?.isActive ?? true) SystemChrome.setEnabledSystemUIMode(mode);
    }

    // Show OS bars when chrome enters and hide after dismissal; fullscreen off leaves them visible.
    final fullscreen =
        ref.watch(readerFullscreenProvider) ?? DBKeys.readerFullscreen.initial;
    useEffect(() {
      void onStatus(AnimationStatus status) {
        switch (status) {
          case AnimationStatus.forward:
            systemBars(SystemUiMode.edgeToEdge);
            SystemChrome.setSystemUIOverlayStyle(readerOverlayStyle);
          case AnimationStatus.dismissed:
            systemBars(hiddenChromeUiMode(fullscreen: fullscreen));
          case AnimationStatus.reverse:
          case AnimationStatus.completed:
            break;
        }
      }

      controller.addStatusListener(onStatus);

      // Apply initial OS-bar state explicitly; status listeners fire only on transitions.
      systemBars(
        visibility.value
            ? SystemUiMode.edgeToEdge
            : hiddenChromeUiMode(fullscreen: fullscreen),
      );
      SystemChrome.setSystemUIOverlayStyle(readerOverlayStyle);

      return () => controller.removeStatusListener(onStatus);
    }, [controller, darkIcons, fullscreen]);

    // A page opened over this one, say another file, left its own bars.
    final current = ModalRoute.isCurrentOf(context) ?? true;
    useEffect(() {
      if (current && !visibility.value) {
        systemBars(hiddenChromeUiMode(fullscreen: fullscreen));
      }
      return null;
    }, [current]);

    useEffect(() {
      void onVisibilityChanged() {
        if (reduceMotion) {
          controller.value = visibility.value ? 1 : 0;
          if (visibility.value) {
            systemBars(SystemUiMode.edgeToEdge);
            SystemChrome.setSystemUIOverlayStyle(readerOverlayStyle);
          }
        } else if (visibility.value) {
          controller.forward();
        } else {
          controller.reverse();
        }
      }

      visibility.addListener(onVisibilityChanged);
      return () => visibility.removeListener(onVisibilityChanged);
    }, [visibility, controller, reduceMotion]);

    final slide = useMemoized(
      () => CurvedAnimation(parent: controller, curve: Curves.fastOutSlowIn),
      [controller],
    );
    final fade = useMemoized(
      () => CurvedAnimation(
        parent: controller,
        curve: const Interval(0.0, 0.75, curve: Curves.fastOutSlowIn),
      ),
      [controller],
    );

    // Measured extents already include navigation clearance; add only the 8dp breathing room.
    final extents = ref.watch(chromeExtentsProvider);
    final leftHanded = ref
        .watch(leftHandedVerticalSeekbarProvider)
        .ifNull(false);
    final showPageNumber = ref.watch(showPageNumberProvider).ifNull(true);
    final safe = MediaQuery.viewPaddingOf(context);
    // On its side a phone has its camera in the middle of an edge and its
    // corners free. Upright, what is at a side is in the corner too: a closed
    // iPhone Duo has its camera and the status bar there, and on its side the
    // camera is still in a corner. Other iPhones on their side keep the same
    // room at both ends, the Duo only at that one.
    final onSide = context.isLandscapePhone;
    final cornersFree =
        onSide &&
        (defaultTargetPlatform != TargetPlatform.iOS ||
            (safe.left > 0) == (safe.right > 0));
    final cornerInset = cornersFree && floating && showSideSeekBar
        ? ReaderSideSeekBar.cornerInsetOf(context)
        : 0.0;
    final sideRoom = cornersFree
        ? EdgeInsets.zero
        : EdgeInsets.only(left: safe.left, right: safe.right);
    final sideInset =
        (floating ? ReaderSideSeekBar.inset + cornerInset : 6.0) +
        (leftHanded ? sideRoom.left : sideRoom.right);
    final short = floating && onSide;
    final showMode = useState(modeLabel != null);
    useEffect(() {
      if (modeLabel == null) return null;
      showMode.value = true;
      final hide = Timer(
        const Duration(milliseconds: 1800),
        () => showMode.value = false,
      );
      return hide.cancel;
    }, [modeLabel]);

    return ValueListenableBuilder<bool>(
      valueListenable: visibility,
      builder: (context, visible, _) {
        final chrome = ReaderCornerInset(
          insets: sideRoom + EdgeInsets.symmetric(horizontal: cornerInset),
          child: Stack(
            // What comes and goes here has a key of its own. Without one the
            // page number took the top bar's place, and every tap made all the
            // native glass buttons anew.
            children: [
              // Tint only the page: filters stay below flash and chrome bars.
              const Positioned.fill(child: ReaderColorOverlays()),

              Positioned.fill(
                child: ReaderFlashOverlay(currentIndex: currentIndex),
              ),

              // The bottom bar would show it through.
              if (!visible &&
                  ((showPageNumber && pageCount > 0) || modeLabel != null))
                Positioned(
                  key: const ValueKey('reader-badges'),
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            if (modeLabel case final mode?)
                              AnimatedOpacity(
                                opacity: showMode.value ? 1 : 0,
                                duration: const Duration(milliseconds: 250),
                                child: ReaderOverlayBadge(
                                  text: mode,
                                  dark: floating,
                                ),
                              ),
                            if (showPageNumber && pageCount > 0)
                              ReaderOverlayBadge(
                                text: '${currentIndex + 1} / $pageCount',
                                dark: floating,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Measure both top and utils bars so the side seek bar clears expanded controls.
              Positioned(
                key: const ValueKey('reader-top'),
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !visible,
                  child: FadeTransition(
                    opacity: fade,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, -1),
                        end: Offset.zero,
                      ).animate(slide),
                      child: MeasureSize(
                        onChange: (size) {
                          // Fires from a post-frame callback; the reader may have
                          // unmounted by then, so never touch ref after dispose.
                          if (!context.mounted) return;
                          final current = ref.read(chromeExtentsProvider);
                          final next = ChromeExtents(
                            topInset: size.height,
                            bottomInset: current.bottomInset,
                          );
                          ref.read(chromeExtentsProvider.notifier).update(next);
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _WhileShown(
                              shown: visible,
                              animation: controller,
                              builder: (_) => topBar(floating),
                            ),
                            if (utilsBar case final toolbar?) toolbar(floating),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Fade the side seek bar without sliding to avoid fighting seek gestures.
              if (showSideSeekBar)
                Positioned(
                  key: const ValueKey('reader-side'),
                  right: leftHanded ? null : sideInset,
                  left: leftHanded ? sideInset : null,
                  // Right under the top bar's outer button.
                  top: short ? safe.top + 58 : extents.topInset + 8,
                  // Floating buttons make room beside it; a full bar does not.
                  bottom: floating ? safe.bottom + 8 : extents.bottomInset + 8,
                  width: short
                      ? ReaderSideSeekBar.shortWidth
                      : ReaderSideSeekBar.width,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: FadeTransition(
                      opacity: fade,
                      child: ReaderBookmarkMarks(
                        chapter: bookmarks?.chapter,
                        shown: visible,
                        builder: (marks) => ReaderSideSeekBar(
                          currentIndex: currentIndex,
                          pageCount: pageCount,
                          onChanged: onChanged,
                          onPreviousChapter: onPreviousChapter,
                          onNextChapter: onNextChapter,
                          short: short,
                          atLeft: leftHanded,
                          marks: marks,
                          onMark: bookmarks?.onMark,
                        ),
                      ),
                    ),
                  ),
                ),

              Positioned(
                key: const ValueKey('reader-bottom'),
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !visible,
                  child: FadeTransition(
                    opacity: fade,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 1),
                        end: Offset.zero,
                      ).animate(slide),
                      child: _WhileShown(
                        shown: visible,
                        animation: controller,
                        builder: (_) =>
                            ReaderEdgeControls(child: bottomBar(floating)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
        // A full bar keeps its buttons, also beside an iPhone Duo's camera.
        if (!floating) return chrome;
        return SideFrame(
          edgeToEdge: true,
          stripBuilder: (strip) => IgnorePointer(
            ignoring: !visible,
            child: FadeTransition(
              opacity: fade,
              child: ReaderEdgeControls(
                child: onSide ? strip : _ClockShade(child: strip),
              ),
            ),
          ),
          child: chrome,
        );
      },
    );
  }
}

/// Bars that nobody sees stay as they were last built: each page turned while
/// reading built them and their native glass buttons again. They catch up as
/// soon as they are called for, and while the reader itself slides in they
/// wait, as making native glass takes frames from that.
class _WhileShown extends StatefulWidget {
  const _WhileShown({
    required this.shown,
    required this.animation,
    required this.builder,
  });

  final bool shown;

  /// Runs the bars in and out; at 0 they are off the screen.
  final Animation<double> animation;
  final WidgetBuilder builder;

  @override
  State<_WhileShown> createState() => _WhileShownState();
}

class _WhileShownState extends State<_WhileShown> {
  Widget? _last;
  ModalRoute<Object?>? _route;
  Animation<double>? _page;

  /// A page with heroes is laid out once, unseen, before it slides in.
  bool get _slidingIn =>
      _route?.offstage == true || _page?.status == AnimationStatus.forward;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    final page = _route?.animation;
    if (identical(page, _page)) return;
    _page?.removeStatusListener(_onPage);
    _page = page?..addStatusListener(_onPage);
    WidgetsBinding.instance.addPostFrameCallback((_) => _build());
  }

  void _onPage(AnimationStatus _) => _build();

  void _build() {
    if (mounted && _last == null && !_slidingIn) setState(() {});
  }

  @override
  void dispose() {
    _page?.removeStatusListener(_onPage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = !widget.shown && widget.animation.isDismissed;
    if (!hidden) _last = null;
    if (hidden && _last == null && _slidingIn) return const SizedBox.shrink();
    return _last ??= widget.builder(context);
  }
}

/// A soft shade behind an iPhone Duo's white clock, which stands lower than the
/// top bar's own shade reaches. Closed on its side a Duo shows no clock.
class _ClockShade extends StatelessWidget {
  const _ClockShade({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bar = SideBar.maybeOf(context);
    if (bar == null) return child;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // The clock and the ring below it end 14 above the first button.
        Positioned(
          top: bar.top - 94,
          height: 80,
          left: (bar.width - 64) / 2,
          width: 64,
          child: DecoratedBox(
            key: const ValueKey('reader-clock-shade'),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                  color: ReaderOverlayColors.topBarScrim.first,
                  blurRadius: 24,
                ),
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// A small label over the page: the page number, or the reading mode.
class ReaderOverlayBadge extends StatelessWidget {
  const ReaderOverlayBadge({super.key, required this.text, required this.dark});

  final String text;
  final bool dark;

  Widget _content(BuildContext context, Color color) =>
      Text(text, style: context.textTheme.labelMedium?.copyWith(color: color));

  @override
  Widget build(BuildContext context) {
    final cs = context.theme.colorScheme;
    // Floating chrome is Liquid Glass; the counter matches it.
    if (dark && appleGlassEnabled(context)) {
      return Theme(
        data: ThemeData.dark(useMaterial3: true),
        child: AppleGlassSurface(
          capsule: true,
          shade: ReaderOverlayColors.glassShade,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Builder(
              builder: (context) => _content(context, OnImage.text),
            ),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: dark
            ? ReaderOverlayColors.pageCounterSurface
            : readerNavSurface(cs),
        borderRadius: BorderRadius.circular(dark ? 24 : 12),
      ),
      child: _content(context, dark ? OnImage.text : cs.onSurface),
    );
  }
}
