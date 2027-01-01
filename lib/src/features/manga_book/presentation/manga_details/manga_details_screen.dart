// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../routes/navigation.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../utils/platform/platform_runtime.dart';
import '../../../../utils/source_page_url.dart';
import '../../../../utils/theme/brand.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/desktop/desktop_window.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/in_app_web_view.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/ios/side_bar.dart';
import '../../../../widgets/keeps_list_place.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../browse_center/presentation/source_manga_list/controller/source_manga_controller.dart';
import '../../../library/presentation/category/controller/edit_category_controller.dart';
import '../../../library/presentation/library/combine_picker_screen.dart';
import '../../../library/presentation/library/controller/library_controller.dart';
import '../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../library/presentation/library/controller/source_groups.dart';
import '../../../local_collection/data/files/files_beside_server.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../migration/domain/migration_models.dart';
import '../../../migration/presentation/screens/migration_global_search_screen.dart';
import '../../../offline/data/server_reachability.dart';
import '../../../offline/presentation/server_unreachable_banner.dart';
import '../../../security/app_security.dart';
import '../../../settings/presentation/appearance/widgets/manga_thumbnail_backdrop/manga_thumbnail_backdrop_tile.dart';
import '../../../settings/presentation/appearance/widgets/show_recommendations/show_recommendations_tile.dart';
import '../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../tracking/presentation/tracker_ahead_prompt.dart';
import '../../domain/chapter/chapter_model.dart';
import '../../domain/manga/manga_model.dart';
import '../../widgets/chapter_actions/chapter_bulk_actions.dart';
import '../../widgets/chapter_actions/multi_chapters_actions_bottom_app_bar.dart';
import 'controller/chapter_list_entry.dart';
import 'controller/manga_details_controller.dart';
import 'controller/resume_chapter.dart';
import 'controller/series_chapters.dart';
import 'manga_edit_screen.dart';
import 'manga_notes_screen.dart';
import 'server_web_url.dart';
import 'widgets/add_to_library_category.dart';
import 'widgets/big_screen_manga_details.dart';
import 'widgets/chapter_download_presets_button.dart';
import 'widgets/chapter_grid_tile.dart';
import 'widgets/chapter_list_tile.dart';
import 'widgets/edit_manga_category_dialog.dart';
import 'widgets/manga_chapter_organizer.dart';
import 'widgets/manga_description.dart';
import 'widgets/manga_details_app_bar.dart';
import 'widgets/manga_notes_dialog.dart';
import 'widgets/series_header.dart';
import 'widgets/series_info_column.dart';
import 'widgets/small_screen_manga_details.dart';
import 'widgets/source_menu.dart';

class MangaDetailsScreen extends HookConsumerWidget {
  const MangaDetailsScreen({super.key, required this.mangaId, this.categoryId});
  final int mangaId;
  final int? categoryId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A combined series is one page, whichever source it was opened from.
    final mangaId = ref.watch(seriesPageIdProvider(this.mangaId));
    final sources = ref.watch(sourceGroupProvider(mangaId));
    final mangaProvider = mangaWithIdProvider(mangaId: mangaId);
    final chapterListFilteredProvider = mangaChapterListWithFilterProvider(
      mangaId: mangaId,
    );
    final chapterListEntriesProvider = mangaChapterListEntriesProvider(
      mangaId: mangaId,
    );

    // The page shows the series as the reader edited it.
    final manga = ref
        .watch(mangaProvider)
        .whenData((manga) => manga?.withEdits());
    final filteredChapterList = ref.watch(chapterListFilteredProvider);
    final chapterListEntries = ref.watch(chapterListEntriesProvider);
    final chapters = ref
        .watch(
          seriesChaptersProvider(chapterListOf(mangaId, everyScanlator: true)),
        )
        .chapters
        .value;
    final firstUnreadChapter = ref.watch(resumeChapterProvider(mangaId));
    // The chapters know of a read before the series itself is fetched again.
    final started =
        chapters?.any(chapterStarted) ??
        manga.value?.user.lastReadChapter?.hasReadingProgress == true;
    final resumeLabel = started ? context.l10n.resume : context.l10n.start;

