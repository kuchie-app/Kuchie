// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../../../../../constants/db_keys.dart';
import '../../../../../../../constants/enum.dart';
import '../../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../../utils/misc/app_utils.dart';
import '../../../../../../../utils/motion/motion_tier.dart';
import '../../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../../utils/platform/platform_runtime.dart';
import '../../../../../../../utils/texture_limit.dart';
import '../../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../../widgets/server_image.dart';
import '../../../../../../../widgets/zoom/scroll_offset_to_scroll_controller.dart';
import '../../../../../../offline/data/offline_download_providers.dart';
import '../../../../../../settings/presentation/incognito/incognito_mode.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_mouse_scroll_speed_slider/reader_mouse_scroll_speed_slider.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_paged_prefs/reader_paged_prefs.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_pinch_to_zoom/reader_pinch_to_zoom.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import '../../../../../../settings/presentation/reader/widgets/reader_zoom_toggles/reader_zoom_toggles.dart';
import '../../../../../domain/chapter/chapter_model.dart';
import '../../../../../domain/chapter_page/chapter_page_model.dart';
import '../../../../../domain/manga/manga_model.dart';
import '../../../../manga_details/controller/manga_details_controller.dart';
import '../../../../manga_details/controller/series_chapters.dart';
import '../../../../recommends/end_of_series_suggestions.dart';
import '../../../controller/auto_scroll_controller.dart';
import '../../../controller/reader_controller.dart';
import '../../../controller/reader_settings_model.dart';
import '../../../sharpen/page_sharpness.dart';
import '../../../sharpen/use_sharpened_page.dart';
import '../../../translation/page_translation_overlay.dart';
import '../../../utils/download_ahead.dart';
import '../../../utils/reader_initial_page.dart';
import '../../../utils/reader_progress.dart';
import '../../chrome/chrome_extents.dart';
import '../../in_view_center.dart';
import '../../local_page_gate.dart';
import '../../mouse_wheel_speed.dart';
import '../../reader_page_loader.dart';
import '../../reader_wrapper.dart';
import '../reader_zoom_view.dart';
import 'infinity_continuous_config.dart';
import 'infinity_continuous_feedback.dart';
import 'infinity_continuous_utils.dart';
import 'measure_size.dart';
import 'strip_resize_correction.dart';
import 'strip_scroll_indicator.dart';
import 'tall_page_image.dart';

/// Pixels to advance this auto-scroll frame. [intervalSeconds] is the pace
/// setting (seconds to glide one full viewport); [dtMs] is elapsed time since
/// the previous tick.
double autoScrollDelta({
  required double viewport,
  required int intervalSeconds,
  required int dtMs,
}) {
  if (intervalSeconds <= 0) return 0;
  final pxPerMs = viewport / (intervalSeconds * 1000);
  return pxPerMs * dtMs;
}

/// Next auto-scroll interval boundary; user drags yield only until that boundary.
Duration autoScrollResumeAt(Duration elapsed, int intervalSeconds) {
  if (intervalSeconds <= 0) return elapsed;
  final periodMs = intervalSeconds * 1000;
  return Duration(
    milliseconds: ((elapsed.inMilliseconds ~/ periodMs) + 1) * periodMs,
  );
}

typedef _LoadedChapter = LoadedReaderChapter;

/// Compensate above-viewport image resizes and re-anchor after prepends to preserve reading position.
class MultiChapterContinuousReaderMode extends HookConsumerWidget {
  const MultiChapterContinuousReaderMode({
    super.key,
    required this.manga,
    required this.chapter,
    required this.chapterPages,
    required this.readerScanlatorGroup,
    this.saveOnExit,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.showReaderLayoutAnimation = false,
    this.effectiveReaderMode = ReaderMode.webtoon,
    this.openAtEnd = false,
    this.openAt,
  });

  final MangaDto manga;
  final ChapterDto chapter;
  final ChapterPagesDto chapterPages;
  final String readerScanlatorGroup;

  /// Filled with what saves the page when the reader closes.
  final ObjectRef<Future<void> Function()?>? saveOnExit;
  final Axis scrollDirection;
  final bool reverse;
  final bool showReaderLayoutAnimation;
  final ReaderMode effectiveReaderMode;
  final bool openAtEnd;
  final int? openAt;

  /// Injectable edge-overscroll cooldown because widget tests cannot advance wall-clock time.
  @visibleForTesting
  static Duration edgeAttemptCooldown = const Duration(seconds: 4);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchDownloadAhead(ref);
    final ItemScrollController itemScrollController = useMemoized(
      () => ItemScrollController(),
    );
    final ItemPositionsListener positionsListener = useMemoized(
      () => ItemPositionsListener.create(),
    );
    final ScrollOffsetController scrollOffsetController = useMemoized(
      () => ScrollOffsetController(),
    );
    final ScrollController zoomScrollController = useMemoized(
      () => ScrollOffsetToScrollController(
        scrollOffsetController: scrollOffsetController,
      ),
      [scrollOffsetController],
    );

    final loadedChapters = useState<List<_LoadedChapter>>([
      (pages: chapterPages, chapter: chapter, chapterId: chapter.id),
    ]);
    // Mirror of loadedChapters so the (once-bound) position listener
    // always reads the latest list without rebinding on every change.
    final loadedRef = useRef<List<_LoadedChapter>>(loadedChapters.value);
    loadedRef.value = loadedChapters.value;

    // Keep measured page extents across item disposal so re-entry placeholders cannot shift the viewport.
    final pageHeights = useRef<Map<String, double>>(<String, double>{});
    final pageProbes = useRef(<String, Future<({String path, Size size})>>{});
    final dimensions = useMemoized(TallPageDimensionCache.new);
    final prefetchAnchor = useRef<int?>(null);
    final prefetchInProgress = useRef(false);
    // Pages read and translated ahead, by address: each one's cancel.
    final preparedPages = useRef(<String, VoidCallback>{});
    useEffect(
      () => () {
        for (final cancel in preparedPages.value.values) {
          cancel();
        }
      },
      const [],
    );
    final pagesAhead =
        ref.watch(readerPagesAheadProvider) ?? DBKeys.readerPagesAhead.initial;
    final pagesAheadRef = useRef(pagesAhead)..value = pagesAhead;
    // Little memory or Low Power Mode: fewer pages kept drawn.
    final lightDevice = ref.watch(deviceMotionHintProvider);
    // Suppress neighbour loads while programmatic jumps settle so transient positions cannot shift indices.
    final isAdjustingScroll = useRef<bool>(false);
    final adjustIdleTimer = useRef<Timer?>(null);
    final positionListener = useRef<VoidCallback?>(null);

    final currentVisibleChapter = useState<ChapterDto>(chapter);
    final initialChapterPageIndex = readerInitialPageIndex(
      chapter: chapter,
      chapterPages: chapterPages,
      openAtEnd: openAtEnd,
      openAt: openAt,
    );
    final currentChapterPageIndex = useValueNotifier(initialChapterPageIndex);

    final loadingNext = useState(false);
    final loadingPrevious = useState(false);
    final hasReachedEnd = useState(false);
    final hasReachedStart = useState(false);

    // Session protection: protect each chapter opened in this reader from
    // reconcile eviction. Discarded on dispose; never accumulates across sessions.
    final sessionChapterIds = useRef<Set<int>>({});
    final sessionNotifier = ref.read(sessionReadChaptersProvider.notifier);
    // Mirrored into a ref each build so the deferred callbacks below never
    // have to touch `ref` themselves — `ref` throws if it outlives the widget.
    final incognitoRef = useRef(ref.watch(incognitoModeProvider));
    incognitoRef.value = ref.watch(incognitoModeProvider);
    useEffect(() {
      var active = true;
      void doRecord(int id) {
        if (!active || incognitoRef.value) return;
        if (!sessionChapterIds.value.contains(id)) {
          sessionChapterIds.value = {...sessionChapterIds.value, id};
          // The container may be disposed before this microtask; ignore that teardown race.
          try {
            sessionNotifier.record(id);
          } catch (_) {
            // The internal UnmountedRefException type is not exported.
          }
        }
      }

      // Use a microtask so the update runs even if no further frame is scheduled.
      Future.microtask(() => doRecord(currentVisibleChapter.value.id));
      void onChanged() => doRecord(currentVisibleChapter.value.id);
      currentVisibleChapter.addListener(onChanged);
      return () {
        active = false;
        currentVisibleChapter.removeListener(onChanged);
        // Disposal may occur during build; defer and tolerate an already-disposed container.
        Future.microtask(() {
          try {
            sessionNotifier.discard(sessionChapterIds.value);
          } catch (_) {
            // The internal UnmountedRefException type is not exported.
          }
        });
      };
    }, const []);

