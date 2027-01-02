// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/app_sizes.dart';
import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../routes/navigation.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/launch_url_in_web.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/pop_on_change.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../utils/source_page_url.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/blurred_cover.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/in_app_web_view.dart';
import '../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../widgets/ios/apple_glass_popup_button.dart';
import '../../../../../widgets/manga_cover/list/manga_cover_descriptive_list_tile.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../widgets/server_image.dart';
import '../../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../../library/presentation/library/controller/source_groups.dart';
import '../../../../local_collection/data/files/files_beside_server.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/presentation/appearance/widgets/manga_thumbnail_backdrop/manga_thumbnail_backdrop_tile.dart';
import '../../../../tracking/presentation/hub/track_sheet.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/manga/manga_model.dart';
import '../../manga_thumbnail_viewer/cover_viewer.dart';
import '../controller/manga_details_controller.dart';
import '../controller/next_update_controller.dart';
import '../controller/series_chapters.dart';
import '../controller/series_details_loading.dart';
import '../manga_edit_screen.dart';
import '../manga_notes_screen.dart';
import '../server_web_url.dart';
import '../source_site_url.dart';
import 'chapter_context_menu.dart';
import 'chapter_download_presets_button.dart';
import 'edit_manga_category_dialog.dart';
import 'manga_action_button.dart';
import 'manga_cover_hero.dart';
import 'series_details_skeleton.dart';
import 'series_header.dart';
import 'series_info_column.dart';
import 'series_personal_section.dart';
import 'source_menu.dart';
import 'tag_actions_menu.dart';

/// Markdown styles for series text: description and notes.
MarkdownStyleSheet markdownStyleSheetFromTheme(ThemeData theme) {
  return MarkdownStyleSheet(
    a: TextStyle(color: theme.colorScheme.primary),
    p: theme.textTheme.bodyMedium,
    pPadding: EdgeInsets.zero,
    code: theme.textTheme.bodyMedium!.copyWith(
      backgroundColor: theme.cardTheme.color,
      fontFamily: 'monospace',
      fontSize: theme.textTheme.bodyMedium!.fontSize! * 0.85,
    ),
    h1: theme.textTheme.headlineSmall,
    h1Padding: EdgeInsets.zero,
    h2: theme.textTheme.titleLarge,
    h2Padding: EdgeInsets.zero,
    h3: theme.textTheme.titleMedium,
    h3Padding: EdgeInsets.zero,
    h4: theme.textTheme.bodyLarge,
    h4Padding: EdgeInsets.zero,
    h5: theme.textTheme.bodyLarge,
    h5Padding: EdgeInsets.zero,
    h6: theme.textTheme.bodyLarge,
    h6Padding: EdgeInsets.zero,
    em: const TextStyle(fontStyle: FontStyle.italic),
    strong: const TextStyle(fontWeight: FontWeight.bold),
    del: const TextStyle(decoration: TextDecoration.lineThrough),
    blockquote: theme.textTheme.bodyMedium,
    img: theme.textTheme.bodyMedium,
    checkbox: theme.textTheme.bodyMedium!.copyWith(color: theme.primaryColor),
    blockSpacing: 8.0,
    listIndent: 24.0,
    listBullet: theme.textTheme.bodyMedium,
    listBulletPadding: const EdgeInsets.only(right: 4),
    tableHead: const TextStyle(fontWeight: FontWeight.w600),
    tableBody: theme.textTheme.bodyMedium,
    tableHeadAlign: TextAlign.center,
    tablePadding: const EdgeInsets.only(bottom: 4.0),
    tableBorder: TableBorder.all(color: theme.dividerColor),
    tableColumnWidth: const FlexColumnWidth(),
    tableCellsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    tableCellsDecoration: const BoxDecoration(),
    blockquotePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    blockquoteDecoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(3),
      border: Border(
        left: BorderSide(color: theme.colorScheme.primary, width: 3),
      ),
    ),
    codeblockPadding: const EdgeInsets.all(8.0),
    codeblockDecoration: BoxDecoration(
      color: theme.cardTheme.color ?? theme.cardColor,
      borderRadius: BorderRadius.circular(2.0),
    ),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(width: 5.0, color: theme.dividerColor)),
    ),
  );
}

