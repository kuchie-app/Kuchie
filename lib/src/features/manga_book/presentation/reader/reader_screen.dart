// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../constants/db_keys.dart';
import '../../../../constants/enum.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/kuchie_character_motion.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../history/presentation/history_controller.dart';
import '../../../library/presentation/library/controller/library_controller.dart';
import '../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../library/presentation/library/controller/source_groups.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/data/local_reading_stats.dart';
import '../../../offline/data/offline_download_providers.dart';
import '../../../settings/presentation/general/widgets/force_portrait_tile.dart';
import '../../../settings/presentation/incognito/incognito_mode.dart';
import '../../../settings/presentation/reader/widgets/reader_auto_webtoon_mode/reader_auto_webtoon_mode.dart';
import '../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../settings/presentation/reader/widgets/reader_ignore_safe_area_tile/reader_ignore_safe_area_tile.dart';
import '../../../settings/presentation/reader/widgets/reader_keep_screen_on_tile/reader_keep_screen_on_tile.dart';
import '../../../settings/presentation/reader/widgets/reader_mode_tile/reader_mode_tile.dart';
import '../../../settings/presentation/reader/widgets/reader_orientation/reader_orientation.dart';
import '../../domain/chapter/chapter_model.dart';
import '../../domain/chapter/chapter_resume.dart';
import '../../domain/chapter_page/chapter_page_model.dart';
import '../../domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../domain/manga/manga_model.dart';
import '../manga_details/controller/manga_details_controller.dart';
import '../manga_details/controller/scanlator_dedup.dart';
import 'controller/auto_webtoon.dart';
import 'controller/display_cutout.dart';
import 'controller/reader_controller.dart';
import 'translation/page_translation_overlay.dart';
import 'utils/download_ahead.dart';
import 'utils/reader_hold.dart';
import 'widgets/chrome/reader_chrome.dart';
import 'widgets/reader_mode/infinity_continuous/infinity_continuous_feedback.dart';
import 'widgets/reader_mode/infinity_continuous/multichapter_continuous_reader_mode.dart';
import 'widgets/reader_mode/multichapter_paged_reader_mode.dart';
import 'widgets/reader_page_loader.dart';

final _hiddenBars = ReaderHold();
final _cutout = ReaderHold();
final _rotation = ReaderHold();
final _awake = ReaderHold();

void _showSystemBars() => unawaited(
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: SystemUiOverlay.values,
  ),
);

class ReaderScreen extends HookConsumerWidget {
  const ReaderScreen({
    super.key,
    required this.mangaId,
    required this.chapterId,
    this.readerScanlatorGroup,
    this.showReaderLayoutAnimation = false,
    this.openAtEnd = false,
  });
  final int mangaId;
  final int chapterId;
  final String? readerScanlatorGroup;
  final bool showReaderLayoutAnimation;
  final bool openAtEnd;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchDownloadAhead(ref);
    final mangaProvider = mangaWithIdProvider(mangaId: mangaId);
    final chapterProviderWithIndex = chapterProvider(chapterId: chapterId);
    ref.watch(localKoSyncProgressProvider(chapterId: chapterId));
    final chapterPages = ref.watch(chapterPagesProvider(chapterId: chapterId));
    // A combined series is read under its first source's name, whichever
    // source the open chapter is from.
    final group = ref.watch(sourceGroupProvider(mangaId));
    final pageId = group?.main.mangaId ?? mangaId;
    final listed = group == null
        ? const <int, MangaDto>{}
        : ref.watch(librarySeriesProvider('$mangaId,$pageId'));
    final main = pageId == mangaId ? null : listed[pageId]?.withEdits();
    final loaded = ref.watch(mangaProvider);
    final AsyncValue<MangaDto?> known =
        loaded.value == null && listed[mangaId] != null
        ? AsyncData(listed[mangaId])
        : loaded;
    final AsyncValue<MangaDto?> manga = known.whenData((manga) {
      final own = manga?.withEdits();
      return main == null ? own : own?.copyWith(title: main.title);
    });
    final chapter = ref.watch(chapterProviderWithIndex);
    final defaultReaderMode = ref.watch(readerModeKeyProvider)?.appWide;
    final ignoreSafeArea = ref.watch(readerIgnoreSafeAreaProvider).ifNull();
    final providerContainer = ProviderScope.containerOf(context, listen: false);
    final incognitoMode = ref.watch(incognitoModeProvider);