    final infoExpansion = useMemoized(SeriesInfoExpansion.new, [mangaId]);
    useEffect(() => infoExpansion.dispose, [infoExpansion]);

    final selectedChapters = useState<Map<int, ChapterDto>>({});
    // "Select" opens the bar with nothing picked yet.
    final selectMode = useState(false);
    useEffect(() {
      void leaveWhenEmpty() {
        if (selectedChapters.value.isEmpty) selectMode.value = false;
      }

      selectedChapters.addListener(leaveWhenEmpty);
      return () => selectedChapters.removeListener(leaveWhenEmpty);
    }, [selectedChapters]);
    final selecting = selectMode.value || selectedChapters.value.isNotEmpty;
    final offline = ref.watch(serverUnreachableProvider);
    final twoColumn = context.windowSizeClass >= WindowSizeClass.expanded;
    final chapterPlace = useMemoized(GlobalKey.new, [mangaId]);
    final compactGlass = !twoColumn && supportsAppleGlass(context);
    final aside = SideControls.aside(context);
    // Liquid Glass devices keep Start in the page unless asked to float it.
    // On its side a phone never floats it: it would cover the chapter list.
    final floatingStart = ref.watch(floatingStartButtonProvider).ifNull();
    final inlineStart =
        context.isLandscapePhone || (compactGlass && !floatingStart);
    final showResumeFab =
        !twoColumn && !inlineStart && firstUnreadChapter != null && !selecting;
    void openNextChapter() {
      final chapter = firstUnreadChapter;
      if (chapter == null) return;
      ReaderRoute(
        mangaId: chapter.mangaId,
        chapterId: chapter.id,
        showReaderLayoutAnimation: true,
      ).push(context);
    }

    // Focus the page scope during selection so Esc clears selection before global Back.
    final pageScope = useMemoized(FocusScopeNode.new);
    useEffect(() => pageScope.dispose, [pageScope]);
    final wasSelecting = usePrevious(selecting);
    useEffect(() {
      if (selecting && wasSelecting == false) pageScope.requestFocus();
      return null;
    }, [selecting]);

    // Only the app bar listens to scroll changes, avoiding chapter-list rebuilds on scroll.
    final scrollPx = useMemoized(() => ValueNotifier<double>(0.0));
    useEffect(() => scrollPx.dispose, const []);

    // Capture the container so deferred invalidations survive screen disposal.
    final providerContainer = ProviderScope.containerOf(context, listen: false);