class MangaDescription extends HookConsumerWidget {
  const MangaDescription({
    super.key,
    required this.manga,
    required this.editLibraryCategories,
    required this.addMangaToLibrary,
    required this.refresh,
    required this.onMigrate,
    this.expansion,
  });
  final SeriesInfoExpansion? expansion;
  final MangaDto manga;
  final AsyncCallback refresh;
  final AsyncCallback onMigrate;

  /// Opens the category picker for a series already in the library.
  final AsyncCallback editLibraryCategories;
  final AsyncCallback addMangaToLibrary;

  /// Opens the page of [manga] on its source's site. A combined series has
  /// one per source: that of [source], else of the one shown on its own.
  /// The server's own page is only for series without a site, like Suwayomi's
  /// Local source.
  static Future<void> openWebView(
    BuildContext context,
    WidgetRef ref,
    MangaDto manga, {
    int? source,
  }) async {
    final wanted = source ?? ref.read(pickedSourceProvider(manga.id))?.mangaId;
    if (wanted != null && wanted != manga.id) {
      final row = ref
          .read(libraryMangaListProvider)
          .value
          ?.firstWhereOrNull((row) => row.id == wanted);
      // Only a row without its link needs the series itself.
      final other = row != null && row.realUrl.isNotBlank
          ? row
          : await ref.read(mangaWithIdProvider(mangaId: wanted).future) ?? row;
      if (other == null || !context.mounted) return;
      manga = other;
    }
    final realUrl = manga.realUrl.isBlank
        ? await _askSeriesPage(ref, manga.id)
        : manga.realUrl;
    final homeUrl = realUrl.isBlank
        ? await sourceHomeUrl(ref, manga.source?.id)
        : null;
    if (!context.mounted) return;
    final url =
        sourcePageUrl(realUrl: realUrl, url: manga.url, homeUrl: homeUrl) ??
        homeUrl ??
        // Local ids mean nothing to a server.
        (answeredHere(ref.read, manga.id)
            ? null
            : serverMangaWebUrl(ref, manga.id));
    await openInAppWebView(context, url ?? '', toast: ref.read(toastProvider));
  }

  /// The site's own address of a series nothing here knows it of yet: from
  /// the extension in Local, from the server's fetch of the details else.
  static Future<String?> _askSeriesPage(WidgetRef ref, int mangaId) async {
    final repository = ref.read(mangaBookRepositoryProvider);
    try {
      if (repository.onDevice(mangaId) case final device?) {
        final page = await device
            .webPage(mangaId)
            .timeout(const Duration(seconds: 5));
        return page?.toString();
      }
      await repository
          .getMangaAndChapterList(mangaId)
          .timeout(const Duration(seconds: 8));
      return (await repository.getManga(mangaId: mangaId))?.realUrl;
    } on Object {
      return null;
    }
  }