    final lastVisibleChapterId = useRef<int>(chapter.id);
    // Top-most visible (index, leadingEdge) from the previous listener
    // tick, used to derive scroll direction so neighbour chapters load
    // only when the user scrolls TOWARD an edge — never on initial open.
    final lastTop = useRef<({int index, double edge})?>(null);
    // How far the suggestions after the last chapter reach past its end card.
    final suggestionsExtent = useRef<double>(0);
    // The height of the chapter's name above the first page.
    final startMarkerExtent = useRef<double>(0);

    final edgeOverscrollAccum = useRef<double>(0);
    final lastEdgeOverscrollAt = useRef<DateTime?>(null);
    final lastEdgeAttemptAt = useRef<DateTime?>(null);

    // Watch the loading chapter list and mirror it for the once-bound position listener.
    final nextPrevChapterPair =
        useRef<({ChapterDto? first, ChapterDto? second})?>(null);
    nextPrevChapterPair.value = ref.watch(
      getNextAndPreviousChaptersProvider(
        mangaId: currentVisibleChapter.value.mangaId,
        chapterId: currentVisibleChapter.value.id,
        readerScanlatorGroup: readerScanlatorGroup,
      ),
    );
    // Do not latch a missing neighbour across list reloads; offline lists may omit server chapters.
    useEffect(
      () {
        if (nextPrevChapterPair.value?.first != null) {
          hasReachedEnd.value = false;
        }
        if (nextPrevChapterPair.value?.second != null) {
          hasReachedStart.value = false;
        }
        return null;
      },
      [
        nextPrevChapterPair.value?.first?.id,
        nextPrevChapterPair.value?.second?.id,
      ],
    );

    _LoadedChapter? loadedById(int id) {
      for (final c in loadedRef.value) {
        if (c.chapterId == id) return c;
      }
      return null;
    }

    final progress = useReaderProgress(
      ref,
      readerScanlatorGroup: readerScanlatorGroup,
      loaded: loadedRef,
      openedChapterId: chapter.id,
      openedPage: initialChapterPageIndex,
      saveOnExit: saveOnExit,
    );
    useEffect(
      () {
        var active = true;
        var queued = false;

        void updateProgress() {
          progress.visit(
            currentVisibleChapter.value.id,
            currentChapterPageIndex.value,
          );
        }

        void queueProgress() {
          if (queued) return;
          queued = true;
          // The position listener can change both the page and chapter in one frame.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            queued = false;
            if (active && context.mounted) updateProgress();
          });
        }