    // Pin opening data for this screen lifetime; dependency reloads must not remount the reader.
    final pinnedChapter = _usePinned(chapter.value, chapterId);
    final pinnedChapterPages = _usePinned(chapterPages.value, chapterId);

    // Pin auto-detection inputs so a metadata reload cannot switch viewer engines mid-read.
    final mangaData = manga.value;
    final autoSource = _usePinned(main ?? mangaData, mangaId);
    final autoReaderMode = mangaData == null || autoSource == null
        ? null
        : sessionAutoReaderMode(
            enabled: ref.watch(autoWebtoonModeProvider).ifNull(true),
            // The reading mode is app-wide; older per-series modes are ignored.
            seriesMode: null,
            genres: autoSource.genre,
            sourceName: autoSource.source?.name,
            appMode: defaultReaderMode,
            rightToLeft: autoSource.readsRightToLeft,
          );
    // No toast for automatic webtoon detection: the reader stays free of
    // pop-ups, and the mode setting shows what was chosen.

    // Reading time for Reading Insights, shared with the Local collection.
    final readingTitle = useRef<(String, String?)?>(null);
    if (mangaData != null) {
      readingTitle.value = (mangaData.title, (main ?? mangaData).thumbnailUrl);
    }
    final reading = useMemoized(() => Stopwatch()..start());
    void recordReading() {
      final elapsed = reading.elapsed;
      reading.reset();
      final titled = readingTitle.value;
      if (incognitoMode || titled == null) return;
      unawaited(
        LocalReadingStats.instance.add(
          // Local mode keeps time by the series' own id, as before.
          localReadingKey(providerContainer, pageId) ??
              serverReadingKey(pageId),
          titled.$1,
          elapsed,
          cover: titled.$2,
        ),
      );
    }

    useOnAppLifecycleStateChange((_, state) {
      if (state == AppLifecycleState.resumed) {
        reading.start();
      } else if (state == AppLifecycleState.hidden) {
        recordReading();
        reading.stop();
      }
    });
    useEffect(() => recordReading, const []);

    // The reading mode's own save; it knows the page being read.
    final saveOnExit = useRef<Future<void> Function()?>(null);

    useEffect(() {
      final fullscreen =
          ref.read(readerFullscreenProvider) ?? DBKeys.readerFullscreen.initial;
      SystemChrome.setEnabledSystemUIMode(
        hiddenChromeUiMode(fullscreen: fullscreen),
      );
      // Not every way out is a pop: a tapped notification replaces the page.
      return _hiddenBars.take(_showSystemBars);
    }, []);

    final underCutout =
        ref.watch(drawUnderCutoutProvider) ?? DBKeys.drawUnderCutout.initial;
    useEffect(() {
      setDrawUnderCutout(underCutout);
      return _cutout.take(() => setDrawUnderCutout(false));
    }, [underCutout]);

    // Apply the app-wide rotation once the series loads; Default leaves the platform unchanged.
    final readerOrientation = mangaData == null
        ? null
        : ref.watch(readerOrientationKeyProvider) ??
              ReaderOrientation.defaultRotation;
    useEffect(() {
      final lock = readerOrientation?.deviceOrientations;
      if (lock == null) return null;
      SystemChrome.setPreferredOrientations(lock);
      final forcePortrait = ref.read(forcePortraitProvider).ifNull();
      return _rotation.take(() => applyForcePortrait(forcePortrait));
    }, [readerOrientation]);

    // Release only a wakelock acquired by this reader; ignore platform transition errors.
    final keepScreenOn = ref.watch(keepScreenOnProvider).ifNull(false);
    useEffect(() {
      if (!keepScreenOn) return null;
      WakelockPlus.enable().ignore();
      return _awake.take(() => WakelockPlus.disable().ignore());
    }, [keepScreenOn]);

    final chapterView = pinnedChapter == null
        ? chapter
        : AsyncData<ChapterDto?>(pinnedChapter);
    final chapterPagesView = pinnedChapterPages == null
        ? chapterPages
        : AsyncData<ChapterPagesDto?>(pinnedChapterPages);