  /// With no source realUrl, opens the server WebUI directly; otherwise offers both.
  static void openInBrowser(
    BuildContext context,
    WidgetRef ref,
    MangaDto manga,
  ) {
    final toast = ref.read(toastProvider);
    final serverUrl = serverMangaWebUrl(ref, manga.id);
    if (manga.realUrl.isBlank) {
      if (serverUrl != null) openInAppWebView(context, serverUrl, toast: toast);
      return;
    }
    showAppBottomSheet<void>(
      context: context,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: sheetContext.l10n.openInBrowser),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                ListTile(
                  leading: const Icon(FluentIcons.globe_24_regular),
                  title: Text(sheetContext.l10n.openSourceInBrowser),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    openInAppWebView(
                      context,
                      manga.realUrl ?? '',
                      toast: toast,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(FluentIcons.server_24_regular),
                  title: Text(sheetContext.l10n.openOnServer),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    if (serverUrl != null) {
                      openInAppWebView(context, serverUrl, toast: toast);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final twoColumn = context.windowSizeClass >= WindowSizeClass.expanded;
    final compactGlass = !twoColumn && supportsAppleGlass(context);
    final isExpanded = useState(false);
    useListenable(expansion);
    final expanded = expansion?.isExpanded ?? isExpanded.value;
    void toggleExpanded() {
      if (expansion != null) {
        expansion!.toggle();
      } else {
        isExpanded.value = !isExpanded.value;
      }
    }

    final cs = context.theme.colorScheme;
    final surface = context.theme.scaffoldBackgroundColor;
    final inLibrary = manga.user.inLibrary.ifNull();
    final moreKey = useMemoized(
      () => GlobalKey<PopupMenuButtonState<String>>(),
    );
    final webSources = webViewSources(ref, manga.id);
    // Shown on the button when what the tap opens isn't loaded yet.
    final libraryBusy = useState(false);
    final libraryTapped = useRef(false);
    // Since the tap that adds the series; null when the page only hears that
    // it was added.
    final addTapped = useRef<Stopwatch?>(null);
    Future<void> toggleLibrary() async {
      if (libraryTapped.value) return;
      libraryTapped.value = true;
      addTapped.value = inLibrary ? null : (Stopwatch()..start());
      final loading = Timer(const Duration(milliseconds: 200), () {
        if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
          libraryBusy.value = true;
        }
      });
      final val = await AsyncValue.guard(
        inLibrary ? editLibraryCategories : addMangaToLibrary,
      );
      loading.cancel();
      libraryTapped.value = false;
      if (!context.mounted) return;
      libraryBusy.value = false;
      val.showToastOnError(ref.read(toastProvider));
    }

    // The heart's. Nobody chooses a category sooner than this, and that
    // choice covers the button until it has closed.
    final libraryBurst = switch (addTapped.value) {
      final tapped? when inLibrary =>
        tapped.elapsedMilliseconds > 300
            ? const Duration(milliseconds: 260)
            : Duration.zero,
      _ => null,
    };

    final prediction = ref.watch(mangaNextUpdateProvider(mangaId: manga.id));
    final soonDays = manga.status == Enum$MangaStatus.COMPLETED
        ? null
        : prediction?.daysUntil(DateTime.now());

    final soonWidget = soonDays == null
        ? null
        : InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AdaptiveAppAlert(
                title: Text(context.l10n.smartUpdate),
                content: Text(
                  context.l10n.smartUpdateExpected(
                    context.l10n.dayCount(soonDays),
                    context.l10n.dayCount(prediction?.intervalDays ?? 7),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(context.l10n.close),
                  ),
                ],
              ),
              animationStyle: context.motionStyle,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  FluentIcons.hourglass_24_regular,
                  size: 14,
                  color: soonDays <= 1
                      ? cs.primary
                      : context.textTheme.bodySmall?.color,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    twoColumn
                        ? context.l10n.seriesNextChapterExpected(soonDays)
                        : soonDays == 0
                        ? context.l10n.soon
                        : context.l10n.inNDays(soonDays),
                    style: context.textTheme.bodySmall?.copyWith(
                      color: soonDays <= 1 ? cs.primary : null,
                    ),
                  ),
                ),
              ],
            ),
          );

    final notes = manga.webUiNotes;
    final detailsLoading = ref.watch(seriesDetailsLoadingProvider(manga.id));
    final tags = manga.genre.where((e) => e.isNotBlank).toList();
    Widget descriptionSection(bool expanded, bool showToggle) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (manga.description.isNotBlank || (twoColumn && notes.isNotBlank))
          Padding(
            padding: KEdgeInsets.a16.size.onDesktopPageLine(context),
            child: MangaDescriptionBody(
              description: manga.description ?? '',
              // Phones show notes in the personal section under the tags.
              notes: twoColumn ? notes : null,
              onEditNotes: !twoColumn && inLibrary
                  ? () => Navigator.of(context).push(
                      TypingPageRoute<void>(
                        builder: (_) => MangaNotesScreen(
                          mangaId: manga.id,
                          seriesTitle: manga.title,
                          initialNotes: notes ?? '',
                          existingMetas: {
                            for (final meta in manga.meta) meta.key: meta.value,
                          },
                        ),
                      ),
                    )
                  : null,
              isExpanded: expanded,
              showToggle: showToggle,
              onToggleExpanded: toggleExpanded,
              onOpenLink: (url) =>
                  launchUrlInWeb(context, url, ref.read(toastProvider)),
            ),
          ),
        if (detailsLoading && manga.description.isBlank)
          const SeriesDescriptionSkeleton(),
        if (detailsLoading && tags.isEmpty) const SeriesTagsSkeleton(),
        SeriesTagsSection(
          // The source's genres and the reader's tags, as one list.
          tags: tags,
          expanded: expanded,
          onExpand: toggleExpanded,
          onTagTap: (chipContext, tag) => showTagActionsMenu(
            chipContext,
            ref,
            tag: tag,
            onEdit: inLibrary ? () => openMangaEdit(context, manga.id) : null,
          ),
        ),
      ],
    );

    final showBackdrop = resolveMangaThumbnailBackdrop(
      override: ref.watch(mangaThumbnailBackdropProvider),
      twoColumn: twoColumn,
    );
    final coverBackdrop = ServerImage(
      imageUrl: manga.displayCoverUrl,
      fallbackImageUrl: manga.thumbnailUrl,
      coverVersion: manga.coverVersion,
      fallbackCoverVersion: manga.thumbnailUrlLastFetched,
      fit: BoxFit.cover,
      showNoImage: false,
    );
    final blurredBackdrop = ServerImage(
      imageUrl: manga.displayCoverUrl,
      fallbackImageUrl: manga.thumbnailUrl,
      coverVersion: manga.coverVersion,
      fallbackCoverVersion: manga.thumbnailUrlLastFetched,
      memCacheWidth: BlurredCover.decodeWidth,
      imageBuilder: (context, image) =>
          BlurredCover(image: image, grey: BrandColors.of(context).neutral),
      showNoImage: false,
    );
    final lightHero =
        compactGlass && showBackdrop && manga.displayCoverUrl.isNotBlank;

    final sourceId = manga.source?.id;
    final sources = ref.watch(sourceGroupProvider(manga.id));
    final openSource = sources != null
        ? () => openEditSources(context, sources, title: manga.title)
        : sourceId.isBlank
        ? null
        : () => openSeriesSource(context, ref, manga);
    // The cover runs to both edges; what is written on it, and all below it,
    // stays clear of what the phone keeps at the side of the screen.
    Widget clear(Widget child) =>
        SafeArea(top: false, bottom: false, child: child);
    final compactCoverHeader = clear(
      Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 8,
        ).onDesktopPageLine(context, top: true),
        child: DesktopBoxBleed(
          start: kListTilePadding + kMangaCoverCardInset / 2,
          top: kListTilePadding + kMangaCoverCardInset / 2,
          child: MangaCoverDescriptiveListTile(
            manga: manga,
            showBadges: false,
            onCoverPressed: (cover) =>
                openCoverViewer(context, manga, from: cover),
            onTitleClicked: (query) => openGlobalSearch(context, query: query),
            belowStatus: soonWidget,
            // Long titles stop at two lines; a tap still copies all of it.
            titleMaxLines: 2,
            onSourcePressed: openSource,
            sourceNameOverride: sourceCountLabel(context, ref, manga.id),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The page draws the cover behind both of its halves there.
        if (context.isLandscapePhone)
          compactCoverHeader
        else if (!showBackdrop)
          clear(
            SeriesHeader(
              manga: manga,
              onSourcePressed: openSource,
              belowStatus: soonWidget,
              libraryBurst: libraryBurst,
              onLibraryPressed: toggleLibrary,
            ),
          )
        else if (lightHero)
          MangaCoverHero(backdrop: coverBackdrop, child: compactCoverHeader)
        else
          Stack(
            children: [
              if (manga.displayCoverUrl.isNotBlank)
                Positioned.fill(child: blurredBackdrop),
              if (showBackdrop)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          cs.primary.withValues(alpha: 0.30),
                          surface.withValues(alpha: 0.55),
                        ],
                      ),
                    ),
                  ),
                ),
              if (showBackdrop)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          surface.withValues(alpha: 0.10),
                          surface.withValues(alpha: 0.70),
                          surface,
                        ],
                      ),
                    ),
                  ),
                ),
              if (twoColumn)
                SeriesHeader(
                  manga: manga,
                  onSourcePressed: openSource,
                  belowStatus: soonWidget,
                  libraryBurst: libraryBurst,
                  onLibraryPressed: toggleLibrary,
                )
              else
                compactCoverHeader,
            ],
          ),
        clear(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Builder(
                builder: (context) {
                  final tracking = MangaActionButton(
                    active: manga.trackRecords.nodes.isNotEmpty,
                    icon: const Icon(FluentIcons.arrow_sync_24_regular),
                    label: context.l10n.tracking,
                    horizontal: compactGlass,
                    onPressed: () => showTrackSheet(
                      context,
                      manga.id,
                      mangaTitle: manga.title,
                    ),
                  );
                  // Phones: Add to library, Tracking, Web View, the same three as
                  // on-device series.
                  final phoneActions = [
                    MangaActionButton(
                      active: inLibrary,
                      icon: PopOnChange(
                        value: libraryBusy.value ? null : inLibrary,
                        burst: libraryBurst != null,
                        burstAfter: libraryBurst ?? Duration.zero,
                        child: libraryBusy.value
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                inLibrary
                                    ? FluentIcons.heart_24_filled
                                    : FluentIcons.heart_24_regular,
                              ),
                      ),
                      label: inLibrary
                          ? context.l10n.inLibrary
                          : context.l10n.addToLibrary,
                      horizontal: compactGlass,
                      onPressed: toggleLibrary,
                    ),
                    tracking,
                    // A file came from no site.
                    if (!isImportedFile(ref.watch, manga.id))
                      _WebViewButton(manga: manga, horizontal: compactGlass),
                  ];
                  return Padding(
                    padding:
                        (twoColumn
                                ? const EdgeInsets.fromLTRB(16, 4, 16, 4)
                                : EdgeInsets.symmetric(
                                    // The icons and names, not the room around
                                    // them, line up with the text below.
                                    horizontal: compactGlass
                                        ? 16 - MangaActionLine.buttonPadding
                                        : 4,
                                    vertical: 8,
                                  ))
                            .onDesktopPageLine(context),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (twoColumn) ...[
                          Divider(height: 1, color: cs.outlineVariant),
                          const SizedBox(height: 6),
                        ],
                        if (compactGlass)
                          MangaActionLine(children: phoneActions)
                        else
                          Row(
                            children: [
                              for (final action
                                  in twoColumn ? [tracking] : phoneActions)
                                Expanded(child: action),
                              if (twoColumn && !manga.isLocalSource)
                                Expanded(
                                  child: ChapterDownloadPresetsButton(
                                    actionRow: true,
                                    chapterList: ref.watch(
                                      mangaChapterListForBulkActionsProvider(
                                        mangaId: manga.id,
                                      ),
                                    ),
                                    refresh: (_) => refresh(),
                                  ),
                                ),
                              if (twoColumn)
                                Expanded(
                                  child: AppleGlassPopupButton<String>(
                                    key: moreKey,
                                    tooltip: context.l10n.more,
                                    popUpAnimationStyle: context.motionStyle,
                                    onSelected: (value) async {
                                      switch (value) {
                                        case 'categories':
                                          showDialog<void>(
                                            context: context,
                                            builder: (_) =>
                                                EditMangaCategoryDialog(
                                                  mangaId: manga.id,
                                                ),
                                            animationStyle: context.motionStyle,
                                          );
                                        case 'migrate':
                                          await onMigrate();
                                        case 'web':
                                          await openWebView(
                                            context,
                                            ref,
                                            manga,
                                          );
                                        case _ when value.startsWith('web:'):
                                          await openWebView(
                                            context,
                                            ref,
                                            manga,
                                            source: int.parse(
                                              value.substring(4),
                                            ),
                                          );
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: 'categories',
                                        child: ChapterMenuRow(
                                          icon: FluentIcons.tag_24_regular,
                                          label: context.l10n.categories,
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'migrate',
                                        child: ChapterMenuRow(
                                          icon:
                                              FluentIcons.arrow_swap_24_regular,
                                          label: context.l10n.migrate,
                                        ),
                                      ),
                                      if (webSources.isEmpty &&
                                          !isImportedFile(ref.read, manga.id))
                                        PopupMenuItem(
                                          value: 'web',
                                          child: ChapterMenuRow(
                                            icon: FluentIcons.globe_24_regular,
                                            label: context.l10n.webView,
                                          ),
                                        ),
                                      for (final source in webSources)
                                        PopupMenuItem(
                                          value: 'web:${source.mangaId}',
                                          child: ChapterMenuRow(
                                            icon: FluentIcons.globe_24_regular,
                                            label:
                                                '${context.l10n.webView} · '
                                                '${webViewSourceLabel(webSources, source)}',
                                          ),
                                        ),
                                    ],
                                    child: MangaActionButton(
                                      icon: const Icon(
                                        FluentIcons.more_horizontal_24_regular,
                                      ),
                                      label: context.l10n.more,
                                      onPressed: () => moreKey.currentState
                                          ?.showButtonMenu(),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
              if (expansion == null)
                descriptionSection(expanded, true)
              else
                Stack(
                  children: [
                    Offstage(
                      child: SizedBox(
                        key: expansion!.fullContentKey,
                        width: double.infinity,
                        child: descriptionSection(true, false),
                      ),
                    ),
                    SizedBox(
                      key: expansion!.visibleContentKey,
                      width: double.infinity,
                      child: descriptionSection(
                        expanded,
                        !expansion!.isAutomatic,
                      ),
                    ),
                  ],
                ),
              if (!twoColumn)
                _ServerPersonalSection(manga: manga, notes: notes ?? ''),
            ],
          ),
        ),
      ],
    );
  }
}

/// Rating, notes and your tags for a server series, under its tags.
class _ServerPersonalSection extends ConsumerWidget {
  const _ServerPersonalSection({required this.manga, required this.notes});

  final MangaDto manga;
  final String notes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rating = mangaRatingProvider(mangaId: manga.id);
    return SeriesPersonalSection(
      rating: ref.watch(rating),
      onRate: (next) => ref.read(rating.notifier).update(next),
      notes: notes,
      onEditNotes: () => Navigator.of(context).push(
        TypingPageRoute<void>(
          builder: (_) => MangaNotesScreen(
            mangaId: manga.id,
            seriesTitle: manga.title,
            initialNotes: notes,
            existingMetas: {
              for (final meta in manga.meta) meta.key: meta.value,
            },
          ),
        ),
      ),
    );
  }
}

class MangaDescriptionBody extends StatelessWidget {
  const MangaDescriptionBody({
    super.key,
    required this.description,
    this.notes,
    required this.isExpanded,
    required this.onToggleExpanded,
    this.onOpenLink,
    this.onEditNotes,
    this.showToggle = true,
  });

  final String description;
  final String? notes;
  final bool isExpanded;
  final bool showToggle;
  final VoidCallback onToggleExpanded;
  final ValueChanged<String>? onOpenLink;
  final VoidCallback? onEditNotes;

  @override
  Widget build(BuildContext context) {
    final textStyle = DefaultTextStyle.of(context).style;
    final fontSize = textStyle.fontSize ?? 14;
    final lineHeight = fontSize * (textStyle.height ?? 1.4);
    final styleSheet = markdownStyleSheetFromTheme(context.theme).copyWith(
      p: textStyle,
      a: textStyle.copyWith(color: context.theme.colorScheme.primary),
    );
    MarkdownBody renderMarkdown(String data) => MarkdownBody(
      data: data,
      selectable: kIsWeb,
      contextMenuBuilder: (context, editableTextState) =>
          AdaptiveTextSelectionToolbar.editableText(
            editableTextState: editableTextState,
          ),
      onTapLink: (_, href, _) {
        if (href.isNotBlank) onOpenLink?.call(href!);
      },
      styleSheet: styleSheet,
    );
    final hasNotes = notes.isNotBlank;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasNotes) renderMarkdown(notes!),
        if (hasNotes && isExpanded && onEditNotes != null)
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: onEditNotes,
              icon: const Icon(FluentIcons.note_edit_24_regular, size: 16),
              label: Text(context.l10n.editNotes),
            ),
          ),
        if (hasNotes && description.isNotBlank)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(
              height: 1,
              thickness: 1,
              color: context.theme.colorScheme.outlineVariant,
            ),
          ),
        if (description.isNotBlank) renderMarkdown(description),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isExpanded)
          content
        else
          Stack(
            children: [
              ClipRect(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: lineHeight * (hasNotes ? 6 : 5),
                  ),
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: content,
                  ),
                ),
              ),
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                height: lineHeight,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          context.theme.scaffoldBackgroundColor.withValues(
                            alpha: 0,
                          ),
                          context.theme.scaffoldBackgroundColor.withValues(
                            alpha: .9,
                          ),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (showToggle)
          InkWell(
            onTap: onToggleExpanded,
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Icon(
                isExpanded
                    ? FluentIcons.chevron_up_24_regular
                    : FluentIcons.chevron_down_24_regular,
              ),
            ),
          ),
      ],
    );
  }
}

