// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/server_image.dart';
import '../../../../../offline/data/offline_download_providers.dart';
import '../../../../../settings/presentation/incognito/incognito_mode.dart';
import '../../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../../../settings/presentation/reader/widgets/reader_mouse_scroll_speed_slider/reader_mouse_scroll_speed_slider.dart';
import '../../../../../settings/presentation/reader/widgets/reader_padding_slider/reader_padding_slider.dart';
import '../../../../../settings/presentation/reader/widgets/reader_webtoon_prefs/reader_webtoon_prefs.dart';
import '../../../../domain/chapter/chapter_model.dart';
import '../../../../domain/chapter/merged_chapters.dart';
import '../../../../domain/chapter_page/chapter_page_model.dart';
import '../../../../domain/manga/manga_model.dart';
import '../../../manga_details/controller/manga_details_controller.dart';
import '../../../manga_details/controller/series_chapters.dart';
import '../../../recommends/end_of_series_suggestions.dart';
import '../../controller/auto_scroll_controller.dart';
import '../../controller/reader_controller.dart';
import '../../controller/reader_settings_model.dart';
import '../../translation/page_translation_overlay.dart';
import '../../translation/page_translation_settings.dart';
import '../../utils/download_ahead.dart';
import '../../utils/reader_initial_page.dart';
import '../../utils/reader_progress.dart';
import '../reader_wrapper.dart';
import 'infinity_continuous/infinity_continuous_feedback.dart';
import 'infinity_continuous/infinity_continuous_utils.dart';
import 'paged_display_window.dart';
import 'paged_reader_viewport.dart';
import 'paged_spread_mapping.dart';

typedef _LoadedChapter = LoadedReaderChapter;

class MultiChapterPagedReaderMode extends HookConsumerWidget {
  const MultiChapterPagedReaderMode({
    super.key,
    required this.manga,
    required this.chapter,
    required this.chapterPages,
    required this.readerScanlatorGroup,
    this.saveOnExit,
    this.reverse = false,
    this.scrollDirection = Axis.horizontal,
    this.showReaderLayoutAnimation = false,
    this.effectiveReaderMode,
    this.openAtEnd = false,
    this.openAt,
  });

  final MangaDto manga;
  final ChapterDto chapter;
  final ChapterPagesDto chapterPages;
  final String readerScanlatorGroup;

  /// Filled with what saves the page when the reader closes.
  final ObjectRef<Future<void> Function()?>? saveOnExit;
  final bool reverse;
  final Axis scrollDirection;
  final bool showReaderLayoutAnimation;
  final ReaderMode? effectiveReaderMode;
  final bool openAtEnd;
  final int? openAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchDownloadAhead(ref);
    final controller = useMemoized(() => PagedReaderController());
    final settings = ref.watch(readerEffectiveSettingsProvider(manga.id));

    final routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final autoAdvanceActive = ref.watch(autoScrollActiveProvider);
    final autoAdvanceInterval =
        ref.watch(autoAdvanceIntervalSecondsProvider) ??
        DBKeys.autoAdvanceIntervalSeconds.initial;
    useEffect(() {
      if (!routeIsCurrent || !autoAdvanceActive) return null;
      final timer = Timer.periodic(Duration(seconds: autoAdvanceInterval), (_) {
        if (controller.isAtLast) {
          ref.read(autoScrollActiveProvider.notifier).stop();
          return;
        }
        controller.next();
      });
      return timer.cancel;
    }, [routeIsCurrent, autoAdvanceActive, autoAdvanceInterval]);

    // Stop auto-advance in background so it cannot turn pages and write progress unseen.
    useEffect(() {
      final listener = AppLifecycleListener(
        onHide: () => ref.read(autoScrollActiveProvider.notifier).stop(),
        onPause: () => ref.read(autoScrollActiveProvider.notifier).stop(),
      );
      return listener.dispose;
    }, const []);