    // Before the chapter itself has loaded: the row of the series' chapter
    // list, when the details page or history already has it. Read, not
    // watched, so a list refresh never rebuilds the reader.
    final listProvider = mangaChapterListProvider(mangaId: mangaId);
    final opening =
        pinnedChapter ??
        (ref.read(listProvider.exists)
            ? ref
                  .read(listProvider)
                  .value
                  ?.where((c) => c.id == chapterId)
                  .firstOrNull
            : null);
    // Only where the strip goes on to show the name above its first page;
    // elsewhere it would flash and be gone.
    final nameStays =
        opening != null &&
        mangaData != null &&
        !openAtEnd &&
        switch (autoReaderMode ?? defaultReaderMode) {
          ReaderMode.webtoon || ReaderMode.continuousVertical => true,
          _ => false,
        } &&
        chapterResumePage(
              isRead: opening.user.isRead,
              lastPageRead: opening.user.lastPageRead,
              pageCount: opening.pageCount,
            ) ==
            null;
    final openingMode = switch (autoReaderMode ?? defaultReaderMode) {
      null || ReaderMode.defaultReader => switch (defaultReaderMode) {
        null || ReaderMode.defaultReader => ReaderMode.singleHorizontalRTL,
        final mode => mode,
      },
      final mode => mode,
    };
    final loadingChapter = _ReaderChapterLoading(
      chapterName: nameStays ? opening.name : null,
      modeLabel: openingMode.toLocale(context),
      pageCount: (opening?.pageCount ?? 0) > 0 ? opening!.pageCount : null,
      // Times out like a page does; Retry asks for the chapter again.
      onRetry: () {
        providerContainer.invalidate(chapterProviderWithIndex);
        providerContainer.invalidate(
          chapterPagesProvider(chapterId: chapterId),
        );
      },
    );
    // No bar: loading and errors get the glass back button floating at the
    // top, as on the details page.
    Widget readerStatus(Widget body) {
      final back = detailNavigationBackButton(context);
      return Scaffold(
        body: Stack(
          children: [
            SafeArea(child: body),
            if (back != null)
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

    return PopScope(
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          _showSystemBars();
          // Save the page before invalidating lists so they refetch the saved read state.
          try {
            await saveOnExit.value?.call();
          } finally {
            // Drain read deletes on reader exit through the container; writes may outlive the route ref.
            unawaited(flushPendingReadDeletes(providerContainer));
            // Re-reconcile with the normal (not +1) deleteWhileReading slots
            // so the boundary buffer from the last chapter boundary is released.
            // Reading may have gone on into another source.
            final sources = group?.mangaIds ?? [mangaId];
            for (final id in sources) {
              unawaited(reconcileMangaContainer(providerContainer, id));
            }
            // Refetch once the pop has finished: invalidating in the next
            // frame rebuilt the series page while it slid back in.
            runAfterAnimations(() {
              providerContainer.invalidate(chapterProviderWithIndex);
              for (final id in sources) {
                providerContainer.invalidate(
                  mangaChapterListProvider(mangaId: id),
                );
              }
              providerContainer.invalidate(readingHistoryProvider);
              providerContainer.invalidate(libraryMangaListProvider);
              providerContainer.invalidate(categoryMangaListProvider);
            });
          }
        }
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SafeArea(
          top: !ignoreSafeArea,
          bottom: !ignoreSafeArea,
          left: !ignoreSafeArea,
          right: !ignoreSafeArea,
          // Keep manga data visible during reloads while allowing live reading-mode changes.
          child: manga.showUiWhenData(
            context,
            (data) {
              if (data == null) {
                return readerStatus(
                  Emoticons(
                    title: context.l10n.noMangaFound,
                    illustration: KuchieCharacterPhase.fetchFailed,
                  ),
                );
              }
              return chapterView.showUiWhenData(
                context,
                (chapterData) {
                  if (chapterData == null) {
                    return readerStatus(
                      Emoticons(
                        title: context.l10n.noChaptersFound,
                        illustration: KuchieCharacterPhase.fetchFailed,
                      ),
                    );
                  }
                  return chapterPagesView.showUiWhenData(
                    context,
                    (chapterPagesData) {
                      if (chapterPagesData == null ||
                          chapterPagesData.pages.isEmpty) {
                        return readerStatus(
                          Emoticons(
                            title: context.l10n.readerNoPages,
                            subTitle: context.l10n.readerNoPagesSubtitle,
                            illustration: KuchieCharacterPhase.error,
                          ),
                        );
                      }
                      final reader = switch (autoReaderMode ??
                          defaultReaderMode) {
                        ReaderMode.singleVertical =>
                          MultiChapterPagedReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            scrollDirection: Axis.vertical,
                            showReaderLayoutAnimation:
                                showReaderLayoutAnimation,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        ReaderMode.singleHorizontalRTL =>
                          MultiChapterPagedReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            reverse: true,
                            showReaderLayoutAnimation:
                                showReaderLayoutAnimation,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        ReaderMode.singleHorizontalLTR =>
                          MultiChapterPagedReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        ReaderMode.continuousHorizontalRTL =>
                          MultiChapterContinuousReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            effectiveReaderMode:
                                ReaderMode.continuousHorizontalRTL,
                            showReaderLayoutAnimation:
                                showReaderLayoutAnimation,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        ReaderMode.continuousHorizontalLTR =>
                          MultiChapterContinuousReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            scrollDirection: Axis.horizontal,
                            effectiveReaderMode:
                                ReaderMode.continuousHorizontalLTR,
                            showReaderLayoutAnimation:
                                showReaderLayoutAnimation,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        ReaderMode.continuousVertical =>
                          MultiChapterContinuousReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            effectiveReaderMode: ReaderMode.continuousVertical,
                            showReaderLayoutAnimation:
                                showReaderLayoutAnimation,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        ReaderMode.webtoon => MultiChapterContinuousReaderMode(
                          chapter: chapterData,
                          manga: data,
                          saveOnExit: saveOnExit,
                          showReaderLayoutAnimation: showReaderLayoutAnimation,
                          chapterPages: chapterPagesData,
                          openAtEnd: openAtEnd,
                          readerScanlatorGroup:
                              readerScanlatorGroup ??
                              scanlatorGroupOf(chapterData),
                        ),
                        ReaderMode.defaultReader ||
                        null => switch (defaultReaderMode ??
                            ReaderMode.singleHorizontalRTL) {
                          ReaderMode.singleHorizontalLTR =>
                            MultiChapterPagedReaderMode(
                              chapter: chapterData,
                              manga: data,
                              saveOnExit: saveOnExit,
                              chapterPages: chapterPagesData,
                              openAtEnd: openAtEnd,
                              readerScanlatorGroup:
                                  readerScanlatorGroup ??
                                  scanlatorGroupOf(chapterData),
                            ),
                          ReaderMode.singleHorizontalRTL =>
                            MultiChapterPagedReaderMode(
                              chapter: chapterData,
                              manga: data,
                              saveOnExit: saveOnExit,
                              reverse: true,
                              showReaderLayoutAnimation:
                                  showReaderLayoutAnimation,
                              chapterPages: chapterPagesData,
                              openAtEnd: openAtEnd,
                              readerScanlatorGroup:
                                  readerScanlatorGroup ??
                                  scanlatorGroupOf(chapterData),
                            ),
                          ReaderMode.continuousHorizontalLTR =>
                            MultiChapterContinuousReaderMode(
                              chapter: chapterData,
                              manga: data,
                              saveOnExit: saveOnExit,
                              scrollDirection: Axis.horizontal,
                              effectiveReaderMode:
                                  ReaderMode.continuousHorizontalLTR,
                              showReaderLayoutAnimation:
                                  showReaderLayoutAnimation,
                              chapterPages: chapterPagesData,
                              openAtEnd: openAtEnd,
                              readerScanlatorGroup:
                                  readerScanlatorGroup ??
                                  scanlatorGroupOf(chapterData),
                            ),
                          ReaderMode.continuousHorizontalRTL =>
                            MultiChapterContinuousReaderMode(
                              chapter: chapterData,
                              manga: data,
                              saveOnExit: saveOnExit,
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              effectiveReaderMode:
                                  ReaderMode.continuousHorizontalRTL,
                              showReaderLayoutAnimation:
                                  showReaderLayoutAnimation,
                              chapterPages: chapterPagesData,
                              openAtEnd: openAtEnd,
                              readerScanlatorGroup:
                                  readerScanlatorGroup ??
                                  scanlatorGroupOf(chapterData),
                            ),
                          ReaderMode.singleVertical =>
                            MultiChapterPagedReaderMode(
                              chapter: chapterData,
                              manga: data,
                              saveOnExit: saveOnExit,
                              scrollDirection: Axis.vertical,
                              showReaderLayoutAnimation:
                                  showReaderLayoutAnimation,
                              chapterPages: chapterPagesData,
                              openAtEnd: openAtEnd,
                              readerScanlatorGroup:
                                  readerScanlatorGroup ??
                                  scanlatorGroupOf(chapterData),
                            ),
                          ReaderMode.continuousVertical =>
                            MultiChapterContinuousReaderMode(
                              chapter: chapterData,
                              manga: data,
                              saveOnExit: saveOnExit,
                              effectiveReaderMode:
                                  ReaderMode.continuousVertical,
                              showReaderLayoutAnimation:
                                  showReaderLayoutAnimation,
                              chapterPages: chapterPagesData,
                              openAtEnd: openAtEnd,
                              readerScanlatorGroup:
                                  readerScanlatorGroup ??
                                  scanlatorGroupOf(chapterData),
                            ),
                          ReaderMode.webtoon ||
                          _ => MultiChapterContinuousReaderMode(
                            chapter: chapterData,
                            manga: data,
                            saveOnExit: saveOnExit,
                            showReaderLayoutAnimation:
                                showReaderLayoutAnimation,
                            chapterPages: chapterPagesData,
                            openAtEnd: openAtEnd,
                            readerScanlatorGroup:
                                readerScanlatorGroup ??
                                scanlatorGroupOf(chapterData),
                          ),
                        },
                      };
                      return PageTranslationScope(
                        seriesLanguage: data.source?.lang,
                        child: reader,
                      );
                    },
                    refresh: () => ref.refresh(
                      chapterPagesProvider(chapterId: chapterId).future,
                    ),
                    wrapper: readerStatus,
                    loadingWidget: loadingChapter,
                  );
                },
                refresh: () => ref.refresh(chapterProviderWithIndex.future),
                wrapper: readerStatus,
                loadingWidget: loadingChapter,
              );
            },
            refresh: () => ref.refresh(mangaProvider.future),
            skipLoadingOnReload: true,
            wrapper: readerStatus,
            loadingWidget: loadingChapter,
          ),
        ),
      ),
    );
  }
}

/// Shown while a chapter's pages are fetched: the chapter's name on top, the
/// muted Kuchie brush mark, which keeps moving while it waits, and a retry
/// once it times out. The glass back button and the back gesture leave.
class _ReaderChapterLoading extends StatefulWidget {
  const _ReaderChapterLoading({
    required this.onRetry,
    required this.modeLabel,
    this.chapterName,
    this.pageCount,
  });