/// Series tags under the description, for every collection: one fitted row
/// with a "+N more" chip while collapsed, every tag when expanded.
class SeriesTagsSection extends StatelessWidget {
  const SeriesTagsSection({
    super.key,
    required this.tags,
    required this.expanded,
    required this.onExpand,
    required this.onTagTap,
    this.leading,
  });

  final List<String> tags;
  final bool expanded;
  final VoidCallback onExpand;
  final void Function(BuildContext, String) onTagTap;

  /// E.g. the add-your-own-tag chip; on-device series have none.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty && leading == null) return const SizedBox.shrink();
    final padding = const EdgeInsets.fromLTRB(
      16,
      0,
      16,
      12,
    ).onDesktopPageLine(context);
    if (!expanded) {
      return Padding(
        padding: padding,
        child: CollapsedSeriesTags(
          tags: tags,
          leading: leading,
          onExpand: onExpand,
          onTagTap: onTagTap,
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ?leading,
          for (final tag in tags)
            Builder(
              builder: (chipContext) => SeriesGenreChip(
                label: tag,
                onTap: () => onTagTap(chipContext, tag),
              ),
            ),
        ],
      ),
    );
  }
}

/// Collapsed tags: as many as fit in one row, then a "+N" capsule that
/// shows the rest.
class CollapsedSeriesTags extends StatelessWidget {
  const CollapsedSeriesTags({
    super.key,
    required this.tags,
    required this.leading,
    required this.onExpand,
    required this.onTagTap,
  });