        currentChapterPageIndex.addListener(queueProgress);
        currentVisibleChapter.addListener(queueProgress);
        updateProgress();
        return () {
          active = false;
          currentChapterPageIndex.removeListener(queueProgress);
          currentVisibleChapter.removeListener(queueProgress);
        };
      },
      [
        currentChapterPageIndex,
        currentVisibleChapter,
        manga.id,
        readerScanlatorGroup,
      ],
    );

    final bool animatePageTransitions = ref
        .watch(readerEffectiveSettingsProvider(manga.id))
        .animatePageTransitions;
    final bool isPinchToZoomEnabled = ref
        .watch(longStripPinchToZoomProvider)
        .ifNull(true);
    final bool isDoubleTapZoomEnabled = ref
        .watch(longStripDoubleTapToZoomProvider)
        .ifNull(true);
    final bool isZoomOutDisabled = ref
        .watch(longStripDisableZoomOutProvider)
        .ifNull();
    useZoomStateReset(ref);
    final textureLimit = kIsWeb ? null : ref.watch(textureLimitProvider).value;
    final splitTallImages =
        !kIsWeb &&
        ref.watch(splitTallImagesProvider).ifNull(true) &&
        textureLimit != null;
    final bool cropBorders = ref.watch(cropBordersWebtoonProvider).ifNull();
    final sharpen =
        ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial;
    final bool alwaysShowTransition = ref
        .watch(alwaysShowChapterTransitionProvider)
        .ifNull(true);
    final WebtoonScaleType scaleType =
        ref.watch(webtoonScaleTypeKeyProvider) ?? WebtoonScaleType.fitScreen;
    // Original-size pages cap themselves at native width, so the strip width limit must not apply.
    final bool pagesAtNaturalSize = scaleType == WebtoonScaleType.originalSize;
    final bool widthLimitInPixels = ref
        .watch(longStripWidthLimitUsePixelsProvider)
        .ifNull();
    // Clamped on read: the sliders enforce their ranges but a corrupted pref
    // must not collapse the layout.
    final int widthLimitPercent =
        (ref.watch(longStripWidthLimitPercentProvider) ??
                DBKeys.longStripWidthLimitPercent.initial)
            .clamp(10, 100);
    final int widthLimitPx =
        (ref.watch(longStripWidthLimitPxProvider) ??
                DBKeys.longStripWidthLimitPx.initial)
            .clamp(200, 2000);
    // 100% is the off position; a px cap wider than the window is naturally
    // inert through the min() below.
    final double widthLimit = pagesAtNaturalSize
        ? double.infinity
        : widthLimitInPixels
        ? widthLimitPx.toDouble()
        : widthLimitPercent >= 100
        ? double.infinity
        : context.width * widthLimitPercent / 100;
    final double maxContentWidth = math.min(
      scaleType.maxContentWidth(context.width, context.height),
      widthLimit,
    );
    final bool isHorizontal = scrollDirection == Axis.horizontal;
    final double mainAxisExtent = isHorizontal ? context.width : context.height;
    // Width limits apply only to vertical strips; horizontal strips use viewport height.
    final double crossAxisExtent = isHorizontal
        ? context.height
        : maxContentWidth;
    // Once-bound callbacks read live layout parameters so old closures cannot reserve stale widths.
    final layoutParams = useRef<({bool naturalSize, double columnWidth})>((
      naturalSize: pagesAtNaturalSize,
      columnWidth: crossAxisExtent,
    ));
    layoutParams.value = (
      naturalSize: pagesAtNaturalSize,
      columnWidth: crossAxisExtent,
    );
    final lifecycle = useRef(WidgetsBinding.instance.lifecycleState);
    final routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final canPrefetch = useRef(false);
    final useNativePrefetch = !kIsWeb && routeIsCurrent;
    canPrefetch.value =
        useNativePrefetch &&
        (lifecycle.value == null ||
            lifecycle.value == AppLifecycleState.resumed);
    final ReaderScrollAmount scrollAmount =
        ref.watch(readerScrollAmountKeyProvider) ??
        DBKeys.readerScrollAmount.initial;

    final bool autoScrollActive = ref.watch(autoScrollActiveProvider);
    final bool smoothAutoScroll =
        ref.watch(smoothAutoScrollProvider) ?? DBKeys.smoothAutoScroll.initial;
    final int autoScrollIntervalSeconds =
        ref.watch(autoScrollIntervalSecondsProvider) ??
        DBKeys.autoScrollIntervalSeconds.initial;
    // Set around every auto-scroll-driven jump so the manual-scroll listener
    // below doesn't mistake the engine's own motion for a user drag.
    final programmaticScroll = useRef<bool>(false);
    final lastAutoScrollTick = useRef<Duration>(Duration.zero);
    final autoScrollPausedUntil = useRef<Duration>(Duration.zero);
    // Tracked between ScrollStart/ScrollEnd so a touch landing mid-coast can be
    // told from one landing on a still page.
    final stripInMotion = useRef<bool>(false);
    final resizeCorrection = useMemoized(
      () => StripResizeCorrection(
        itemScrollController: itemScrollController,
        scrollOffsetController: scrollOffsetController,
        positionsListener: positionsListener,
        onAdjusting: (adjusting) => programmaticScroll.value = adjusting,
      ),
    );
    useEffect(() => resizeCorrection.dispose, [resizeCorrection]);
    final bool chromeVisible = ref.watch(readerChromeVisibleProvider) ?? false;
    // Holding a finger down scrolls at the auto scroll pace until it lifts.
    final bool holdScrolling = ref.watch(readerHoldScrollingProvider);

    Future<({String path, Size size})> probePage(String url) {
      final key = serverImageRequest(ref, url).cacheKey;
      return pageProbes.value.putIfAbsent(key, () async {
        try {
          final path = await serverPageFilePath(ref, url);
          return (path: path, size: await dimensions.read(key, path));
        } finally {
          unawaited(pageProbes.value.remove(key));
        }
      });
    }

    // Reserve nearby extents from encoded dimensions without decoding another image into the cache.
    Future<void> cachePageExtent(String url) async {
      if (pageHeights.value.containsKey(url)) return;
      final (:size, path: _) = await probePage(url);
      if (!context.mounted || size.isEmpty) return;
      final layout = layoutParams.value;
      final cross = isHorizontal ? size.height : size.width;
      final main = isHorizontal ? size.width : size.height;
      final renderedCross = layout.naturalSize
          ? math.min(cross, layout.columnWidth)
          : layout.columnWidth;
      // Keep the actual measured extent if a visible page finished before the probe.
      pageHeights.value.putIfAbsent(url, () => renderedCross * main / cross);
    }

    // A seek replaces the queued range. Let the current file request finish before starting another.
    void prefetchPagesFrom(int startGlobalIndex) {
      if (!canPrefetch.value) return;
      prefetchAnchor.value = startGlobalIndex;
      if (prefetchInProgress.value) return;
      prefetchInProgress.value = true;
      unawaited(
        Future(() async {
          try {
            while (context.mounted && canPrefetch.value) {
              final anchor = prefetchAnchor.value;
              if (anchor == null) break;
              prefetchAnchor.value = null;
              final loaded = loadedRef.value;
              final total = InfinityContinuousUtils.getTotalPages(loaded);
              if (total == 0) continue;
              final start = anchor.clamp(0, total - 1);
              final ahead = pagesAheadRef.value;
              final indices = <int>[
                for (var i = start; i < total && i <= start + ahead; i++) i,
                for (var i = start - 1; i >= 0 && i >= start - 2; i--) i,
              ];
              // Pages no longer ahead stop being translated.
              final wanted = {
                for (final i in indices)
                  if (i >= start) ?_locate(i, loaded)?.imageUrl,
              };
              preparedPages.value.removeWhere((url, cancel) {
                if (wanted.contains(url)) return false;
                cancel();
                return true;
              });
              for (final index in indices) {
                if (!context.mounted ||
                    !canPrefetch.value ||
                    prefetchAnchor.value != null) {
                  break;
                }
                final page = _locate(index, loaded);
                if (page == null) continue;
                try {
                  await cachePageExtent(page.imageUrl);
                  // Translated ahead too, when translation is on.
                  if (index >= start &&
                      context.mounted &&
                      !preparedPages.value.containsKey(page.imageUrl)) {
                    final (:path, size: _) = await probePage(page.imageUrl);
                    if (context.mounted) {
                      preparedPages.value[page.imageUrl] =
                          prepareTranslatedPage(
                            context,
                            ref,
                            imageUrl: page.imageUrl,
                            file: path,
                            ahead: index - start,
                          );
                    }
                  }
                } catch (_) {
                  // The visible page can still load or be retried normally.
                }
              }
            }
          } finally {
            prefetchInProgress.value = false;
          }
        }),
      );
    }

    int currentGlobalIndex() {
      var cumulative = 0;
      for (final c in loadedRef.value) {
        if (c.chapterId == currentVisibleChapter.value.id) {
          return cumulative + currentChapterPageIndex.value;
        }
        cumulative += c.pages.pages.length;
      }
      return currentChapterPageIndex.value;
    }

    useEffect(() {
      if (useNativePrefetch) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) prefetchPagesFrom(currentGlobalIndex());
        });
      }
      return null;
    }, [useNativePrefetch]);
    useOnAppLifecycleStateChange((_, state) {
      lifecycle.value = state;
      canPrefetch.value =
          useNativePrefetch && state == AppLifecycleState.resumed;
      if (canPrefetch.value) prefetchPagesFrom(currentGlobalIndex());
    });
    useEffect(() {
      return () => adjustIdleTimer.value?.cancel();
    }, const []);

    // Suppress neighbour loading while a programmatic jump settles.
    void markScrollAdjusting() {
      isAdjustingScroll.value = true;
      adjustIdleTimer.value?.cancel();
      adjustIdleTimer.value = Timer(const Duration(milliseconds: 350), () {
        isAdjustingScroll.value = false;
        positionListener.value?.call();
      });
    }

    void jumpToIndex({required int index, double alignment = 0}) {
      if (!itemScrollController.isAttached) return;
      itemScrollController.jumpTo(index: index, alignment: alignment);
      // Reseed decode order after a seek so newly visible strips do not resize on landing.
      prefetchPagesFrom(index);
    }

    // Pages above the visible ones that resize only shift the strip by their
    // size change; correcting that keeps the fling going, where an indexed
    // jump rebuilt every page and stopped it.
    void preservePositionOnResize(int resizedIndex, double delta) =>
        resizeCorrection.onResize(resizedIndex, delta);

    // A phone that folds, unfolds or turns, or a new page width, lays every
    // page out at another size. The line at the top of the screen stays there.
    final lastLayoutKey = useRef<(WebtoonScaleType, double)?>(null);
    // Kept until the strip is back in place, so a second change on the way
    // still aims for where the reader was.
    final heldPlace = useRef<_StripPlace?>(null);
    final layoutChanges = useRef(0);

    _StripPlace? topPlace() {
      final loaded = loadedRef.value;
      ItemPosition? top;
      for (final item in positionsListener.itemPositions.value) {
        if (item.itemTrailingEdge <= 0) continue;
        if (top == null || item.index < top.index) top = item;
      }
      if (top == null || !itemScrollController.isAttached) return null;
      final page = _locate(top.index, loaded);
      if (page == null) return null;
      final viewport = scrollOffsetController.position.viewportDimension;
      final itemExtent = (top.itemTrailingEdge - top.itemLeadingEdge) * viewport;
      final pageExtent = pageHeights.value[page.imageUrl] ?? itemExtent;
      // The chapter's name above the first page keeps its own size.
      final above = top.index == 0 ? startMarkerExtent.value : 0.0;
      final into = -top.itemLeadingEdge * viewport - above;
      final fraction = pageExtent > 0
          ? (into / pageExtent).clamp(0.0, 1.0)
          : 0.0;
      return (
        imageUrl: page.imageUrl,
        fraction: fraction,
        beside: into - fraction * pageExtent,
        markers: itemExtent - pageExtent,
      );
    }

    void restorePlace(int change, int framesLeft) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || change != layoutChanges.value) return;
        final place = heldPlace.value;
        if (place == null) return;
        // Looked up again: a chapter loaded before this one shifts the index.
        final index = _indexOfPage(place.imageUrl, loadedRef.value);
        final attached = itemScrollController.isAttached;
        ItemPosition? item;
        if (attached) {
          for (final position in positionsListener.itemPositions.value) {
            if (position.index == index) item = position;
          }
        }
        var settled = !attached || index < 0;
        if (!settled && item == null) {
          jumpToIndex(index: index);
        } else if (item != null) {
          final position = scrollOffsetController.position;
          final viewport = position.viewportDimension;
          final itemExtent =
              (item.itemTrailingEdge - item.itemLeadingEdge) * viewport;
          final pageExtent =
              pageHeights.value[place.imageUrl] ??
              math.max(0.0, itemExtent - place.markers);
          final above = index == 0 ? startMarkerExtent.value : 0.0;
          final shift =
              item.itemLeadingEdge * viewport +
              above +
              place.fraction * pageExtent +
              place.beside;
          final double target = math.max(
            position.minScrollExtent,
            math.min(position.pixels + shift, position.maxScrollExtent),
          );
          settled = (target - position.pixels).abs() <= 1;
          if (!settled) {
            programmaticScroll.value = true;
            position.jumpTo(target);
            programmaticScroll.value = false;
          }
        }
        if (settled || framesLeft == 0) {
          heldPlace.value = null;
          resizeCorrection.paused = false;
          prefetchPagesFrom(currentGlobalIndex());
        } else {
          restorePlace(change, framesLeft - 1);
          WidgetsBinding.instance.scheduleFrame();
        }
      });
    }

    useEffect(() {
      final key = (scaleType, crossAxisExtent);
      final previous = lastLayoutKey.value;
      lastLayoutKey.value = key;
      if (previous == null || previous == key) return null;
      // Read before the new layout: these are still the old positions.
      heldPlace.value ??= topPlace();
      final (oldScale, oldCross) = previous;
      if (pagesAtNaturalSize ||
          oldScale == WebtoonScaleType.originalSize ||
          oldCross <= 0) {
        pageHeights.value.clear();
      } else {
        final ratio = crossAxisExtent / oldCross;
        pageHeights.value.updateAll((_, extent) => extent * ratio);
      }
      markScrollAdjusting();
      if (heldPlace.value == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) prefetchPagesFrom(currentGlobalIndex());
        });
        return null;
      }
      resizeCorrection.paused = true;
      final change = ++layoutChanges.value;
      // The list reports its new positions after this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        restorePlace(change, 6);
        WidgetsBinding.instance.scheduleFrame();
      });
      return null;
    }, [scaleType, crossAxisExtent]);

    Future<void> loadNextChapter(ChapterDto next) async {
      if (loadingNext.value || hasReachedEnd.value) return;
      if (loadedRef.value.any((e) => e.chapterId == next.id)) return;
      loadingNext.value = true;
      try {
        // Hold the autoDispose neighbour provider until fetch completion so timeout retries can reuse its result.
        final sub = ref.listenManual(
          chapterPagesProvider(chapterId: next.id),
          (_, _) {},
        );
        final fetch = ref.read(chapterPagesProvider(chapterId: next.id).future);
        // Release the hold when the FETCH ends, not when the timeout fires —
        // a late result must still land in the cache for the next attempt.
        fetch.whenComplete(sub.close).ignore();
        final ChapterPagesDto? pages;
        try {
          pages = await fetch.timeout(const Duration(seconds: 15));
        } on TimeoutException {
          return;
        }
        if (pages == null) {
          ref.invalidate(chapterPagesProvider(chapterId: next.id));
          return;
        }
        if (loadedRef.value.any((e) => e.chapterId == next.id)) return;
        loadedRef.value = loadedChapters.value = [
          ...loadedRef.value,
          (pages: pages, chapter: ownChapterRow(ref, next), chapterId: next.id),
        ];
        prefetchPagesFrom(currentGlobalIndex());
      } catch (_) {
        // Invalidate transient failures so the next gesture can retry.
        ref.invalidate(chapterPagesProvider(chapterId: next.id));
      } finally {
        loadingNext.value = false;
      }
    }

    Future<void> loadPreviousChapter(ChapterDto prev) async {
      if (loadingPrevious.value || hasReachedStart.value) return;
      if (loadedRef.value.any((e) => e.chapterId == prev.id)) return;
      loadingPrevious.value = true;
      try {
        final sub = ref.listenManual(
          chapterPagesProvider(chapterId: prev.id),
          (_, _) {},
        );
        final fetch = ref.read(chapterPagesProvider(chapterId: prev.id).future);
        fetch.whenComplete(sub.close).ignore();
        final ChapterPagesDto? pages;
        try {
          pages = await fetch.timeout(const Duration(seconds: 15));
        } on TimeoutException {
          return;
        }
        if (pages == null) {
          ref.invalidate(chapterPagesProvider(chapterId: prev.id));
          return;
        }
        if (loadedRef.value.any((e) => e.chapterId == prev.id)) return;

        final newPageCount = pages.pages.length;

        // Keep unclamped anchor depth; jumpTo supports only [0, 1] alignment, so restore pixel depth separately.
        final positions = positionsListener.itemPositions.value.toList()
          ..sort((a, b) => a.itemLeadingEdge.compareTo(b.itemLeadingEdge));
        int? anchorIndex;
        double anchorLeadingEdge = 0.0;
        for (final p in positions) {
          if (p.itemTrailingEdge > 0) {
            anchorIndex = p.index;
            anchorLeadingEdge = p.itemLeadingEdge;
            break;
          }
        }
        anchorIndex ??= positions.isNotEmpty ? positions.first.index : null;
        double intoAnchorPixels = 0;
        double anchorAlignment = 0;
        try {
          final viewport = scrollOffsetController.position.viewportDimension;
          if (anchorLeadingEdge < 0) {
            intoAnchorPixels = -anchorLeadingEdge * viewport;
          }
          // The first page loses the name above it to the separator between
          // the chapters; the page itself stays where it is.
          if (anchorIndex == 0) {
            final intoPage = intoAnchorPixels - startMarkerExtent.value;
            intoAnchorPixels = math.max(0, intoPage);
            anchorAlignment = (math.max(0, -intoPage) / viewport).clamp(0, 1);
          }
        } catch (_) {}

        loadedRef.value = loadedChapters.value = [
          (pages: pages, chapter: ownChapterRow(ref, prev), chapterId: prev.id),
          ...loadedRef.value,
        ];
        // Prepending shifts indices, invalidating the previous direction sample.
        lastTop.value = null;

        // Re-anchor the shifted item first, then restore its pixel depth after layout settles.
        if (anchorIndex != null) {
          final target = anchorIndex + newPageCount;
          // Guard the re-anchor jump too: its settle motion must not be read
          // as a scroll back to the top that prepends yet another chapter.
          markScrollAdjusting();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            jumpToIndex(index: target, alignment: anchorAlignment);
            if (intoAnchorPixels > 0) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                try {
                  final pos = scrollOffsetController.position;
                  pos.jumpTo(
                    (pos.pixels + intoAnchorPixels).clamp(
                      pos.minScrollExtent,
                      pos.maxScrollExtent,
                    ),
                  );
                } catch (_) {}
              });
            }
          });
        }
      } catch (_) {
        // Invalidate transient failures so the next gesture can retry.
        ref.invalidate(chapterPagesProvider(chapterId: prev.id));
      } finally {
        loadingPrevious.value = false;
      }
    }

    useEffect(() {
      void listener() {
        // Ignore jump-settling positions and clear the direction sample before resuming edge handling.
        if (isAdjustingScroll.value) {
          lastTop.value = null;
          return;
        }

        final loaded = loadedRef.value;
        final total = InfinityContinuousUtils.getTotalPages(loaded);
        if (total <= 0) return;

        final positions = positionsListener.itemPositions.value
            .where((p) => p.itemTrailingEdge > 0 && p.itemLeadingEdge < 1)
            .toList();
        if (positions.isEmpty) return;

        double afterEnd = 0;
        if (suggestionsExtent.value > 0) {
          try {
            afterEnd =
                suggestionsExtent.value /
                scrollOffsetController.position.viewportDimension;
          } catch (_) {} // Not laid out yet.
        }
        // The last page wins once its bottom reaches the viewport so short trailing pages can complete.
        final globalIdx = InfinityContinuousUtils.selectCurrentIndex(
          positions,
          total,
          minVisibleAreaThreshold:
              InfinityContinuousConfig.minVisibleAreaThreshold,
          afterEnd: afterEnd,
        );
        if (globalIdx == null) return;

        int cumulative = 0;
        for (final ch in loaded) {
          final count = ch.pages.pages.length;
          if (globalIdx >= cumulative && globalIdx < cumulative + count) {
            final rel = globalIdx - cumulative;
            final pageChanged =
                currentChapterPageIndex.value != rel ||
                currentVisibleChapter.value.id != ch.chapter.id;
            if (pageChanged) {
              currentChapterPageIndex.value = rel;
              prefetchPagesFrom(globalIdx);
            }
            if (currentVisibleChapter.value.id != ch.chapter.id) {
              final prevId = lastVisibleChapterId.value;
              final prevPos = loaded.indexWhere((e) => e.chapterId == prevId);
              final newPos = loaded.indexWhere(
                (e) => e.chapterId == ch.chapter.id,
              );
              currentVisibleChapter.value = ch.chapter;
              lastVisibleChapterId.value = ch.chapter.id;
              if (prevPos >= 0 && newPos > prevPos) {
                progress.finish(prevId);
              }
            }
            break;
          }
          cumulative += count;
        }

        // Load neighbours only toward the scroll direction, using a visibility floor to ignore grazed page edges.
        final strictlyVisible = positions
            .where(
              (p) =>
                  InfinityContinuousUtils.calculateVisibleArea(p) >=
                  InfinityContinuousConfig.boundaryVisibleAreaThreshold,
            )
            .toList();
        final boundaryPositions = strictlyVisible.isNotEmpty
            ? strictlyVisible
            : positions;
        final minIdx = boundaryPositions
            .map((p) => p.index)
            .reduce((a, b) => a < b ? a : b);
        final maxIdx = boundaryPositions
            .map((p) => p.index)
            .reduce((a, b) => a > b ? a : b);

        final top = positions.reduce((a, b) => a.index <= b.index ? a : b);
        final prevTop = lastTop.value;
        lastTop.value = (index: top.index, edge: top.itemLeadingEdge);
        bool scrollingUp = false;
        bool scrollingDown = false;
        if (prevTop != null) {
          // Measure direction thresholds in pixels so viewport size cannot turn layout jitter into scrolling.
          double viewportHeight = 0;
          try {
            viewportHeight = scrollOffsetController.position.viewportDimension;
          } catch (_) {
            // Not laid out yet — fall back to a small-but-safe fraction.
          }
          final double eps = viewportHeight > 0
              ? InfinityContinuousConfig.boundaryScrollDirectionEpsilonPx /
                    viewportHeight
              : 0.03;
          if (top.index < prevTop.index) {
            scrollingUp = true;
          } else if (top.index > prevTop.index) {
            scrollingDown = true;
          } else if (top.itemLeadingEdge > prevTop.edge + eps) {
            // top page slid down the screen → content moved down → up-scroll
            scrollingUp = true;
          } else if (top.itemLeadingEdge < prevTop.edge - eps) {
            scrollingDown = true;
          }
        }

        if (scrollingDown && maxIdx >= total - 2) {
          final pair = nextPrevChapterPair.value;
          final next = pair?.first;
          if (next != null) {
            loadNextChapter(next);
          } else if (pair != null && !hasReachedEnd.value) {
            // The list resolved and there is genuinely no next chapter — the
            // only state that may latch the end (a null pair just means the
            // chapter list hasn't loaded yet).
            hasReachedEnd.value = true;
          }
        }
        // The chapter before waits for a pull past the top (see
        // edgeAwareList): reaching the first page, or the page settling as
        // its image sizes, loaded it before the reader asked.
        if (scrollingUp && minIdx <= 0) {
          final pair = nextPrevChapterPair.value;
          if (pair != null && pair.second == null && !hasReachedStart.value) {
            hasReachedStart.value = true;
          }
        }
      }

      positionListener.value = listener;
      positionsListener.itemPositions.addListener(listener);
      return () {
        positionListener.value = null;
        positionsListener.itemPositions.removeListener(listener);
      };
    }, const []);

    void jumpToChapterRelative(int chapterIdx) {
      final globalIndex =
          InfinityContinuousUtils.convertChapterIndexToGlobalIndex(
            chapterIdx,
            loadedChapters.value,
            currentVisibleChapter.value.id,
          );
      if (globalIndex < 0) return;
      if (!itemScrollController.isAttached) return;
      final wasAdjusting = isAdjustingScroll.value;
      currentChapterPageIndex.value = chapterIdx;
      // Jump before background decoding so neighbour loads cannot shift the pending target indices.
      markScrollAdjusting();
      lastTop.value = null;
      final position = scrollOffsetController.position;
      if (!wasAdjusting &&
          position.hasContentDimensions &&
          !position.isScrollingNotifier.value) {
        for (final item in positionsListener.itemPositions.value) {
          if (item.index != globalIndex) continue;
          final target =
              position.pixels +
              item.itemLeadingEdge * position.viewportDimension;
          if (target >= position.minScrollExtent &&
              target <= position.maxScrollExtent) {
            // Moving the current viewport keeps existing page elements and
            // decodes alive. Offscreen targets still need an indexed jump.
            if (position.pixels != target) position.jumpTo(target);
            prefetchPagesFrom(globalIndex);
            return;
          }
          break;
        }
      }
      jumpToIndex(index: globalIndex);
    }

    void handlePageNavigation({required bool isNext}) {
      final globalIndex =
          InfinityContinuousUtils.convertChapterIndexToGlobalIndex(
            currentChapterPageIndex.value + (isNext ? 1 : -1),
            loadedChapters.value,
            currentVisibleChapter.value.id,
          );
      if (globalIndex < 0) return;
      if (!itemScrollController.isAttached) return;
      if (animatePageTransitions && !context.reduceMotion) {
        itemScrollController.scrollTo(
          index: globalIndex,
          alignment: 0.0,
          duration: InfinityContinuousConfig.scrollAnimationDuration,
          curve: InfinityContinuousConfig.scrollAnimationCurve,
        );
      } else {
        jumpToIndex(index: globalIndex);
      }
    }

    // False at the strip ends so the caller falls back to page/chapter navigation.
    bool handleViewportScroll({required bool forward}) {
      if (!itemScrollController.isAttached) return false;
      try {
        final ScrollPosition pos = scrollOffsetController.position;
        final double viewport = pos.viewportDimension;
        // Pixels increase toward later items even when the list is reversed.
        final double sign = forward ? 1.0 : -1.0;
        final double offset = viewport * scrollAmount.fraction * sign;
        final double target = (pos.pixels + offset).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if ((target - pos.pixels).abs() <=
            InfinityContinuousConfig.scrollExtentTolerance) {
          // A neighbour chapter still appending must win over chapter navigation.
          if (forward && loadingNext.value) return true;
          if (!forward && loadingPrevious.value) return true;
          return false;
        }
        if (animatePageTransitions && !context.reduceMotion) {
          scrollOffsetController.animateScroll(
            offset: offset,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        } else {
          pos.jumpTo(target);
        }
        return true;
      } catch (_) {
        return false;
      }
    }

    // Auto-scroll pauses for chrome and user drags; resume at the next interval boundary.

    bool atLastLoadedPage() =>
        hasReachedEnd.value &&
        currentGlobalIndex() >=
            InfinityContinuousUtils.getTotalPages(loadedChapters.value) - 1;

    void onAutoScrollTick(Duration elapsed) {
      if (!itemScrollController.isAttached) return;
      final dtMs = (elapsed - lastAutoScrollTick.value).inMilliseconds;
      lastAutoScrollTick.value = elapsed;
      if (dtMs <= 0) return;
      if (elapsed < autoScrollPausedUntil.value) return;
      try {
        final pos = scrollOffsetController.position;
        final interval =
            ref.read(autoScrollIntervalSecondsProvider) ??
            DBKeys.autoScrollIntervalSeconds.initial;
        final delta = autoScrollDelta(
          viewport: pos.viewportDimension,
          intervalSeconds: interval,
          dtMs: dtMs,
        );
        final target = pos.pixels + delta;
        final atEnd = target >= pos.maxScrollExtent;
        if (atEnd && hasReachedEnd.value) {
          ref.read(autoScrollActiveProvider.notifier).stop();
          return;
        }
        programmaticScroll.value = true;
        pos.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      } catch (_) {
      } finally {
        // Always release the programmatic-scroll guard, including when a jump throws.
        programmaticScroll.value = false;
      }
    }

    // Create the ticker once; useSingleTickerProvider permits only one createTicker call per hook.
    final autoScrollTickerProvider = useSingleTickerProvider();
    final autoScrollTicker = useMemoized(
      () => autoScrollTickerProvider.createTicker(onAutoScrollTick),
      const [],
    );

    useEffect(
      () {
        if (routeIsCurrent &&
            (holdScrolling ||
                (autoScrollActive && smoothAutoScroll && !chromeVisible))) {
          lastAutoScrollTick.value = Duration.zero;
          autoScrollPausedUntil.value = Duration.zero;
          if (!autoScrollTicker.isActive) autoScrollTicker.start();
        } else if (autoScrollTicker.isActive) {
          autoScrollTicker.stop();
        }
        return null;
      },
      [
        routeIsCurrent,
        autoScrollActive,
        smoothAutoScroll,
        chromeVisible,
        holdScrolling,
      ],
    );

    useEffect(
      () {
        Timer? timer;
        if (routeIsCurrent &&
            autoScrollActive &&
            !smoothAutoScroll &&
            !chromeVisible) {
          timer = Timer.periodic(Duration(seconds: autoScrollIntervalSeconds), (
            _,
          ) {
            if (stripInMotion.value) return;
            if (atLastLoadedPage()) {
              ref.read(autoScrollActiveProvider.notifier).stop();
              return;
            }
            programmaticScroll.value = true;
            try {
              handlePageNavigation(isNext: true);
            } finally {
              programmaticScroll.value = false;
            }
          });
        }
        return () => timer?.cancel();
      },
      [
        routeIsCurrent,
        autoScrollActive,
        smoothAutoScroll,
        autoScrollIntervalSeconds,
        chromeVisible,
      ],
    );

    // Dispose the shared ticker only on widget teardown, after both mode effects.
    useEffect(() {
      return () {
        if (autoScrollTicker.isActive) autoScrollTicker.stop();
        autoScrollTicker.dispose();
      };
    }, const []);

    // Stop auto-scroll in background so it cannot keep writing progress unseen.
    useEffect(() {
      final listener = AppLifecycleListener(
        onHide: () => ref.read(autoScrollActiveProvider.notifier).stop(),
        onPause: () => ref.read(autoScrollActiveProvider.notifier).stop(),
      );
      return listener.dispose;
    }, const []);

    final total = InfinityContinuousUtils.getTotalPages(loadedChapters.value);

    Widget capWidth(Widget page) {
      final containerExtent = isHorizontal ? context.height : context.width;
      if (crossAxisExtent >= containerExtent) return page;
      return Center(
        child: isHorizontal
            ? SizedBox(height: crossAxisExtent, child: page)
            : SizedBox(width: crossAxisExtent, child: page),
      );
    }

    final atSeriesEnd =
        nextPrevChapterPair.value != null &&
        nextPrevChapterPair.value!.first == null;
    final showSuggestions =
        atSeriesEnd &&
        ref.watch(recommendAfterLastChapterProvider).ifNull(true);
    if (!showSuggestions) suggestionsExtent.value = 0;

    Widget buildSuggestions(BuildContext context) {
      final suggestions = EndOfSeriesSuggestions(
        manga: manga,
        foreground: readerCanvasForeground(
          Scaffold.maybeOf(context)?.widget.backgroundColor ??
              context.theme.scaffoldBackgroundColor,
        ),
        rows: isHorizontal ? 1 : 2,
      );
      return MeasureSize(
        onChange: (size) =>
            suggestionsExtent.value = isHorizontal ? size.width : size.height,
        child: isHorizontal
            ? SizedBox(
                width: math.min(context.width, 480),
                height: crossAxisExtent,
                child: Center(child: SingleChildScrollView(child: suggestions)),
              )
            // Beside the notch in landscape; pages may run under it, covers
            // and their titles may not.
            : SafeArea(top: false, bottom: false, child: suggestions),
      );
    }

    Widget buildEndOfStrip(BuildContext context) {
      final pair = nextPrevChapterPair.value;
      final safeInsets = MediaQuery.viewPaddingOf(context);
      // A null pair means the chapter list hasn't loaded yet.
      final marker = InfinityContinuousChapterSeparator(
        chapterName: loadedChapters.value.last.chapter.name,
        // The next chapter, if any, loads in quietly behind this marker.
        nextChapterName: pair?.first?.name,
        chapterGroup: loadedChapters.value.last.chapter.scanlator,
        nextChapterGroup: pair?.first?.scanlator,
        isChapterStart: false,
        note: atSeriesEnd ? context.l10n.noMoreChaptersAhead : null,
        loadingNext: pair?.first != null && loadingNext.value,
      );
      final suggestions = showSuggestions ? buildSuggestions(context) : null;
      final clearance = isHorizontal
          ? Gap(reverse ? safeInsets.left : safeInsets.right)
          : Consumer(
              builder: (context, ref, _) {
                if (chromeVisible) {
                  return Gap(
                    ref.watch(
                      chromeExtentsProvider.select(
                        (extents) => extents.bottomInset,
                      ),
                    ),
                  );
                }
                // Keep the marker just above the compact page indicator.
                final pageNumberClearance =
                    ref.watch(showPageNumberProvider).ifNull(true)
                    ? MediaQuery.textScalerOf(context).scale(16) + 22
                    : 0.0;
                return Gap(safeInsets.bottom + pageNumberClearance);
              },
            );
      return Flex(
        direction: scrollDirection,
        textDirection: TextDirection.ltr,
        mainAxisSize: MainAxisSize.min,
        children: isHorizontal && reverse
            ? [clearance, ?suggestions, marker]
            : [marker, ?suggestions, clearance],
      );
    }

    Widget buildItem(BuildContext context, int index) {
      final loc = _locate(index, loadedChapters.value);
      final fallbackMainAxisExtent = isHorizontal
          ? mainAxisExtent * InfinityContinuousConfig.horizontalPageWidthRatio
          : mainAxisExtent * InfinityContinuousConfig.verticalPageHeightRatio;
      if (loc == null) {
        return isHorizontal
            ? SizedBox(width: fallbackMainAxisExtent)
            : SizedBox(height: fallbackMainAxisExtent);
      }
      // Reserve measured extent, then sibling average, then one viewport so decode cannot shift earlier pages.
      final measured = pageHeights.value;
      final double? avgExtent = measured.isEmpty
          ? null
          : measured.values.reduce((a, b) => a + b) / measured.length;
      final placeholderExtent =
          measured[loc.imageUrl] ?? avgExtent ?? fallbackMainAxisExtent;
      final fit = isHorizontal ? BoxFit.fitHeight : BoxFit.fitWidth;
      Widget placeholderBox({Widget? child}) => isHorizontal
          ? SizedBox(
              width: placeholderExtent,
              height: double.infinity,
              child: child,
            )
          : SizedBox(
              height: placeholderExtent,
              width: double.infinity,
              child: child,
            );
      Widget loadingPlaceholder([double? progress, VoidCallback? retry]) {
        return placeholderBox(
          child: InViewCenter(
            child: ReaderPageLoader(
              progress: progress,
              pageNumber: _pageNumberAt(index, loadedChapters.value),
              onRetry: retry,
            ),
          ),
        );
      }

      Widget page = ServerImage(
        showReloadButton: true,
        fit: fit,
        appendApiToUrl: false,
        cropBorders: cropBorders,
        // Decode at display size to avoid sampling full-resolution webtoon textures every frame.
        memCacheWidth: isHorizontal
            ? null
            : (crossAxisExtent * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(1, 1 << 20),
        memCacheHeight: isHorizontal
            ? (crossAxisExtent * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(1, 1 << 20)
            : null,
        imageUrl: loc.imageUrl,
        progressRetryBuilder: (_, progress, retry) =>
            loadingPlaceholder(progress.progress, retry),
        imageBuilder: (context, imageProvider) => HookBuilder(
          builder: (context) {
            // Turning sharpening on or off keeps the page on screen until its
            // new version is ready, instead of the loading placeholder.
            final shown = useRef(false);
            final dpr = MediaQuery.devicePixelRatioOf(context);
            final (image: page, :level) = useSharpenedPage(
              imageProvider,
              sharpen,
              scaleOf: (pixels) {
                final side = isHorizontal ? pixels.height : pixels.width;
                if (side <= 0) return 1;
                // At natural size a page narrower than the strip keeps its
                // own width in points.
                final shownSide = pagesAtNaturalSize
                    ? math.min(crossAxisExtent, side)
                    : crossAxisExtent;
                return shownSide * dpr / side;
              },
            );
            void reportSharpness({required bool drawn, required bool shown}) =>
                reportPageSharpness(
                  context,
                  loc.imageUrl,
                  level: level,
                  image: page,
                  drawn: drawn,
                  shown: shown,
                );
            final image = Image(
              image: page,
              gaplessPlayback: true,
              fit: pagesAtNaturalSize ? BoxFit.scaleDown : fit,
              width: pagesAtNaturalSize
                  ? null
                  : (isHorizontal ? null : double.infinity),
              height: pagesAtNaturalSize
                  ? null
                  : (isHorizontal ? double.infinity : null),
              // Deleted offline files need stable-extent placeholders when the user scrolls back.
              errorBuilder: (context, error, stackTrace) {
                reportSharpness(drawn: false, shown: false);
                return placeholderBox(
                  child: InViewCenter(
                    child: Icon(
                      FluentIcons.image_off_24_regular,
                      color: context.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
              // Reserve offline page extent until decode; file:// bypasses the network progress placeholder.
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                reportSharpness(
                  drawn: frame != null || wasSynchronouslyLoaded,
                  shown: shown.value,
                );
                if (frame == null && !wasSynchronouslyLoaded && !shown.value) {
                  return loadingPlaceholder();
                }
                shown.value = true;
                // Measure decoded images only so re-entry reserves real extent rather than placeholder size.
                return MeasureSize(
                  onChange: (size) {
                    final extent = isHorizontal ? size.width : size.height;
                    if (extent <= 0) return;
                    pageHeights.value[loc.imageUrl] = extent;
                  },
                  child: child,
                );
              },
            );
            // Center loosens cross-axis constraints so scaleDown can shrink to native size.
            if (pagesAtNaturalSize) return Center(child: image);
            return PageTranslationOverlay(
              imageUrl: loc.imageUrl,
              imageProvider: imageProvider,
              fit: fit,
              child: image,
            );
          },
        ),
      );
      // Local mode's online pages download on demand in the shared reader.
      page = LocalPageGate(
        url: loc.imageUrl,
        loading: loadingPlaceholder(),
        failed: (_) => placeholderBox(
          child: InViewCenter(
            child: ReaderPageError(
              pageNumber: _pageNumberAt(index, loadedChapters.value),
            ),
          ),
        ),
        child: page,
      );
      if (splitTallImages) {
        final cacheKey = serverImageRequest(ref, loc.imageUrl).cacheKey;
        page = TallPageImage(
          key: ValueKey(cacheKey),
          cacheKey: cacheKey,
          pageUrl: loc.imageUrl,
          probe: () => probePage(loc.imageUrl),
          limit: textureLimit,
          crossAxisExtent: crossAxisExtent,
          horizontal: isHorizontal,
          naturalSize: pagesAtNaturalSize,
          placeholder: loadingPlaceholder(),
          stripLoading: InViewCenter(
            child: ReaderPageLoader(
              pageNumber: _pageNumberAt(index, loadedChapters.value),
            ),
          ),
          onSize: (size) {
            final extent = isHorizontal ? size.width : size.height;
            if (extent > 0) pageHeights.value[loc.imageUrl] = extent;
          },
          sharpen: sharpen,
          // Strips are not cropped, and beside each other a page shrinks to
          // the screen's height: those pages stay whole.
          splitLongPages: !cropBorders && !isHorizontal,
          // As far ahead as the strip itself keeps pages (see cacheExtent).
          screensAhead: lightDevice ? 1 : 2,
          fallback: page,
        );
      }
      page = MeasureSize(
        key: ValueKey(loc.imageUrl),
        onResize: (oldSize, newSize) => preservePositionOnResize(
          index,
          isHorizontal
              ? newSize.width - oldSize.width
              : newSize.height - oldSize.height,
        ),
        child: page,
      );
      // The chapter's name stays above its first page until it is scrolled
      // away, as it stood there while the chapter loaded.
      final startOfStrip = index == 0 && !isHorizontal
          ? MeasureSize(
              onChange: (size) => startMarkerExtent.value = size.height,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ReaderChapterStartLabel(
                    chapterName: loadedChapters.value.first.chapter.name,
                    loadingPrevious: loadingPrevious.value,
                  ),
                  // The page starts under the top bar's link line.
                  Gap(ReaderChapterStartLabel.pageGap(context)),
                ],
              ),
            )
          : null;
      final endOfStrip = index == total - 1 ? buildEndOfStrip(context) : null;
      if (startOfStrip == null && endOfStrip == null) return page;
      return Flex(
        direction: scrollDirection,
        textDirection: TextDirection.ltr,
        mainAxisSize: MainAxisSize.min,
        children: reverse
            ? [?endOfStrip, page, ?startOfStrip]
            : [?startOfStrip, page, ?endOfStrip],
      );
    }

    // Only continuousVertical exposes gaps; horizontal legacy modes use the webtoon no-gap default.
    final pageGap = effectiveReaderMode == ReaderMode.continuousVertical
        ? const Gap(kLongStripPageGap)
        : const SizedBox.shrink();

    Widget buildSeparator(BuildContext context, int index) {
      if (loadedChapters.value.length <= 1) return pageGap;
      if (!InfinityContinuousUtils.isChapterBoundary(
        index,
        loadedChapters.value,
      )) {
        return pageGap;
      }
      final info = InfinityContinuousChapterSeparator.getSeparatorInfo(
        index,
        loadedChapters.value,
      );
      if (info == null) return pageGap;
      return InfinityContinuousChapterSeparator(
        chapterName: info.chapterName,
        nextChapterName: info.nextChapterName,
        chapterGroup: info.chapterGroup,
        nextChapterGroup: info.nextChapterGroup,
        isChapterStart: info.isChapterStart,
        alwaysShow: alwaysShowTransition,
        gapCount: info.gapCount,
      );
    }

    final positionedList = ScrollablePositionedList.separated(
      itemScrollController: itemScrollController,
      itemPositionsListener: positionsListener,
      scrollOffsetController: scrollOffsetController,
      initialScrollIndex: initialChapterPageIndex,
      scrollDirection: scrollDirection,
      reverse: reverse,
      itemCount: total,
      // Pages are drawn two screens ahead, so a fast fling finds them
      // decoded instead of flashing a placeholder. A device with little
      // memory keeps one screen; indexed jumps rebuild both buffers.
      cacheExtent: !kIsWeb && (isAndroidRuntime || Platform.isIOS)
          ? mainAxisExtent * (lightDevice ? 1 : 2)
          : null,
      minCacheExtent: isHorizontal
          ? context.width * InfinityContinuousConfig.horizontalCacheMultiplier
          : context.height * InfinityContinuousConfig.verticalCacheMultiplier,
      itemBuilder: (context, index) => capWidth(buildItem(context, index)),
      separatorBuilder: (context, index) =>
          capWidth(buildSeparator(context, index)),
    );

    // User drags yield until the next interval; exclude guarded programmatic jumps.
    final autoScrollAwareList = NotificationListener<UserScrollNotification>(
      onNotification: (notification) {
        if (!programmaticScroll.value &&
            notification.direction != ScrollDirection.idle &&
            ref.read(autoScrollActiveProvider)) {
          autoScrollPausedUntil.value = autoScrollResumeAt(
            lastAutoScrollTick.value,
            autoScrollIntervalSeconds,
          );
        }
        return false;
      },
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          stripInMotion.value = false;
          return false;
        },
        child: NotificationListener<ScrollStartNotification>(
          onNotification: (_) {
            if (!programmaticScroll.value) stripInMotion.value = true;
            return false;
          },
          child: resizeCorrection.wrap(positionedList),
        ),
      ),
    );

    // Clamped drags emit no position change; use accumulated overscroll with cooldown to trigger boundary loads.
    final edgeAwareList = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (isAdjustingScroll.value || programmaticScroll.value) return false;
        // iOS bounces at the edges and reports no overscroll: a drag that
        // pulls the first page this far below the top asks for the chapter
        // before.
        if (notification is ScrollUpdateNotification &&
            notification.dragDetails != null) {
          final metrics = notification.metrics;
          if (metrics.pixels < metrics.minScrollExtent - 56) {
            final prev = nextPrevChapterPair.value?.second;
            final now = DateTime.now();
            if (prev != null &&
                (lastEdgeAttemptAt.value == null ||
                    now.difference(lastEdgeAttemptAt.value!) >=
                        edgeAttemptCooldown)) {
              lastEdgeAttemptAt.value = now;
              loadPreviousChapter(prev);
            }
          }
          return false;
        }
        if (notification is! OverscrollNotification) return false;
        final n = notification;
        final now = DateTime.now();
        // A pause resets the pull: separate gestures don't add up.
        if (lastEdgeOverscrollAt.value == null ||
            now.difference(lastEdgeOverscrollAt.value!) >
                const Duration(milliseconds: 800)) {
          edgeOverscrollAccum.value = 0;
        }
        lastEdgeOverscrollAt.value = now;
        edgeOverscrollAccum.value += n.overscroll;
        // Both ends want a deliberate pull.
        if (edgeOverscrollAccum.value.abs() < 48) return false;
        if (lastEdgeAttemptAt.value != null &&
            now.difference(lastEdgeAttemptAt.value!) < edgeAttemptCooldown) {
          return false;
        }
        final positions = positionsListener.itemPositions.value;
        if (positions.isEmpty) return false;
        var minIdx = positions.first.index;
        var maxIdx = positions.first.index;
        for (final p in positions) {
          if (p.index < minIdx) minIdx = p.index;
          if (p.index > maxIdx) maxIdx = p.index;
        }
        if (edgeOverscrollAccum.value < 0 && minIdx <= 0) {
          final prev = nextPrevChapterPair.value?.second;
          if (prev != null) {
            lastEdgeAttemptAt.value = now;
            edgeOverscrollAccum.value = 0;
            loadPreviousChapter(prev);
          }
        } else if (edgeOverscrollAccum.value > 0 &&
            maxIdx >=
                InfinityContinuousUtils.getTotalPages(loadedRef.value) - 1) {
          final next = nextPrevChapterPair.value?.first;
          if (next != null) {
            lastEdgeAttemptAt.value = now;
            edgeOverscrollAccum.value = 0;
            loadNextChapter(next);
          }
        }
        return false;
      },
      child: autoScrollAwareList,
    );

    final mouseScrollSpeed =
        ref.watch(readerMouseScrollSpeedKeyProvider) ??
        DBKeys.readerMouseScrollSpeed.initial;
    final wheelAware = isMouseWheelRuntime
        ? MouseWheelSpeed(
            speed: mouseScrollSpeed,
            axis: scrollDirection,
            reverse: reverse,
            positionOf: () => scrollOffsetController.position,
            child: edgeAwareList,
          )
        : edgeAwareList;

    // Pointer-down is the last moment the fling is still live before the drag
    // cancels it, so the arrest decision is snapshotted here.
    final flingAwareChild = Listener(
      onPointerDown: (_) {
        final arrests = stripInMotion.value && !programmaticScroll.value;
        final gate = ref.read(readerTapArrestsFlingProvider.notifier);
        if (gate.state != arrests) gate.state = arrests;
      },
      child: wheelAware,
    );

    final zoomable = AppUtils.wrapOn(
      !kIsWeb &&
              (Platform.isAndroid || Platform.isIOS) &&
              (isPinchToZoomEnabled || isDoubleTapZoomEnabled)
          ? (Widget child) => ReaderZoomView(
              controller: zoomScrollController,
              scrollAxis: scrollDirection,
              reverse: reverse,
              maxScale: InfinityContinuousConfig.maxZoomScale,
              minScale: isZoomOutDisabled ? 1 : 0.5,
              pinchEnabled: isPinchToZoomEnabled,
              doubleTapToZoom: isDoubleTapZoomEnabled,
              onScaleChanged: (scale) {
                final notifier = ref.read(readerIsZoomedInProvider.notifier);
                final zoomed = scale > 1.01;
                if (notifier.state != zoomed) notifier.state = zoomed;
              },
              child: child,
            )
          : null,
      flingAwareChild,
    );
    final visibleChapterId = currentVisibleChapter.value.id;
    // One tree either way, so the switch never rebuilds the open strip.
    final child = Stack(
      fit: StackFit.passthrough,
      children: [
        zoomable,
        if (ref.watch(scrollIndicatorProvider).ifNull())
          Positioned.fill(
            child: StripScrollIndicator(
              positions: positionsListener,
              axis: scrollDirection,
              reverse: reverse,
              firstPage:
                  InfinityContinuousUtils.convertChapterIndexToGlobalIndex(
                    0,
                    loadedChapters.value,
                    visibleChapterId,
                  ),
              pageCount: loadedById(visibleChapterId)?.pages.pages.length ?? 0,
            ),
          ),
      ],
    );

    final visibleChapter = currentVisibleChapter.value;
    final visibleChapterPages = InfinityContinuousUtils.createChapterPagesDto(
      loadedChapters.value,
      visibleChapter,
      chapterPages,
    );
    // The viewport already updates after scrolls and jumps. Keep its widget
    // stable when only the controls need to display a new page index.
    return ValueListenableBuilder<int>(
      valueListenable: currentChapterPageIndex,
      child: child,
      builder: (context, pageIndex, viewport) => ReaderWrapper(
        readerScanlatorGroup: readerScanlatorGroup,
        scrollDirection: scrollDirection,
        chapterPages: visibleChapterPages,
        chapter: visibleChapter,
        manga: manga,
        showReaderLayoutAnimation: showReaderLayoutAnimation,
        currentIndex: pageIndex,
        effectiveReaderMode: effectiveReaderMode,
        onChanged: jumpToChapterRelative,
        onPrevious: () => handlePageNavigation(isNext: false),
        onNext: () => handlePageNavigation(isNext: true),
        onViewportScrollForward: () => handleViewportScroll(forward: true),
        onViewportScrollBackward: () => handleViewportScroll(forward: false),
        // Use the shared jump path to keep page index, prefetch, and scroll-adjust guards in sync.
        onJumpToFirst: () => jumpToChapterRelative(0),
        onJumpToLast: () => jumpToChapterRelative(
          (loadedById(visibleChapter.id)?.pages.pages.length ??
                  chapterPages.pages.length) -
              1,
        ),
        onToggleAutoScroll: () =>
            ref.read(autoScrollActiveProvider.notifier).toggle(),
        onAutoScrollFaster: () {
          final cur =
              ref.read(autoScrollIntervalSecondsProvider) ??
              DBKeys.autoScrollIntervalSeconds.initial;
          ref
              .read(autoScrollIntervalSecondsProvider.notifier)
              .update((cur - 1).clamp(1, 30));
        },
        onAutoScrollSlower: () {
          final cur =
              ref.read(autoScrollIntervalSecondsProvider) ??
              DBKeys.autoScrollIntervalSeconds.initial;
          ref
              .read(autoScrollIntervalSecondsProvider.notifier)
              .update((cur + 1).clamp(1, 30));
        },
        child: viewport!,
      ),
    );
  }
}