    final isHorizontal = scrollDirection == Axis.horizontal;
    final isLandscape = context.width > context.height;
    // Explicit page layout wins; landscape spread only augments Automatic.
    final wantDouble = settings.pageLayout.showsDoublePages(
      horizontal: isHorizontal,
      landscape: isLandscape,
      trueDualPageSpread: settings.trueDualPageSpread,
    );
    final splitWide = settings.dualPageSplitPaged && isHorizontal;
    final splitInvert = settings.dualPageInvertPaged;
    final offsetDoublePages = settings.offsetDoublePages;
    final reversePair = settings.invertDoublePages != reverse;
    final (pageFit, pageSize) = settings.imageScaleType.pagedFit(
      context.width,
      context.height,
    );

    final loadedChapters = useState<List<_LoadedChapter>>([
      (pages: chapterPages, chapter: chapter, chapterId: chapter.id),
    ]);
    final loadedRef = useRef<List<_LoadedChapter>>(loadedChapters.value);
    loadedRef.value = loadedChapters.value;

    // Per-chapter wide (landscape) pages, discovered as images resolve. Keyed by
    // chapterId so two chapters can each have a wide page 0.
    final widePages = useState<Map<int, Set<int>>>(const {});
    final pendingWidePages = useRef<Map<int, Set<int>>?>(null);

    final currentVisibleChapter = useState<ChapterDto>(chapter);
    final initialChapterPageIndex = readerInitialPageIndex(
      chapter: chapter,
      chapterPages: chapterPages,
      openAtEnd: openAtEnd,
      openAt: openAt,
    );
    final currentChapterPageIndex = useState<int>(initialChapterPageIndex);

    final loadingNext = useState(false);
    final loadingPrevious = useState(false);
    final hasReachedEnd = useState(false);
    final hasReachedStart = useState(false);