  final VoidCallback onRetry;

  /// The reading mode it opens in, shown at the bottom as the reader will.
  final String modeLabel;

  /// Known before the pages are: shown as 1 / n.
  final int? pageCount;

  /// Null until known, and where the reader won't keep it on screen.
  final String? chapterName;

  @override
  State<_ReaderChapterLoading> createState() => _ReaderChapterLoadingState();
}

class _ReaderChapterLoadingState extends State<_ReaderChapterLoading> {
  late final Timer _delay;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    // A quick cache hit shows the chapter without a loader flashing first.
    _delay = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.chapterName;
    return Stack(
      children: [
        if (name != null)
          Align(
            alignment: Alignment.topCenter,
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: ReaderChapterStartLabel(chapterName: name),
            ),
          ),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                AnimatedOpacity(
                  opacity: _visible ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: ReaderPageLoader(size: 56, onRetry: widget.onRetry),
                ),
              ],
            ),
          ),
        ),
        // Where the reader shows them once the pages are in.
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  ReaderOverlayBadge(text: widget.modeLabel, dark: true),
                  if (widget.pageCount case final count?)
                    ReaderOverlayBadge(text: '1 / $count', dark: true),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

T? _usePinned<T extends Object>(T? value, int key) {
  final pinned = useRef<({int key, T value})?>(null);
  final current = pinned.value;
  if (current != null && current.key == key) return current.value;
  if (value == null) return null;
  pinned.value = (key: key, value: value);
  return value;
}