class _PageLoc {
  const _PageLoc(this.imageUrl);
  final String imageUrl;
}

/// One-based page number within its chapter, for the loading caption.
int? _pageNumberAt(int globalIndex, List<_LoadedChapter> loaded) {
  int cumulative = 0;
  for (final entry in loaded) {
    final n = entry.pages.pages.length;
    if (globalIndex < cumulative + n) return globalIndex - cumulative + 1;
    cumulative += n;
  }
  return null;
}

/// A line of the strip: [fraction] of the way down one page, plus [beside]
/// pixels when it lies above or below that page, in what its item shows next
/// to it. [markers] is how much of the item is not the page.
typedef _StripPlace = ({
  String imageUrl,
  double fraction,
  double beside,
  double markers,
});

int _indexOfPage(String imageUrl, List<_LoadedChapter> loaded) {
  var before = 0;
  for (final entry in loaded) {
    final index = entry.pages.pages.indexOf(imageUrl);
    if (index >= 0) return before + index;
    before += entry.pages.pages.length;
  }
  return -1;
}

_PageLoc? _locate(int globalIndex, List<_LoadedChapter> loaded) {
  int cumulative = 0;
  for (final entry in loaded) {
    final n = entry.pages.pages.length;
    if (globalIndex < cumulative + n) {
      return _PageLoc(entry.pages.pages[globalIndex - cumulative]);
    }
    cumulative += n;
  }
  return null;
}