    final sessionChapterIds = useRef<Set<int>>({});
    final sessionNotifier = ref.read(sessionReadChaptersProvider.notifier);
    // Deferred callbacks can outlive the widget; mirror incognito state without retaining its ref.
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
          } catch (_) {}
        }
      }

      // Defer build-time provider writes to a microtask, which does not need another scheduled frame.
      Future.microtask(() => doRecord(currentVisibleChapter.value.id));
      // ValueNotifier listeners run outside build, so chapter changes may update provider state synchronously.
      void onChanged() => doRecord(currentVisibleChapter.value.id);
      currentVisibleChapter.addListener(onChanged);
      return () {
        active = false;
        currentVisibleChapter.removeListener(onChanged);
        // Disposal may occur during build; defer and tolerate an already-disposed container.
        Future.microtask(() {
          try {
            sessionNotifier.discard(sessionChapterIds.value);
          } catch (_) {}
        });
      };
    }, const []);

    // Load neighbours only when reading toward an edge, never on the initial short-chapter view.
    final lastProgress = useRef<({int id, int rel})?>(null);

    // Commit staged window swaps only while idle; prepending mid-gesture would shift page indices.
    final pending = useRef<List<_LoadedChapter>?>(null);

    // Watch the loading chapter list and mirror it for the once-bound preload effect.
    final nextPrevChapterPair =
        useRef<({ChapterDto? first, ChapterDto? second})?>(null);
    nextPrevChapterPair.value = ref.watch(
      getNextAndPreviousChaptersProvider(
        mangaId: currentVisibleChapter.value.mangaId,
        chapterId: currentVisibleChapter.value.id,
        readerScanlatorGroup: readerScanlatorGroup,
      ),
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
    useEffect(() {
      progress.visit(
        currentVisibleChapter.value.id,
        currentChapterPageIndex.value,
      );
      return null;
    }, [currentChapterPageIndex.value, currentVisibleChapter.value.id]);

    Future<void> loadNextChapter(ChapterDto next) async {
      if (loadingNext.value || hasReachedEnd.value) return;
      if (loadedRef.value.any((e) => e.chapterId == next.id)) return;
      final staged = pending.value;
      if (staged != null && staged.any((e) => e.chapterId == next.id)) return;
      loadingNext.value = true;
      // Hold the autoDispose neighbour provider during fetch; close in finally so retries cannot leak listeners.
      final sub = ref.listenManual(
        chapterPagesProvider(chapterId: next.id),
        (_, _) {},
      );
      try {
        final ChapterPagesDto? pages;
        try {
          pages = await ref
              .read(chapterPagesProvider(chapterId: next.id).future)
              .timeout(const Duration(seconds: 15));
        } on TimeoutException {
          return;
        }
        if (!context.mounted) return;
        if (pages == null) {
          // An empty fetch is retryable, not the end of the manga; invalidate without latching.
          ref.invalidate(chapterPagesProvider(chapterId: next.id));
          return;
        }
        if (loadedRef.value.any((e) => e.chapterId == next.id)) return;
        final base = pending.value ?? loadedRef.value;
        pending.value = [
          ...base,
          (pages: pages, chapter: ownChapterRow(ref, next), chapterId: next.id),
        ];
      } catch (_) {
        // Invalidate transient failures so the next gesture can retry.
        if (context.mounted) {
          ref.invalidate(chapterPagesProvider(chapterId: next.id));
        }
      } finally {
        sub.close();
        if (context.mounted) loadingNext.value = false;
      }
    }

    Future<void> loadPreviousChapter(ChapterDto prev) async {
      if (loadingPrevious.value || hasReachedStart.value) return;
      if (loadedRef.value.any((e) => e.chapterId == prev.id)) return;
      final staged = pending.value;
      if (staged != null && staged.any((e) => e.chapterId == prev.id)) return;
      loadingPrevious.value = true;
      final sub = ref.listenManual(
        chapterPagesProvider(chapterId: prev.id),
        (_, _) {},
      );
      try {
        final ChapterPagesDto? pages;
        try {
          pages = await ref
              .read(chapterPagesProvider(chapterId: prev.id).future)
              .timeout(const Duration(seconds: 15));
        } on TimeoutException {
          return;
        }
        if (!context.mounted) return;
        if (pages == null) {
          ref.invalidate(chapterPagesProvider(chapterId: prev.id));
          return;
        }
        if (loadedRef.value.any((e) => e.chapterId == prev.id)) return;
        final base = pending.value ?? loadedRef.value;
        pending.value = [
          (pages: pages, chapter: ownChapterRow(ref, prev), chapterId: prev.id),
          ...base,
        ];
      } catch (_) {
        if (context.mounted) {
          ref.invalidate(chapterPagesProvider(chapterId: prev.id));
        }
      } finally {
        sub.close();
        if (context.mounted) loadingPrevious.value = false;
      }
    }

    // Commit idle swaps in a microtask to avoid setState during viewport build/re-anchor.
    void commitPendingIfAny() {
      if (!controller.isIdle ||
          (pending.value == null && pendingWidePages.value == null)) {
        return;
      }
      Future.microtask(() {
        if (!context.mounted || !controller.isIdle) return;
        final p = pending.value;
        pending.value = null;
        if (p != null) loadedChapters.value = p;
        final wide = pendingWidePages.value;
        pendingWidePages.value = null;
        if (wide != null) widePages.value = wide;
      });
    }

    useEffect(
      () {
        final visibleId = currentVisibleChapter.value.id;
        final rel = currentChapterPageIndex.value;
        final prev = lastProgress.value;
        lastProgress.value = (id: visibleId, rel: rel);
        final lc = loadedById(visibleId);
        if (lc == null || prev == null) return null; // no direction yet
        final count = lc.pages.pages.length;
        final pair = nextPrevChapterPair.value;

        int posOf(int id) =>
            loadedRef.value.indexWhere((e) => e.chapterId == id);
        final curPos = posOf(visibleId);
        final prevPos = posOf(prev.id);
        final movingForward = curPos != prevPos
            ? curPos > prevPos
            : rel > prev.rel;
        final movingBackward = curPos != prevPos
            ? curPos < prevPos
            : rel < prev.rel;

        if (movingForward &&
            loadedRef.value.isNotEmpty &&
            loadedRef.value.last.chapterId == visibleId &&
            rel >= count - 5 &&
            pair?.first != null) {
          unawaited(loadNextChapter(pair!.first!));
        }
        if (movingBackward &&
            loadedRef.value.isNotEmpty &&
            loadedRef.value.first.chapterId == visibleId &&
            rel <= 4 &&
            pair?.second != null) {
          unawaited(loadPreviousChapter(pair!.second!));
        }
        return null;
        // Rerun when neighbour IDs resolve after the initial chapter-list load.
      },
      [
        currentChapterPageIndex.value,
        currentVisibleChapter.value.id,
        nextPrevChapterPair.value?.first?.id,
        nextPrevChapterPair.value?.second?.id,
      ],
    );

    // The pages ahead (Reader › Load pages ahead) are fetched, and with
    // translation on translated, before they are reached, as in long strip.
    final translating = ref.watch(pageTranslationActiveProvider);
    final pagesAhead =
        ref.watch(readerPagesAheadProvider) ?? DBKeys.readerPagesAhead.initial;
    final preparedPages = useRef(<String, VoidCallback>{});
    final ahead = useRef((pages: const <String>[], translating: false));
    final fetchedPages = useRef(<String>{});
    final failedPages = useRef(<String>{});
    final fetchingAhead = useRef(false);
    useEffect(
      () => () {
        for (final cancel in preparedPages.value.values) {
          cancel();
        }
      },
      const [],
    );
    Future<void> fetchAhead() async {
      if (fetchingAhead.value) return;
      fetchingAhead.value = true;
      try {
        // One at a time, nearest first; a page turn changes what is next.
        while (context.mounted) {
          final state = WidgetsBinding.instance.lifecycleState;
          if (state != null && state != AppLifecycleState.resumed) break;
          final (:pages, :translating) = ahead.value;
          final url = pages
              .where(
                (url) =>
                    !failedPages.value.contains(url) &&
                    !(translating
                        ? preparedPages.value.containsKey(url)
                        : fetchedPages.value.contains(url)),
              )
              .firstOrNull;
          if (url == null) break;
          try {
            final file = await serverPageFilePath(ref, url);
            fetchedPages.value.add(url);
            final now = ahead.value;
            if (!context.mounted || !now.translating) continue;
            final distance = now.pages.indexOf(url);
            if (distance < 0) continue;
            preparedPages.value[url] = prepareTranslatedPage(
              context,
              ref,
              imageUrl: url,
              file: file,
              ahead: distance,
            );
          } catch (_) {
            // It loads, or can be retried, when it is reached.
            failedPages.value.add(url);
          }
        }
      } finally {
        fetchingAhead.value = false;
      }
    }

    useEffect(
      () {
        if (kIsWeb) return null;
        final loaded = loadedChapters.value;
        final at = loaded.indexWhere(
          (c) => c.chapterId == currentVisibleChapter.value.id,
        );
        ahead.value = (
          pages: at < 0
              ? const []
              : loaded
                    .skip(at)
                    .expand((chapter) => chapter.pages.pages)
                    .skip(currentChapterPageIndex.value)
                    .take(pagesAhead + 1)
                    .toList(),
          translating: translating,
        );
        failedPages.value.clear();
        preparedPages.value.removeWhere((url, cancel) {
          if (translating && ahead.value.pages.contains(url)) return false;
          cancel();
          return true;
        });
        unawaited(fetchAhead());
        return null;
      },
      [
        translating,
        pagesAhead,
        currentChapterPageIndex.value,
        currentVisibleChapter.value.id,
        loadedChapters.value,
      ],
    );

    final firstLoaded = loadedChapters.value.first.chapter;
    final lastLoaded = loadedChapters.value.last.chapter;
    final headAdjacency = ref.watch(
      getNextAndPreviousChaptersProvider(
        mangaId: firstLoaded.mangaId,
        chapterId: firstLoaded.id,
        readerScanlatorGroup: readerScanlatorGroup,
      ),
    );
    final tailAdjacency = ref.watch(
      getNextAndPreviousChaptersProvider(
        mangaId: lastLoaded.mangaId,
        chapterId: lastLoaded.id,
        readerScanlatorGroup: readerScanlatorGroup,
      ),
    );
    final prevChapterExists = headAdjacency?.second != null;
    final nextChapterExists = tailAdjacency?.first != null;
    // After the very last chapter, one more page suggests what to read next.
    final showSuggestions =
        tailAdjacency != null &&
        !nextChapterExists &&
        ref.watch(recommendAfterLastChapterProvider).ifNull(true);

    final window = useMemoized(
      () {
        final windowChapters = <WindowChapter>[
          for (var index = 0; index < loadedChapters.value.length; index++)
            WindowChapter(
              chapterId: loadedChapters.value[index].chapterId,
              chapterName: loadedChapters.value[index].chapter.name,
              hasGapBefore:
                  index > 0 &&
                  chaptersBetween(
                        loadedChapters.value[index - 1].chapter,
                        loadedChapters.value[index].chapter,
                      ) >
                      0,
              mapping: buildSpreadMapping(
                pageCount: loadedChapters.value[index].pages.pages.length,
                doublePages: wantDouble,
                splitWide: splitWide,
                splitInvert: splitInvert,
                offsetDoublePages: offsetDoublePages,
                isWide: (raw) =>
                    (widePages.value[loadedChapters.value[index].chapterId] ??
                            const {})
                        .contains(raw),
              ),
              pages: loadedChapters.value[index].pages.pages,
            ),
        ];
        return buildPagedDisplayWindow(
          chapters: windowChapters,
          forceTransition: settings.alwaysShowChapterTransition,
          leadingTransition: prevChapterExists,
          trailingTransition: nextChapterExists || showSuggestions,
        );
      },
      [
        loadedChapters.value,
        wantDouble,
        splitWide,
        splitInvert,
        offsetDoublePages,
        widePages.value,
        settings.alwaysShowChapterTransition,
        prevChapterExists,
        nextChapterExists,
        showSuggestions,
      ],
    );

    final initialDisplayIndex = useMemoized(() {
      final raw = initialChapterPageIndex;
      final d = window.chapterRawToDisplay(chapter.id, raw);
      return d >= 0 ? d : window.firstDisplayOf(chapter.id).clamp(0, 1 << 30);
    }, const []);

    void onChapterPageChanged(int chapterId, int raw) {
      if (currentVisibleChapter.value.id != chapterId) {
        final loaded = loadedRef.value;
        final prevId = currentVisibleChapter.value.id;
        final prevPos = loaded.indexWhere((e) => e.chapterId == prevId);
        final newPos = loaded.indexWhere((e) => e.chapterId == chapterId);
        if (newPos >= 0) {
          currentVisibleChapter.value = loaded[newPos].chapter;
          if (prevPos >= 0 && newPos > prevPos) {
            progress.finish(prevId);
          }
        }
      }
      if (currentChapterPageIndex.value != raw) {
        currentChapterPageIndex.value = raw;
      }
    }

    void onPageWide(int chapterId, int raw, bool wide) {
      if (!wide) return;
      final current = widePages.value[chapterId] ?? const <int>{};
      if (current.contains(raw)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final staged = pendingWidePages.value ?? widePages.value;
        final now = staged[chapterId] ?? const <int>{};
        if (now.contains(raw)) return;
        pendingWidePages.value = {
          ...staged,
          chapterId: {...now, raw},
        };
        commitPendingIfAny();
      });
    }

    void onReachedEndEdge() {
      // Opening at the end or in a one-page chapter gives no forward tick to trigger preloading.
      final nextToLoad = tailAdjacency?.first;
      if (nextToLoad != null && !hasReachedEnd.value) {
        // Idle may precede fetch completion; commit explicitly when the load lands.
        unawaited(
          loadNextChapter(nextToLoad).then((_) {
            if (context.mounted) commitPendingIfAny();
          }),
        );
        return;
      }
    }

    void onReachedStartEdge() {
      // Opening at page zero gives no backward preloader tick; trigger the load explicitly.
      final prevToLoad = headAdjacency?.second;
      if (prevToLoad != null && !hasReachedStart.value) {
        unawaited(
          loadPreviousChapter(prevToLoad).then((_) {
            if (context.mounted) commitPendingIfAny();
          }),
        );
        return;
      }
    }

    String nameForChapter(int? id) {
      if (id == null) return '';
      for (final lc in loadedRef.value) {
        if (lc.chapterId == id) return lc.chapter.name;
      }
      return '';
    }

    Widget transitionBuilder(TransitionDisplay t) {
      final name = t.isEnd
          ? nameForChapter(t.fromChapterId)
          : nameForChapter(t.toChapterId);
      ChapterDto? chapterById(int? id) {
        for (final loaded in loadedChapters.value) {
          if (loaded.chapterId == id) return loaded.chapter;
        }
        return null;
      }

      final from = t.isStart
          ? headAdjacency?.second
          : chapterById(t.fromChapterId);
      final to = t.isEnd ? tailAdjacency?.first : chapterById(t.toChapterId);
      // Between chapters: "Finished: <from>", "Current: <to>". The very first
      // page names the chapter beginning; the last says when none follows.
      return _PagedChapterTransition(
        chapterName: t.isStart ? name : nameForChapter(t.fromChapterId),
        nextChapterName: t.isStart ? null : to?.name,
        chapterGroup: t.isStart ? null : from?.scanlator,
        nextChapterGroup: t.isStart ? null : to?.scanlator,
        isChapterStart: t.isStart,
        note: t.isEnd && tailAdjacency != null && to == null
            ? context.l10n.noMoreChaptersAhead
            : null,
        gapCount: chaptersBetween(from, to),
        loadingNext: t.isEnd && to != null && loadingNext.value,
        suggestionsFor: t.isEnd && showSuggestions ? manga : null,
        onSuggestionTouched: controller.ignoreTap,
      );
    }

    final visibleChapterPages = InfinityContinuousUtils.createChapterPagesDto(
      loadedChapters.value,
      currentVisibleChapter.value,
      chapterPages,
    );

    List<int>? spreadPageIndexes;
    final visibleWindowChapter = window.chapterById(
      currentVisibleChapter.value.id,
    );
    if (visibleWindowChapter != null && !visibleWindowChapter.mapping.isEmpty) {
      final mapping = visibleWindowChapter.mapping;
      final entry =
          mapping.entries[mapping.rawToDisplay(currentChapterPageIndex.value)];
      final second = entry.second;
      if (second != null && second.raw != entry.first.raw) {
        spreadPageIndexes = reversePair
            ? [second.raw, entry.first.raw]
            : [entry.first.raw, second.raw];
      }
    }

    final wrapperReaderMode =
        effectiveReaderMode ?? _pagedReaderMode(scrollDirection, reverse);

    return ReaderWrapper(
      readerScanlatorGroup: readerScanlatorGroup,
      scrollDirection: scrollDirection,
      chapter: currentVisibleChapter.value,
      manga: manga,
      chapterPages: visibleChapterPages,
      currentIndex: currentChapterPageIndex.value,
      onChanged: controller.jumpToRaw,
      showReaderLayoutAnimation: showReaderLayoutAnimation,
      onPrevious: controller.previous,
      onNext: controller.next,
      onToggleAutoScroll: () =>
          ref.read(autoScrollActiveProvider.notifier).toggle(),
      onAutoScrollFaster: () {
        final cur =
            ref.read(autoAdvanceIntervalSecondsProvider) ??
            DBKeys.autoAdvanceIntervalSeconds.initial;
        ref
            .read(autoAdvanceIntervalSecondsProvider.notifier)
            .update((cur - 1).clamp(1, 30));
      },
      onAutoScrollSlower: () {
        final cur =
            ref.read(autoAdvanceIntervalSecondsProvider) ??
            DBKeys.autoAdvanceIntervalSeconds.initial;
        ref
            .read(autoAdvanceIntervalSecondsProvider.notifier)
            .update((cur + 1).clamp(1, 30));
      },
      childHandlesGestures: true,
      handlesOwnChapterNavigation: true,
      isAtFirstBoundary: () => controller.isAtFirst,
      isAtLastBoundary: () => controller.isAtLast,
      // Bound jumps by the visible chapter page count; controller raw indices are chapter-relative.
      onJumpToFirst: () => controller.jumpToRaw(0),
      onJumpToLast: () =>
          controller.jumpToRaw(visibleChapterPages.pages.length - 1),
      spreadPageIndexes: spreadPageIndexes,
      effectiveReaderMode: wrapperReaderMode,
      child: PagedReaderViewport(
        controller: controller,
        window: window,
        initialDisplayIndex: initialDisplayIndex,
        axis: scrollDirection,
        reverse: reverse,
        animateTransitions:
            settings.animatePageTransitions && !context.reduceMotion,
        pageFit: pageFit,
        pageSize: pageSize,
        pagesAtNaturalSize: settings.imageScaleType.pagesAtNaturalSize,
        mouseScrollSpeed:
            ref.watch(readerMouseScrollSpeedKeyProvider) ??
            DBKeys.readerMouseScrollSpeed.initial,
        centerMargin: settings.centerMarginType,
        rotateWide: settings.rotateWidePages,
        rotateWideInvert: settings.rotateWideInvert,
        reversePair: reversePair,
        offsetDoublePages: offsetDoublePages,
        cropBorders: settings.cropBorders,
        sharpen:
            ref.watch(pageSharpenKeyProvider) ?? DBKeys.pageSharpen.initial,
        onPageWide: onPageWide,
        onChapterPageChanged: onChapterPageChanged,
        transitionBuilder: transitionBuilder,
        onIdle: commitPendingIfAny,
        onReachedStartEdge: onReachedStartEdge,
        onReachedEndEdge: onReachedEndEdge,
        pinchEnabled: settings.pagedPinchToZoom,
        doubleTapToZoom: settings.pagedDoubleTapToZoom,
        disableZoomIn: settings.disableZoomIn,
        disableZoomOut: settings.pagedDisableZoomOut,
        navigateToPan: settings.navigateToPan,
        sidePadding:
            ref.watch(
              readerSidePaddingProvider(
                longStrip: false,
                landscape: context.isLandscape,
              ),
            ) ??
            DBKeys.readerPadding.initial,
        curlColor:
            ref.watch(pageTurnAnimationKeyProvider) == PageTurnAnimation.curl &&
                settings.animatePageTransitions &&
                !context.reduceMotion
            ? settings.backgroundColor.color(context)
            : null,
      ),
    );
  }
}