  final List<String> tags;
  final Widget? leading;
  final VoidCallback onExpand;
  final void Function(BuildContext, String) onTagTap;

  static const _spacing = 8.0;
  static const _lines = 1;

  /// The add-your-own-tag chip before the tags.
  static const _leadingWidth = 30.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = SeriesGenreChip.textStyle(context);
      double chipWidth(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return math.min(
          width + SeriesGenreChip.padding.horizontal,
          constraints.maxWidth,
        );
      }

      // Each tag measured once, not again at every count tried below.
      final tagWidths = [for (final tag in tags) chipWidth(tag)];

      // Lays the chips out as the Wrap below does and counts the lines.
      bool fits(int count) {
        final widths = [
          if (leading != null) _leadingWidth,
          ...tagWidths.take(count),
          if (count < tags.length)
            chipWidth(context.l10n.seriesTagsMore(tags.length - count)),
        ];
        var line = 1;
        var x = 0.0;
        for (final width in widths) {
          final next = x == 0 ? width : x + _spacing + width;
          if (next <= constraints.maxWidth) {
            x = next;
          } else {
            line++;
            if (line > _lines) return false;
            x = width;
          }
        }
        return true;
      }

      var count = tags.length;
      while (count > 0 && !fits(count)) {
        count--;
      }
      return Wrap(
        spacing: _spacing,
        runSpacing: _spacing,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ?leading,
          for (final tag in tags.take(count))
            Builder(
              builder: (chipContext) => SeriesGenreChip(
                label: tag,
                onTap: () => onTagTap(chipContext, tag),
              ),
            ),
          if (count < tags.length)
            SeriesGenreChip(
              label: context.l10n.seriesTagsMore(tags.length - count),
              muted: true,
              onTap: onExpand,
            ),
        ],
      );
    },
  );
}