    final mangaRefresh = useCallback(([bool onlineFetch = false]) async {
      await ref.read(mangaProvider.notifier).refresh();
      // Screen may be disposed during the refresh → don't invalidate a dead ref.
      if (!context.mounted) return;
      // Defer invalidation past the frame; an await may resume during build.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => providerContainer.invalidate(categoryControllerProvider),
      );
    }, [mangaProvider, providerContainer]);

    final chapterListRefresh = useCallback(([bool onlineFetch = false]) async {
      // An action saved after the page closed.
      if (!context.mounted) return;
      await Future.wait([
        for (final id in sources?.mangaIds ?? [mangaId])
          ref
              .read(mangaChapterListProvider(mangaId: id).notifier)
              .refresh(onlineFetch),
      ]);
    }, [context, mangaId, sources]);

    final refresh = useCallback(([bool onlineFetch = false]) async {
      // Bulk callbacks may arrive after the screen has been disposed.
      if (!context.mounted) return;
      // Progress shows on the line above the chapter list, not as toasts.
      await mangaRefresh(onlineFetch);
      // mangaRefresh can return after disposal without throwing; recheck before chapterListRefresh.
      if (!context.mounted) return;
      await chapterListRefresh(onlineFetch);
      if (onlineFetch) {
        // Await the refetch result; invalidation alone cannot confirm success.
        final result = await AsyncValue.guard(
          () => ref.read(mangaProvider.future),
        );
        if (!context.mounted) return;
        if (result.hasError) {
          ref
              .read(toastProvider)
              ?.showError(context.l10n.errorSomethingWentWrong);
        }
      }
    }, [context, mangaRefresh, chapterListRefresh]);

    useEffect(() {
      // Cached data shows at once; the refetch waits for the push to finish
      // so its parsing and rebuild never land mid-animation.
      if (filteredChapterList.isNotLoading && manga.isNotLoading) {
        runAfterAnimations(() {
          if (context.mounted) refresh();
        });
      }
      return;
    }, []);

    // A tracker that read further than this library offers its progress,
    // once a launch per series. Only series bound to a tracker ask it.
    final tracked = manga.value?.trackRecords.nodes.isNotEmpty ?? false;
    final chaptersShown = chapters != null;
    useEffect(() {
      if (tracked && chaptersShown && !offline) {
        runAfterAnimations(() {
          if (context.mounted) {
            offerTrackerProgressOnOpen(context, ref, mangaId);
          }
        });
      }
      return null;
    }, [tracked, chaptersShown, mangaId]);

    void openEditCategories() => Future.microtask(() {
      if (!context.mounted) return null;
      return showDialog(
        context: context,
        builder: (context) => EditMangaCategoryDialog(mangaId: mangaId),
        animationStyle: context.motionStyle,
      );
    });

    // Search every source for this series; a picked result migrates here
    // and this page becomes the new series' page.
    Future<void> startSeriesMigration(
      BuildContext context,
      int mangaId,
      dynamic manga,
    ) async {
      if (manga is! MangaDto) return;
      final router = GoRouter.of(context);
      final Object? movedTo = context.usesDesktopShell
          ? await showGeneralDialog<int>(
              context: context,
              barrierColor: Colors.transparent,
              pageBuilder: (window, _, _) => DesktopWindow(
                onClose: () => Navigator.of(window).pop(),
                child: MigrationGlobalSearchScreen(
                  sourceManga: manga,
                  migrateHere: true,
                  onClose: () => Navigator.of(window).pop(),
                ),
              ),
            )
          : await MigrationGlobalSearchRoute(
              $extra: MigrationRouteData(sourceManga: manga, migrateHere: true),
            ).push<Object?>(context);
      providerContainer.invalidate(mangaWithIdProvider(mangaId: mangaId));
      providerContainer.invalidate(mangaChapterListProvider(mangaId: mangaId));
      if (movedTo is int && movedTo != mangaId) {
        unawaited(
          router.pushReplacement(MangaRoute(mangaId: movedTo).location),
        );
      }
    }

    void openInBrowser(String url) =>
        openInAppWebView(context, url, toast: ref.read(toastProvider));

    Future<void> shareSeries(
      BuildContext context,
      MangaDto manga,
      String url,
    ) async {
      if (!contentSharingAllowed(context)) return;
      if (kIsWeb || isDesktopPlatform) {
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) {
          ref.read(toastProvider)?.showCopied(url);
        }
        return;
      }
      await SharePlus.instance.share(
        ShareParams(uri: Uri.parse(url), title: manga.title),
      );
    }

    void openOnServer() {
      final url = serverMangaWebUrl(ref, mangaId);
      if (url != null) openInBrowser(url);
    }

    void openMangaNotes(BuildContext context, MangaDto manga) {
      final dialog = MangaNotesDialog(
        mangaId: mangaId,
        seriesTitle: manga.title,
        initialNotes: manga.webUiNotes ?? '',
        existingMetas: {for (final m in manga.meta) m.key: m.value},
      );
      if (twoColumn) {
        showDialog(
          context: context,
          builder: (_) => dialog,
          animationStyle: context.motionStyle,
        );
      } else {
        Navigator.of(context).push(
          TypingPageRoute<void>(
            builder: (_) => MangaNotesScreen(
              mangaId: mangaId,
              seriesTitle: manga.title,
              initialNotes: manga.webUiNotes ?? '',
              existingMetas: {for (final m in manga.meta) m.key: m.value},
            ),
          ),
        );
      }
    }

    // Popping the detail shell can dispose this screen without a route pop; run exit bookkeeping once.
    final latestManga = useRef(manga);
    latestManga.value = manga;
    final libraryChecked = useRef(false);
    void refreshLibraryAfterExit() {
      if (libraryChecked.value || categoryId == null) return;
      libraryChecked.value = true;
      final id = categoryId!;
      final current = latestManga.value;
      // Every action re-fetches the series; mid-refetch, assume it changed.
      final fresh = current.isLoading ? null : current.value;
      // Wait for the pop to finish: a library reload re-sorts and rebuilds
      // the whole grid, which stutters the swipe-back.
      runAfterAnimations(() {
        if (!providerContainer.read(libraryMangaListProvider.exists)) return;
        final listed = providerContainer
            .read(libraryMangaListProvider)
            .value
            ?.where((m) => m.id == mangaId)
            .firstOrNull;
        if (!libraryEntryOutdated(listed, fresh)) return;
        providerContainer.invalidate(libraryMangaListProvider);
        providerContainer.invalidate(categoryMangaListProvider(id));
      });
    }

    useEffect(() => refreshLibraryAfterExit, const []);

    final topBar = showsMergedTopBar(context);
    // Only series whose own link is unknown need their source's site.
    final sourceId = manga.value?.source?.id;
    final homeUrl = manga.value?.realUrl.isBlank == true && sourceId.isNotBlank
        ? ref.watch(sourceProvider(sourceId!)).value?.homeUrl
        : null;
    final page = PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          refreshLibraryAfterExit();
        } else {
          selectedChapters.value = {};
        }
      },
      child: manga.showUiWhenData(
        context,
        (data) {
          // Medium windows suppress the page AppBar, so the shell slot must carry its controls.
          final inLibrary = data?.user.inLibrary.ifNull() ?? false;
          final siteUrl = sourcePageUrl(
            realUrl: data?.realUrl,
            url: data?.url,
            homeUrl: homeUrl,
          );
          final coverBehindBar =
              compactGlass &&
              !offline &&
              data != null &&
              data.displayCoverUrl.isNotBlank &&
              resolveMangaThumbnailBackdrop(
                override: ref.watch(mangaThumbnailBackdropProvider),
                twoColumn: twoColumn,
              );
          void openChapterFilters() => showAppBottomSheet<void>(
            context: context,
            builder: (_) =>
                MangaChapterOrganizer(mangaId: mangaId, inSheet: true),
          );
          final webSources = webViewSources(ref, mangaId);
          final canReset = chapters?.any(chapterStarted) ?? false;
          final overflowMenu = <AppleGlassToolbarMenuItem>[
            if (!twoColumn && (chapters?.isNotEmpty ?? false))
              AppleGlassToolbarMenuItem(
                id: 'select',
                title: context.l10n.select,
                symbol: 'checkmark.circle',
                fallbackIcon: FluentIcons.checkbox_unchecked_24_regular,
                onSelected: () => selectMode.value = true,
              ),
            if (siteUrl != null)
              AppleGlassToolbarMenuItem(
                id: 'share',
                title: context.l10n.share,
                symbol: 'square.and.arrow.up',
                fallbackIcon: FluentIcons.share_24_regular,
                onSelected: () => shareSeries(context, data!, siteUrl),
              ),
            if (inLibrary)
              AppleGlassToolbarMenuItem(
                id: 'edit-category',
                title: context.l10n.editCategory,
                symbol: 'folder',
                fallbackIcon: FluentIcons.folder_24_regular,
                onSelected: openEditCategories,
              ),
            // The page shows notes only once there are some; they start here.
            if (data != null)
              AppleGlassToolbarMenuItem(
                id: 'notes',
                title: data.webUiNotes.isNotBlank
                    ? context.l10n.editNotes
                    : context.l10n.notes,
                symbol: 'square.and.pencil',
                fallbackIcon: FluentIcons.note_edit_24_regular,
                onSelected: () => openMangaNotes(context, data),
              ),
            if (inLibrary)
              AppleGlassToolbarMenuItem(
                id: 'migrate',
                title: context.l10n.migrate,
                symbol: 'arrow.left.arrow.right',
                fallbackIcon: FluentIcons.arrow_swap_24_regular,
                onSelected: () => startSeriesMigration(context, mangaId, data),
              ),
            if (inLibrary && data != null)
              AppleGlassToolbarMenuItem(
                id: 'combine',
                title: localText(context, 'Combine with…', 'Gabungkan dengan…'),
                symbol: 'square.stack.3d.up',
                fallbackIcon: FluentIcons.layer_24_regular,
                onSelected: () => openCombinePicker(
                  context,
                  mangaId: mangaId,
                  title: data.title,
                ),
              ),
            AppleGlassToolbarMenuItem(
              id: 'refresh',
              title: context.l10n.refresh,
              symbol: 'arrow.clockwise',
              fallbackIcon: FluentIcons.arrow_clockwise_24_regular,
              onSelected: () => refresh(true),
            ),
            if (canReset)
              AppleGlassToolbarMenuItem(
                id: 'reset-progress',
                title: localText(
                  context,
                  'Reset reading progress',
                  'Reset progres baca',
                ),
                symbol: 'arrow.counterclockwise',
                fallbackIcon: FluentIcons.arrow_reset_24_regular,
                onSelected: () => resetReadingProgress(
                  context,
                  ref,
                  sources?.mangaIds ?? [mangaId],
                  refresh: (_) => chapterListRefresh(),
                ),
              ),
            if (inLibrary)
              AppleGlassToolbarMenuItem(
                id: 'remove-from-library',
                title: localText(
                  context,
                  'Remove from library',
                  'Hapus dari perpustakaan',
                ),
                symbol: 'trash',
                fallbackIcon: FluentIcons.delete_24_regular,
                destructive: true,
                onSelected: () async {
                  final toast = ref.read(toastProvider);
                  final removed = await AsyncValue.guard(
                    () => removeFromLibraryAsked(context, mangaId),
                  );
                  removed.showToastOnError(toast);
                  await mangaRefresh();
                },
              ),
            if (data != null)
              AppleGlassToolbarMenuItem(
                id: 'web-view',
                title: localText(context, 'Open in WebView', 'Buka di WebView'),
                symbol: 'globe',
                fallbackIcon: FluentIcons.globe_24_regular,
                onSelected: webSources.isEmpty
                    ? () => MangaDescription.openWebView(context, ref, data)
                    : null,
                children: [
                  for (final source in webSources)
                    AppleGlassToolbarMenuItem(
                      id: 'web-view-${source.mangaId}',
                      title: webViewSourceLabel(webSources, source),
                      symbol: 'globe',
                      fallbackIcon: FluentIcons.globe_24_regular,
                      onSelected: () => MangaDescription.openWebView(
                        context,
                        ref,
                        data,
                        source: source.mangaId,
                      ),
                    ),
                ],
              ),
            if (!answeredHere(ref.watch, mangaId))
              AppleGlassToolbarMenuItem(
                id: 'open-server',
                title: context.l10n.openOnServer,
                symbol: 'server.rack',
                fallbackIcon: FluentIcons.server_24_regular,
                onSelected: openOnServer,
              ),
            if (data?.isDocument != true &&
                ref.watch(showRecommendationsProvider).ifNull(true) &&
                ref.watch(recommendsInOverflowProvider).ifNull(false))
              AppleGlassToolbarMenuItem(
                id: 'recommendations',
                title: context.l10n.seeRecommendations,
                symbol: 'lightbulb',
                fallbackIcon: FluentIcons.lightbulb_24_regular,
                onSelected: () => RecommendsRoute(
                  mangaId: mangaId,
                  mangaTitle: data?.title,
                ).push(context),
              ),
          ];
          final groupedActions = [
            if (inLibrary)
              AppleGlassToolbarAction(
                id: 'manga-edit',
                symbol: 'pencil',
                label: context.l10n.editInfo,
                fallbackIcon: FluentIcons.edit_24_regular,
                onPressed: () => openMangaEdit(context, mangaId),
              ),
            AppleGlassToolbarAction(
              id: 'manga-overflow',
              symbol: 'ellipsis',
              label: context.l10n.more,
              fallbackIcon: FluentIcons.more_vertical_24_regular,
              onPressed: null,
              menu: overflowMenu,
            ),
          ];
          // The strip beside an open iPhone Duo's page has room for Edit and
          // More; the menu holds the rest.
          final gathered = twoColumn && aside;
          final pageActions = [
            if (gathered)
              AppleGlassToolbar(joined: true, actions: groupedActions),
            if (twoColumn && !gathered && inLibrary && data != null)
              IconButton(
                tooltip: context.l10n.notes,
                icon: const Icon(FluentIcons.note_edit_24_regular),
                onPressed: () => openMangaNotes(context, data),
              ),
            if (twoColumn && !gathered && inLibrary)
              IconButton(
                tooltip: context.l10n.migrate,
                icon: const Icon(FluentIcons.arrow_swap_24_regular),
                onPressed: () => startSeriesMigration(context, mangaId, data),
              ),
            if (twoColumn && !gathered && inLibrary)
              IconButton(
                tooltip: context.l10n.editInfo,
                icon: const Icon(FluentIcons.edit_24_regular),
                onPressed: () => openMangaEdit(context, mangaId),
              ),
            if (twoColumn && !gathered && inLibrary)
              AppleGlassToolbarButton(
                id: 'manga-edit-category',
                symbol: 'tag',
                label: context.l10n.editCategory,
                fallbackIcon: FluentIcons.tag_24_regular,
                onPressed: openEditCategories,
              ),
            if (twoColumn && !gathered && siteUrl != null)
              IconButton(
                tooltip: context.l10n.share,
                icon: const Icon(FluentIcons.share_24_regular),
                onPressed: () => shareSeries(context, data!, siteUrl),
              ),
            if (!twoColumn && !compactGlass)
              AppleGlassToolbarButton(
                id: 'manga-chapter-filters',
                symbol: 'line.3.horizontal.decrease',
                label: context.l10n.filter,
                fallbackIcon: FluentIcons.filter_24_regular,
                onPressed: openChapterFilters,
              ),
            // Download, Edit and More share one glass capsule, as iOS
            // groups a bar's related buttons.
            if (!twoColumn)
              if (compactGlass && data != null && !data.isLocalSource)
                ChapterDownloadPresetsButton(
                  glassToolbar: true,
                  chapterList: ref.watch(
                    mangaChapterListForBulkActionsProvider(mangaId: mangaId),
                  ),
                  refresh: chapterListRefresh,
                  joinedWith: groupedActions,
                )
              else
                AppleGlassToolbar(joined: true, actions: groupedActions),
          ];
          final barActions = selecting && !twoColumn
              ? [
                  AppleGlassToolbar(
                    joined: true,
                    actions: chapterSelectionTools(
                      context,
                      chapters: filteredChapterList.value ?? const [],
                      selected: selectedChapters,
                    ),
                  ),
                ]
              : pageActions;
          final scaffold = FocusScope(
            node: pageScope,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape &&
                  selecting) {
                selectedChapters.value = {};
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Scaffold(
              extendBodyBehindAppBar:
                  !twoColumn &&
                  !offline &&
                  (!compactGlass || coverBehindBar || aside),
              appBar: topBar
                  ? null
                  : MangaDetailsAppBar(
                      title: twoColumn
                          ? SeriesAppBarTitle(
                              title: data?.title ?? context.l10n.manga,
                            )
                          : Text(data?.title ?? context.l10n.manga),
                      scrollOffset: scrollPx,
                      coverBehindBar: coverBehindBar,
                      twoColumn: twoColumn,
                      aside: aside,
                      actions: barActions,
                    ),
              endDrawerEnableOpenDragGesture: false,
              floatingActionButton: showResumeFab
                  ? BrandFab(
                      label: Text(resumeLabel),
                      icon: const Icon(FluentIcons.play_24_regular),
                      onPressed: openNextChapter,
                    )
                  : null,
              // Keep the banner above content so it cannot cover the hero image.
              body: Column(
                children: [
                  SafeArea(
                    top: false,
                    bottom: false,
                    child: ServerUnreachableBanner(onRetry: refresh),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            // Only the page itself: a nested list must not
                            // move the bar.
                            if (n.depth == 0 &&
                                n.metrics.axis == Axis.vertical) {
                              scrollPx.value = n.metrics.pixels;
                            }
                            return false;
                          },
                          // One column and two each have a chapter list of
                          // their own, which would open at the first chapter.
                          child: KeepsListPlace(
                            key: chapterPlace,
                            layout: twoColumn
                                ? 'two columns'
                                : (
                                    context.windowSizeClass,
                                    context.isLandscapePhone,
                                  ),
                            idOf: (widget) => switch (widget) {
                              ChapterListTile(:final chapter) => chapter.id,
                              ChapterGridTile(:final chapter) => chapter.id,
                              _ => null,
                            },
                            ids: () => [
                              for (final entry
                                  in chapterListEntries.value ??
                                      const <MangaChapterListEntry>[])
                                if (entry is MangaChapterEntry)
                                  entry.chapter.id,
                            ],
                            child: data != null
                                ? twoColumn
                                      ? BigScreenMangaDetails(
                                          expansion: infoExpansion,
                                          chapterList: chapterListEntries,
                                          manga: data,
                                          mangaId: mangaId,
                                          onRefresh: refresh,
                                          onDescriptionRefresh: mangaRefresh,
                                          onMigrate: () => startSeriesMigration(
                                            context,
                                            mangaId,
                                            data,
                                          ),
                                          onListRefresh: chapterListRefresh,
                                          selectedChapters: selectedChapters,
                                        )
                                      : SmallScreenMangaDetails(
                                          showResumeFab: showResumeFab,
                                          onOpenChapterFilters: compactGlass
                                              ? openChapterFilters
                                              : null,
                                          continueReading:
                                              inlineStart &&
                                                  firstUnreadChapter != null
                                              ? (
                                                  // In the page there is room
                                                  // to say it in full.
                                                  label: started
                                                      ? context
                                                            .l10n
                                                            .continueReading
                                                      : context
                                                            .l10n
                                                            .startReading,
                                                  chapter:
                                                      firstUnreadChapter.name,
                                                  // Dimmed, not gone: the
                                                  // rows stay under the finger.
                                                  open: selecting
                                                      ? null
                                                      : openNextChapter,
                                                )
                                              : null,
                                          chapterList: chapterListEntries,
                                          manga: data,
                                          mangaId: mangaId,
                                          onRefresh: refresh,
                                          onDescriptionRefresh: mangaRefresh,
                                          onMigrate: () => startSeriesMigration(
                                            context,
                                            mangaId,
                                            data,
                                          ),
                                          onListRefresh: chapterListRefresh,
                                          selectedChapters: selectedChapters,
                                          selecting: selecting,
                                        )
                                : Emoticons(
                                    title: context.l10n.noMangaFound,
                                    button: TextButton(
                                      onPressed: refresh,
                                      child: Text(context.l10n.refresh),
                                    ),
                                  ),
                          ),
                        ),
                        if (selecting && !twoColumn)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: SafeArea(
                              top: false,
                              bottom: false,
                              child: MultiChaptersActionsBottomAppBar(
                                seriesUrl: data?.realUrl,
                                afterOptionSelected: chapterListRefresh,
                                selectedChapters: selectedChapters,
                                chapterList: filteredChapterList.value,
                                onSelectAll: () => selectedChapters.value = {
                                  for (final chapter
                                      in filteredChapterList.value ??
                                          const <ChapterDto>[])
                                    chapter.id: chapter,
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
          return titleTopBarSlot(
            topBar: topBar,
            leading: detailNavigationBackButton(context),
            title: twoColumn
                ? SeriesAppBarTitle(title: data?.title ?? context.l10n.manga)
                : Text(data?.title ?? context.l10n.manga),
            actions: barActions,
            child: scaffold,
          );
        },
        refresh: refresh,
        wrapper: (body) {
          final topBar = showsMergedTopBar(context);
          final title = Text(context.l10n.manga);
          final scaffold = Scaffold(
            appBar: topBar ? null : SideAppBar(AppBar(title: title)),
            body: body,
          );
          return titleTopBarSlot(
            topBar: topBar,
            leading: detailNavigationBackButton(context),
            title: title,
            child: scaffold,
          );
        },
      ),
    );
    return DesktopPageLayoutScope(
      layout: DesktopPageLayout.fullBleed,
      child: page,
    );
  }
}

/// What the bar on top offers while chapters are picked. The bar below counts
/// them, selects all and closes.
List<AppleGlassToolbarAction> chapterSelectionTools(
  BuildContext context, {
  required List<ChapterDto> chapters,
  required ValueNotifier<Map<int, ChapterDto>> selected,
}) {
  final none = selected.value.isEmpty;
  void pick(Iterable<ChapterDto> picked, {bool keep = false}) =>
      selected.value = {
        if (keep) ...selected.value,
        for (final chapter in picked) chapter.id: chapter,
      };
  bool isPicked(ChapterDto chapter) => selected.value.containsKey(chapter.id);
  return [
    AppleGlassToolbarAction(
      id: 'chapter-selection-invert',
      symbol: 'arrow.left.arrow.right',
      label: localText(context, 'Invert selection', 'Balik pilihan'),
      fallbackIcon: FluentIcons.arrow_swap_24_regular,
      onPressed: () => pick(chapters.where((chapter) => !isPicked(chapter))),
    ),
    AppleGlassToolbarAction(
      id: 'chapter-selection-options',
      symbol: 'ellipsis',
      label: context.l10n.more,
      fallbackIcon: FluentIcons.more_vertical_24_regular,
      onPressed: null,
      menu: [
        AppleGlassToolbarMenuItem(
          id: 'select-next-10',
          title: context.l10n.selectNext10,
          symbol: '10.circle',
          fallbackIcon: FluentIcons.task_list_ltr_24_regular,
          onSelected: none
              ? null
              : () {
                  final last = selected.value.keys.last;
                  final from = chapters.indexWhere((c) => c.id == last);
                  if (from < 0) return;
                  pick(chapters.skip(from + 1).take(10), keep: true);
                },
        ),
        AppleGlassToolbarMenuItem(
          id: 'select-below',
          title: context.l10n.selectBelow,
          symbol: 'arrow.down',
          fallbackIcon: FluentIcons.arrow_down_24_regular,
          onSelected: none
              ? null
              : () {
                  final from = chapters.indexWhere(isPicked);
                  if (from < 0) return;
                  pick(chapters.skip(from + 1), keep: true);
                },
        ),
        AppleGlassToolbarMenuItem(
          id: 'select-in-between',
          title: context.l10n.selectInBetween,
          symbol: 'arrow.up.and.down.text.horizontal',
          fallbackIcon: FluentIcons.arrow_autofit_height_24_regular,
          onSelected: none
              ? null
              : () {
                  final from = chapters.indexWhere(isPicked);
                  if (from < 0) return;
                  final to = chapters.lastIndexWhere(isPicked);
                  pick(chapters.getRange(from, to + 1));
                },
        ),
        AppleGlassToolbarMenuItem(
          id: 'select-unread',
          title: context.l10n.selectUnread,
          symbol: 'checklist.unchecked',
          fallbackIcon: FluentIcons.multiselect_ltr_24_regular,
          onSelected: () =>
              pick(chapters.where((c) => !c.user.isRead.ifNull())),
        ),
      ],
    ),
  ];
}