ReaderMode _pagedReaderMode(Axis axis, bool reverse) {
  if (axis == Axis.vertical) return ReaderMode.singleVertical;
  return reverse
      ? ReaderMode.singleHorizontalRTL
      : ReaderMode.singleHorizontalLTR;
}

class _PagedChapterTransition extends StatelessWidget {
  const _PagedChapterTransition({
    required this.chapterName,
    required this.isChapterStart,
    required this.gapCount,
    this.nextChapterName,
    this.chapterGroup,
    this.nextChapterGroup,
    this.note,
    this.loadingNext = false,
    this.suggestionsFor,
    this.onSuggestionTouched,
  });

  final String chapterName;
  final bool isChapterStart;
  final int gapCount;
  final String? nextChapterName;
  final String? chapterGroup;
  final String? nextChapterGroup;
  final String? note;
  final bool loadingNext;
  final MangaDto? suggestionsFor;
  final VoidCallback? onSuggestionTouched;

  @override
  Widget build(BuildContext context) {
    final separator = InfinityContinuousChapterSeparator(
      chapterName: chapterName,
      isChapterStart: isChapterStart,
      nextChapterName: nextChapterName,
      chapterGroup: chapterGroup,
      nextChapterGroup: nextChapterGroup,
      note: note,
      gapCount: gapCount,
      loadingNext: loadingNext,
    );
    final manga = suggestionsFor;
    if (manga == null) {
      return Center(child: SingleChildScrollView(child: separator));
    }
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              separator,
              EndOfSeriesSuggestions(
                manga: manga,
                foreground: readerCanvasForeground(
                  Scaffold.maybeOf(context)?.widget.backgroundColor ??
                      context.theme.scaffoldBackgroundColor,
                ),
                rows: context.height >= 1000 ? 2 : 1,
                onTouched: onSuggestionTouched,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