/// A tag as a quiet grey capsule, so the cover keeps the colour.
class SeriesGenreChip extends StatelessWidget {
  const SeriesGenreChip({
    super.key,
    required this.label,
    required this.onTap,
    this.muted = false,
    this.leadingIcon,
    this.trailingIcon,
    this.struck = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback onTap;

  /// Grey text, such as for "+N".
  final bool muted;

  /// Small icons inside the capsule, such as + to add and × to remove.
  final IconData? leadingIcon;
  final IconData? trailingIcon;

  /// Struck through, for a genre taken off.
  final bool struck;
  final String? tooltip;

  static const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);

  static TextStyle textStyle(BuildContext context) => DefaultTextStyle.of(
    context,
  ).style.copyWith(fontSize: 13, fontWeight: FontWeight.w500, height: 1.25);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = muted ? cs.onSurfaceVariant : cs.onSurface;
    final chip = Material(
      color: cs.onSurface.withValues(alpha: .14),
      // A hairline so the capsule holds its shape on a dark page.
      shape: StadiumBorder(
        side: BorderSide(color: cs.onSurface.withValues(alpha: .12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leadingIcon case final icon?) ...[
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle(context).copyWith(
                    color: color,
                    decoration: struck ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (trailingIcon case final icon?) ...[
                const SizedBox(width: 4),
                Icon(icon, size: 14, color: cs.onSurfaceVariant),
              ],
            ],
          ),
        ),
      ),
    );
    final tooltip = this.tooltip;
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }
}

/// Opens the series' page; a combined series asks whose right at the button.
class _WebViewButton extends HookConsumerWidget {
  const _WebViewButton({required this.manga, required this.horizontal});

  final MangaDto manga;
  final bool horizontal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = webViewSources(ref, manga.id);
    final menu = useMemoized(GlobalKey<PopupMenuButtonState<int>>.new);
    final button = MangaActionButton(
      icon: const Icon(FluentIcons.globe_24_regular),
      label: context.l10n.webView,
      horizontal: horizontal,
      onPressed: () => sources.isEmpty
          ? MangaDescription.openWebView(context, ref, manga)
          : menu.currentState?.showButtonMenu(),
    );
    if (sources.isEmpty) return button;
    return AppleGlassPopupButton<int>(
      key: menu,
      tooltip: localText(context, 'Choose source', 'Pilih source'),
      position: PopupMenuPosition.under,
      popUpAnimationStyle: context.motionStyle,
      onSelected: (source) =>
          MangaDescription.openWebView(context, ref, manga, source: source),
      itemBuilder: (context) => [
        for (final source in sources)
          PopupMenuItem(
            value: source.mangaId,
            child: ChapterMenuRow(
              icon: FluentIcons.globe_24_regular,
              label: webViewSourceLabel(sources, source),
            ),
          ),
      ],
      child: button,
    );
  }
}
