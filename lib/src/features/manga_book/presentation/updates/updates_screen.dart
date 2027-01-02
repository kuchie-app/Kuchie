// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io' show SocketException;

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../constants/db_keys.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/hooks/paging_controller_hook.dart';
import '../../../../utils/misc/readable_error.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/custom_circular_progress_indicator.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/inline_retry_row.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/ios/apple_page_title.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/keeps_list_place.dart';
import '../../../../widgets/kuchie_face.dart';
import '../../../../widgets/manga_cover/grid/cover_grid_columns.dart';
import '../../../../widgets/paging_footer.dart';
import '../../../../widgets/scroll_bottom_inset.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/selection_action_bar.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../library/presentation/library/widgets/desktop_library_panels.dart';
import '../../../library/presentation/library/widgets/desktop_library_toolbar.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/data/local_updates_bridge.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../offline/data/server_reachability.dart';
import '../../../quick_open/presentation/unified_search/desktop_search_field.dart';
import '../../../quick_open/presentation/unified_search/phone_search_view.dart';
import '../../../quick_open/presentation/unified_search/unified_search_providers.dart';
import '../../../settings/data/server_connection/server_url.dart';
import '../../../settings/presentation/appearance/widgets/grid_cover_width_slider/grid_cover_width_slider.dart';
import '../../../settings/presentation/library/widgets/persistent_search_bar/persistent_search_bar.dart';
import '../../../settings/presentation/syncyomi/syncyomi_sync.dart';
import '../../../sync/presentation/sync_settings_screen.dart';
import '../../data/updates/server_updates_snapshot.dart';
import '../../data/updates/updates_repository.dart';
import '../../domain/chapter/chapter_bookmarks.dart';
import '../../domain/chapter/chapter_model.dart';
import '../../domain/chapter/graphql/__generated__/fragment.graphql.dart';
import '../../domain/updates/updates_grouping.dart';
import '../../domain/updates/updates_row_patch.dart';
import '../../widgets/chapter_actions/multi_chapters_actions_bottom_app_bar.dart';
import '../../widgets/update_status_fab.dart';
import '../../widgets/update_status_popup_menu.dart';
import '../manga_details/controller/manga_details_controller.dart';
import '../manga_details/controller/shown_marks.dart';
import '../manga_details/widgets/chapter_selection_header.dart';
import '../reader/controller/reader_controller.dart';
import 'controller/combined_updates.dart';
import 'controller/updates_filter_controller.dart';
import 'controller/updates_grouping_controller.dart';
import 'widgets/chapter_manga_grouped_tile.dart';
import 'widgets/chapter_manga_list_tile.dart';
import 'widgets/updates_filter.dart';
import 'widgets/updates_filter_content.dart';
import 'widgets/updates_grid_card.dart';
import 'widgets/updates_row_actions.dart';

const _kUpdatesCardSubtitleExtent = 22.0;

Widget _dateHeading(BuildContext context, String label, {bool first = false}) {
  final desktop = isOnDesktopPage(context);
  return ListTile(
    contentPadding: desktop
        ? const EdgeInsetsDirectional.fromSTEB(
            16,
            16,
            24,
            8,
          ).onDesktopPageLine(context, top: first)
        : null,
    minTileHeight: desktop ? 0 : null,
    minVerticalPadding: desktop ? 0 : null,
    title: Text(label),
  );
}

/// Local mode: how far the check of the library's sources is.
String _checking(BuildContext context, (int, int) progress) => localText(
  context,
  'Checking ${progress.$1} of ${progress.$2} titles',
  'Memeriksa ${progress.$1} dari ${progress.$2} judul',
);

Widget _localCheckingLine(BuildContext context, (int, int) progress) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
  child: Row(
    children: [
      const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          _checking(context, progress),
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ],
  ),
);

Widget _lastUpdatedLine(
  BuildContext context,
  String lastUpdated,
  (int, int)? progress,
) => Padding(
  padding: const EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 8,
  ).onDesktopPageLine(context, top: true),
  child: Text(
    progress == null
        ? context.l10n.libraryLastUpdated(
            int.parse(lastUpdated).toTimeAgo(context),
          )
        : _checking(context, progress),
    style: context.textTheme.bodyMedium?.copyWith(
      fontStyle: FontStyle.italic,
      color: context.theme.colorScheme.onSurfaceVariant,
    ),
  ),
);

bool _titleMatches(ChapterWithMangaDto row, String query) =>
    row.manga.title.toLowerCase().contains(query.trim().toLowerCase());

class _UpdatesPagedList extends StatefulWidget {
  const _UpdatesPagedList({
    required this.controller,
    required this.groupingMode,
    required this.displayMode,
    required this.gridWidth,
    required this.fixedColumns,
    required this.selectedChapters,
    required this.selectionAnchor,
    required this.getGeneration,
    required this.screenContext,
    required this.resetList,
    required this.refetchChapter,
    required this.lastUpdatedAboveList,
    required this.combined,
    this.titleQuery = '',
  });

  /// Shows only the series whose title holds this text; empty shows all.
  final String titleQuery;

  /// Set when the library has combined series.
  final CombinedUpdates? combined;
  final ServerPagingController<ChapterWithMangaDto> controller;
  final UpdatesGroupingMode groupingMode;
  final UpdatesDisplayMode displayMode;
  final double gridWidth;
  final int fixedColumns;
  final ValueNotifier<Map<int, ChapterDto>> selectedChapters;
  final ValueNotifier<int?> selectionAnchor;
  final ValueGetter<int> getGeneration;
  final BuildContext screenContext;
  final VoidCallback resetList;
  final Future<ChapterDto?> Function(int chapterId) refetchChapter;

  final bool lastUpdatedAboveList;

  @override
  State<_UpdatesPagedList> createState() => _UpdatesPagedListState();
}

class _UpdatesPagedListState extends State<_UpdatesPagedList> {
  // The pages as combined series show in them, made once per page set.
  List<List<ChapterWithMangaDto>>? _sourcePages;
  CombinedUpdates? _sourceCombined;
  List<List<ChapterWithMangaDto>>? _shownPages;

  // The pages matching the title search, made once per page set and query.
  List<List<ChapterWithMangaDto>>? _matchSource;
  String _matchQuery = '';
  List<List<ChapterWithMangaDto>>? _matchPages;

  PagingState<int, ChapterWithMangaDto> _shown(
    PagingState<int, ChapterWithMangaDto> state,
  ) => _matching(_combinedShown(state));

  PagingState<int, ChapterWithMangaDto> _matching(
    PagingState<int, ChapterWithMangaDto> state,
  ) {
    final query = widget.titleQuery;
    final pages = state.pages;
    if (query.isBlank || pages == null) return state;
    if (!identical(_matchSource, pages) || _matchQuery != query) {
      _matchSource = pages;
      _matchQuery = query;
      _matchPages = [
        for (final page in pages)
          [
            for (final row in page)
              if (_titleMatches(row, query)) row,
          ],
      ];
    }
    return state.copyWith(pages: _matchPages);
  }

  PagingState<int, ChapterWithMangaDto> _combinedShown(
    PagingState<int, ChapterWithMangaDto> state,
  ) {
    final combined = widget.combined;
    final pages = state.pages;
    if (combined == null || pages == null) return state;
    if (!identical(_sourcePages, pages) ||
        !identical(_sourceCombined, combined)) {
      final shown = combined.shown([for (final page in pages) ...page]);
      _sourcePages = pages;
      _sourceCombined = combined;
      _shownPages = [
        for (final page in pages) [for (final row in page) ?shown[row.id]],
      ];
    }
    return state.copyWith(pages: _shownPages);
  }

  // Cache by pages identity, not items (a fresh flattened list), to group once per page set rather than per row.
  List<List<ChapterWithMangaDto>>? _memoPages;
  List<ChapterWithMangaDto>? _memoItems;
  List<UpdatesGroupedEntry>? _memoGroups;
  Map<int, int>? _memoHeadIndex;
  Set<int>? _memoHeaderIndices;
  Map<int, UpdatesDaySection>? _memoSections;

  ({
    List<ChapterWithMangaDto> items,
    List<UpdatesGroupedEntry> groups,
    Map<int, int> headIndex,
    Set<int> headerIndices,
    Map<int, UpdatesDaySection> sections,
  })
  _groupingFor(List<List<ChapterWithMangaDto>>? pages) {
    if (_memoPages != null && identical(_memoPages, pages)) {
      return (
        items: _memoItems!,
        groups: _memoGroups!,
        headIndex: _memoHeadIndex!,
        headerIndices: _memoHeaderIndices!,
        sections: _memoSections!,
      );
    }
    final items = [
      for (final page in pages ?? <List<ChapterWithMangaDto>>[]) ...page,
    ];
    final groups = groupUpdatesForDisplay(
      items,
      seriesOf: widget.combined?.seriesOf,
    );
    final headIndex = headFlatIndexToDisplayIndex(items, groups);
    final headerIndices = dateHeaderIndices(items);
    final sections = {
      for (final section in groupUpdatesByDay(items, groups))
        section.headerFlatIndex: section,
    };
    _memoPages = pages;
    _memoItems = items;
    _memoGroups = groups;
    _memoHeadIndex = headIndex;
    _memoHeaderIndices = headerIndices;
    _memoSections = sections;
    return (
      items: items,
      groups: groups,
      headIndex: headIndex,
      headerIndices: headerIndices,
      sections: sections,
    );
  }

  Future<void> _updatePair(ChapterWithMangaDto item) async {
    final chapter = await widget.refetchChapter(item.id);
    if (!widget.screenContext.mounted) return;
    widget.controller.mapItems(
      (row) => row.id != item.id
          ? row
          : row.copyWith(
              user: row.user.copyWith(
                isRead: (chapter?.user.isRead ?? false) || row.user.isRead,
                isDownloaded: chapter?.user.isDownloaded,
                lastPageRead: chapter?.user.lastPageRead,
              ),
            ),
    );
  }

  Future<void> _refreshManga(int mangaId) => _refreshMangas({mangaId});

  Future<void> _refreshGroup(UpdatesGroupedEntry group) => _refreshMangas({
    group.head.mangaId,
    for (final row in group.tail) row.mangaId,
  });

  Future<void> _refreshMangas(
    Set<int> mangaIds, {
    bool freshWins = false,
  }) async {
    final startGeneration = widget.getGeneration();
    final ids = [
      for (final row in widget.controller.items ?? <ChapterWithMangaDto>[])
        if (mangaIds.contains(row.mangaId)) row.id,
    ];
    final chapters = await fetchChaptersInBatches(
      ids: ids,
      fetch: widget.refetchChapter,
    );
    if (!widget.screenContext.mounted ||
        widget.getGeneration() != startGeneration) {
      return;
    }
    final controller = widget.controller;
    var pages = controller.pages ?? <List<ChapterWithMangaDto>>[];
    for (final mangaId in mangaIds) {
      pages = [
        for (final page in pages)
          patchRowsForManga(
            rows: page,
            mangaId: mangaId,
            chapters: chapters,
            freshWins: freshWins,
          ),
      ];
    }
    controller.value = controller.value.copyWith(pages: pages);
  }

  void _toggleSelect(ChapterDto val) {
    if ((val.id).isNull) return;
    widget.selectedChapters.value = widget.selectedChapters.value.toggleKey(
      val.id,
      val,
    );
  }

  Widget _buildItem(
    BuildContext context,
    PagingState<int, ChapterWithMangaDto> state,
    int flatIndex,
  ) {
    final grouping = _groupingFor(state.pages);
    final items = grouping.items;

    final isGrouped = widget.groupingMode != UpdatesGroupingMode.disabled;

    if (isGrouped) {
      // A missing head index is already rendered in its group, so suppress the row.
      final displayIndex = grouping.headIndex[flatIndex];
      if (displayIndex == null) return const SizedBox.shrink();

      final group = grouping.groups[displayIndex];
      final tile = _buildGroupTile(context, group, items);
      return _wrapWithDateHeader(
        context,
        items,
        flatIndex,
        tile,
        grouping.headerIndices,
      );
    }

    final item = items[flatIndex];
    final tile = ChapterMangaListTile(
      chapterWithMangaDto: item,
      updatePair: () => _updatePair(item),
      refreshManga: () => _refreshManga(item.mangaId),
      refreshRowActions: (mangaIds) =>
          _refreshMangas(mangaIds, freshWins: true),
      isSelected: widget.selectedChapters.value.containsKey(item.id),
      canTapSelect: widget.selectedChapters.value.isNotEmpty,
      toggleSelect: (val) => _toggleSelect(val),
      selectedChapters: widget.selectedChapters,
      selectionAnchor: widget.selectionAnchor,
      orderedChapters: items,
      desktop: context.usesDesktopShell,
    );
    if (context.usesDesktopShell) return tile;
    return _wrapWithDateHeader(
      context,
      items,
      flatIndex,
      tile,
      grouping.headerIndices,
    );
  }

  Widget _buildGroupTile(
    BuildContext context,
    UpdatesGroupedEntry group,
    List<ChapterWithMangaDto> items,
  ) {
    return ChapterMangaGroupedTile(
      head: group.head,
      tail: group.tail,
      updatePairFor: (chapter) =>
          () => _updatePair(chapter),
      refreshManga: () => _refreshGroup(group),
      refreshRowActions: (mangaIds) =>
          _refreshMangas(mangaIds, freshWins: true),
      isSelectedFor: (chapter) =>
          widget.selectedChapters.value.containsKey(chapter.id),
      canTapSelect: widget.selectedChapters.value.isNotEmpty,
      toggleSelect: (val) => _toggleSelect(val),
      selectedChapters: widget.selectedChapters,
      selectionAnchor: widget.selectionAnchor,
      orderedChapters: items,
      desktop: context.usesDesktopShell,
    );
  }

  Widget _buildGridCard(
    BuildContext context,
    UpdatesGroupedEntry group,
    List<ChapterWithMangaDto> items,
  ) => UpdatesGridCard(
    group: group,
    refreshManga: () => _refreshGroup(group),
    refreshRowActions: (mangaIds) => _refreshMangas(mangaIds, freshWins: true),
    isSelectedFor: (chapter) =>
        widget.selectedChapters.value.containsKey(chapter.id),
    canTapSelect: widget.selectedChapters.value.isNotEmpty,
    toggleSelect: (val) => _toggleSelect(val),
    selectedChapters: widget.selectedChapters,
    selectionAnchor: widget.selectionAnchor,
    orderedChapters: items,
  );

  Widget _wrapWithDateHeader(
    BuildContext context,
    List<ChapterWithMangaDto> items,
    int flatIndex,
    Widget tile,
    Set<int> headerIndices,
  ) {
    if (!headerIndices.contains(flatIndex)) return tile;
    final currentDate = int.tryParse(items[flatIndex].fetchedAt);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _dateHeading(context, currentDate.toDaysAgoFromSeconds(context)),
        tile,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PagingListener(
      controller: widget.controller,
      builder: (context, source, fetchNextPage) {
        final state = _shown(source);
        final delegate = PagedChildBuilderDelegate<ChapterWithMangaDto>(
          firstPageProgressIndicatorBuilder: (context) =>
              const CenterKuchieShimmerIndicator(),
          newPageProgressIndicatorBuilder: (context) => PagingFooter(
            loading: state.isLoading,
            child: Row(
              children: [
                if (isOnDesktopPage(context))
                  const SizedBox(width: kListTilePadding),
                SizedBox(
                  height: 80,
                  width: 80,
                  child: ClipRRect(
                    borderRadius: KBorderRadius.r8.radius,
                    child: const KuchieShimmerIndicator(),
                  ),
                ),
              ],
            ),
          ),
          newPageErrorIndicatorBuilder: (context) => InlineRetryRow(
            message: readableError(context, state.error),
            onRetry: fetchNextPage,
          ),
          firstPageErrorIndicatorBuilder: (context) => ErrorUnlessSyncing(
            error: state.error!,
            trace: StackTrace.empty,
            onRetry: widget.resetList,
            child: Emoticons(
              face: KuchieFace.sad,
              title: readableError(context, state.error),
              button: TextButton(
                onPressed: widget.resetList,
                child: Text(context.l10n.retry),
              ),
            ),
          ),
          noItemsFoundIndicatorBuilder: (context) => Consumer(
            builder: (context, ref, _) {
              final local = ref.watch(localLibraryActiveProvider);
              final checking = ref.watch(
                localUpdatesProvider.select((state) => local && state.running),
              );
              // Local mode: a check that runs, which can wait for the
              // extensions to start, looks like loading, not an empty list.
              if (checking) return const CenterKuchieShimmerIndicator();
              return EmptyUnlessFilling.library(
                child: Emoticons(
                  title: context.l10n.noUpdatesFound,
                  button: TextButton(
                    onPressed: local
                        ? () => unawaited(
                            ref
                                .read(localUpdatesProvider.notifier)
                                .check(force: true),
                          )
                        : widget.resetList,
                    child: Text(context.l10n.refresh),
                  ),
                ),
              );
            },
          ),
          itemBuilder: (context, _, index) => _buildItem(context, state, index),
        );
        if (!context.usesDesktopShell) {
          return PagedSliverList(
            state: state,
            fetchNextPage: fetchNextPage,
            builderDelegate: delegate,
          );
        }
        Widget desktopListing(
          BuildContext context,
          IndexedWidgetBuilder _,
          int itemCount,
          WidgetBuilder? indicatorBuilder,
        ) {
          final grouping = _groupingFor(state.pages);
          final footer = SliverLayoutBuilder(
            builder: (context, constraints) {
              if (constraints.remainingCacheExtent > 0 &&
                  state.hasNextPage &&
                  !state.isLoading &&
                  state.error == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && widget.controller.value == source) {
                    fetchNextPage();
                  }
                });
              }
              return SliverToBoxAdapter(child: indicatorBuilder?.call(context));
            },
          );
          return SliverLayoutBuilder(
            builder: (context, constraints) {
              final builders = <WidgetBuilder>[];
              void addHeading(int flatIndex) {
                final first = flatIndex == 0 && !widget.lastUpdatedAboveList;
                final label = int.tryParse(
                  grouping.items[flatIndex].fetchedAt,
                ).toDaysAgoFromSeconds(context);
                builders.add(
                  (context) => _dateHeading(context, label, first: first),
                );
              }

              if (widget.displayMode == UpdatesDisplayMode.grid) {
                final gridDelegate = mangaCoverUniformGridDelegate(
                  widget.gridWidth,
                  widget.fixedColumns,
                  titleBelow: true,
                  extraTitleExtent: _kUpdatesCardSubtitleExtent,
                );
                final bleed = isOnDesktopPage(context)
                    ? kMangaCoverCardInset / 2
                    : 0.0;
                final layout =
                    gridDelegate.getLayout(
                          constraints.copyWith(
                            crossAxisExtent:
                                constraints.crossAxisExtent + bleed * 2,
                          ),
                        )
                        as SliverGridRegularTileLayout;
                for (final section in grouping.sections.values) {
                  if (int.tryParse(
                        grouping.items[section.headerFlatIndex].fetchedAt,
                      ) !=
                      null) {
                    addHeading(section.headerFlatIndex);
                  }
                  for (
                    var start = 0;
                    start < section.groups.length;
                    start += layout.crossAxisCount
                  ) {
                    final rowStart = start;
                    final count = (section.groups.length - start).clamp(
                      0,
                      layout.crossAxisCount,
                    );
                    final first = start == 0;
                    final gap = start + count < section.groups.length
                        ? layout.mainAxisStride - layout.childMainAxisExtent
                        : 0.0;
                    builders.add(
                      (context) => DesktopBoxBleed.coverGrid(
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: first ? 0 : bleed,
                            bottom: gap,
                          ),
                          child: GridView.builder(
                            padding: EdgeInsets.zero,
                            primary: false,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: gridDelegate,
                            itemCount: count,
                            itemBuilder: (context, index) => _buildGridCard(
                              context,
                              section.groups[rowStart + index],
                              grouping.items,
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                }
              } else {
                final grouped =
                    widget.groupingMode != UpdatesGroupingMode.disabled;
                final indices = grouped
                    ? grouping.headIndex.keys
                    : Iterable<int>.generate(itemCount);
                for (final flatIndex in indices) {
                  if (grouping.headerIndices.contains(flatIndex)) {
                    addHeading(flatIndex);
                  }
                  if (grouped) {
                    final group =
                        grouping.groups[grouping.headIndex[flatIndex]!];
                    builders.add(
                      (context) =>
                          _buildGroupTile(context, group, grouping.items),
                    );
                  } else {
                    builders.add(
                      (context) => _buildItem(context, state, flatIndex),
                    );
                  }
                }
              }
              return SliverMainAxisGroup(
                slivers: [
                  SliverList.builder(
                    itemCount: builders.length,
                    itemBuilder: (context, index) => builders[index](context),
                  ),
                  footer,
                ],
              );
            },
          );
        }

        return PagedLayoutBuilder<int, ChapterWithMangaDto>(
          state: state,
          fetchNextPage: fetchNextPage,
          builderDelegate: delegate,
          layoutProtocol: PagedLayoutProtocol.sliver,
          completedListingBuilder: desktopListing,
          loadingListingBuilder: desktopListing,
          errorListingBuilder: desktopListing,
        );
      },
    );
  }
}

/// Hold the autoDispose provider during refresh so an unobserved request cannot tear down mid-fetch.
Future<ChapterDto?> refetchChapter(WidgetRef ref, int chapterId) async {
  final provider = chapterProvider(chapterId: chapterId);
  final keepAlive = ref.listenManual(provider, (_, _) {});
  try {
    return await ref.refresh(provider.future);
  } finally {
    keepAlive.close();
  }
}

/// Stops before the first known ID; boundaryFound lets callers stop fetching older pages.
({List<ChapterWithMangaDto> items, bool boundaryFound})
extractNewUpdatesFromPage(
  List<ChapterWithMangaDto> nodes,
  Set<int> existingIds,
) {
  final knownIndex = nodes.indexWhere((c) => existingIds.contains(c.id));
  if (knownIndex >= 0) {
    return (items: nodes.take(knownIndex).toList(), boundaryFound: true);
  }
  return (items: nodes.toList(), boundaryFound: false);
}

class UpdatesScreen extends HookConsumerWidget {
  const UpdatesScreen({super.key});

  // Drop replies after a refresh/filter reset so results from different lists cannot interleave.
  Future<ServerPage<ChapterWithMangaDto>> _fetchPage(
    UpdatesRepository repository,
    int pageKey,
    UpdatesFilter filter,
  ) async {
    final page = await repository.getRecentChaptersPage(
      pageNo: pageKey,
      filter: filter,
    );
    if (page == null) {
      return (items: <ChapterWithMangaDto>[], hasNextPage: false);
    }
    return (items: page.nodes, hasNextPage: page.hasNextPage);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Use the screen context after awaits; row contexts can be recycled during scroll.
    final screenContext = context;
    // Local mode: this iPhone's sources, checked on demand.
    final local = ref.watch(localLibraryActiveProvider);
    final updatesRepository = ref.watch(updatesRepositoryProvider);
    final lastUpdated = local
        ? ref
              .watch(localUpdatesProvider.select((state) => state.checkedAt))
              ?.millisecondsSinceEpoch
              .toString()
        : ref.watch(libraryLastUpdatedProvider).value;
    final combined = ref.watch(combinedUpdatesProvider);
    final selectedChapters = useState<Map<int, ChapterDto>>({});
    // Phones search Updates in place: the field takes the bar and the list
    // keeps only matching series, as in History and the Library.
    final searching = useState(false);
    final titleQuery = useState('');
    final selectionAnchor = useState<int?>(null);
    final filter = ref.watch(updatesFilterProvider);
    final hasActiveFilters = ref.watch(updatesHasActiveFiltersProvider);
    final groupingMode =
        ref.watch(updatesGroupingModeProvider) ?? UpdatesGroupingMode.collapsed;
    final displayMode =
        ref.watch(updatesDisplayModeProvider) ??
        defaultUpdatesDisplayMode(context);
    final gridWidth =
        ref.watch(gridMinWidthProvider) ??
        DBKeys.gridMangaCoverMinWidth.initial;
    // The Library's Items per row, so both grids match.
    final fixedColumns = coverGridColumns(context, ref);
    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final persistentBox =
        phone && ref.watch(libraryPersistentSearchBarProvider).ifNull();
    // The fetcher is captured once; read current filters through a holder to avoid stale closures.
    final latestFilter = useRef(filter);
    latestFilter.value = filter;
    // List resets invalidate replies from earlier generations.
    final generation = useRef(0);
    // Server mode opens with the first page this device saved last time;
    // the server's answer replaces it, instead of loading from empty after
    // every restart. One small file read once, one write per first page.
    final savedPageTried = useRef(false);
    late final ServerPagingController<ChapterWithMangaDto> controller;
    Future<ServerPage<ChapterWithMangaDto>> serverPage(int pageKey) async {
      final repository = ref.read(updatesRepositoryProvider);
      final filter = latestFilter.value;
      if (pageKey != 0) return _fetchPage(repository, pageKey, filter);
      final saved = ref.read(serverUpdatesSnapshotProvider);
      final key = serverUpdatesSnapshotKey(
        ref.read(serverUrlProvider),
        updatesFilterInput(filter).toJson(),
      );
      Future<ServerPage<ChapterWithMangaDto>> fresh() async {
        final page = await _fetchPage(repository, 0, filter);
        unawaited(saved.write(key, page.items));
        return page;
      }

      if (!savedPageTried.value) {
        savedPageTried.value = true;
        final items = await saved.read(key);
        if (items != null && items.isNotEmpty) {
          final gen = generation.value;
          unawaited(
            fresh().then((page) {
              if (context.mounted && gen == generation.value) {
                controller.replaceFirstPage(
                  page.items,
                  hasNextPage: page.hasNextPage,
                );
              }
            }, onError: (Object _) {}),
          );
          return (items: items, hasNextPage: false);
        }
      }
      return fresh();
    }

    controller = useServerPagingController<ChapterWithMangaDto>(
      firstPageKey: 0,
      // Read the repository per request because endpoint switches dispose the captured client.
      fetchPage: (pageKey) async => ref.read(localLibraryActiveProvider)
          ? (
              items: pageKey == 0
                  ? filterLocalUpdates(
                      // The last check's list first: the page keeps its
                      // loading look until then instead of showing empty.
                      await ref
                          .read(localUpdatesProvider.notifier)
                          .restoreSaved()
                          .then((_) => ref.read(localUpdatesProvider).items),
                      latestFilter.value,
                    )
                  : const <ChapterWithMangaDto>[],
              hasNextPage: false,
            )
          : await serverPage(pageKey),
    );
    final resetList = useCallback(() {
      generation.value++;
      selectedChapters.value = ({});
      selectionAnchor.value = null;
      controller.refresh();
    }, []);
    // The rows show an action's change already; only with a filter on may
    // some of them have to go.
    Future<void> afterAction() async {
      if (context.mounted && ref.read(updatesHasActiveFiltersProvider)) {
        resetList();
      }
    }

    ref.listen(shownMarksProvider, (_, marks) {
      bool changes(ChapterWithMangaDto row) =>
          marks[row.id] != null && marksChange(row, marks[row.id]!);
      if (!(controller.items?.any(changes) ?? false)) return;
      controller.mapItems((row) {
        if (!changes(row)) return row;
        final mark = marks[row.id]!;
        return row.copyWith(
          user: row.user.copyWith(
            isRead: mark.isRead,
            lastPageRead: mark.lastPageRead,
            isBookmarked: mark.bookmarks?.isNotEmpty,
          ),
          meta: mark.bookmarks == null
              ? null
              : [
                  for (final entry in row.metaWithBookmarks(mark.bookmarks!))
                    Fragment$ChapterWithMangaDto$meta(
                      key: entry.key,
                      value: entry.value,
                    ),
                ],
        );
      });
    });
    // Local mode checks when Updates opens, unless a recent check stands,
    // and shows chapters as each source answers.
    final shownLocal = useRef(local);
    useEffect(() {
      if (local) {
        // The check's first rebuilds wait for the tab or page to settle.
        runAfterAnimations(() {
          if (context.mounted) {
            unawaited(ref.read(localUpdatesProvider.notifier).check());
          }
        });
      }
      // A server connected, or went out of reach: this screen stays open
      // through the switch, still listing the other mode's chapters.
      if (shownLocal.value != local) {
        shownLocal.value = local;
        // The server's list as last saved, until it answers.
        savedPageTried.value = false;
        resetList();
      }
      return null;
    }, [local]);
    ref.listen(localUpdatesProvider.select((state) => state.items), (
      previous,
      next,
    ) {
      if (!local || identical(previous, next)) return;
      final rows = {for (final item in next) item.id: item.user};
      if (previous == null ||
          !const SetEquality<int>().equals({
            for (final item in previous) item.id,
          }, rows.keys.toSet())) {
        return resetList();
      }
      // Only marks changed: the list stays where it is.
      controller.mapItems((row) {
        final user = rows[row.id];
        return user == null
            ? row
            : row.copyWith(
                user: row.user.copyWith(
                  isRead: user.isRead,
                  isBookmarked: user.isBookmarked,
                  isDownloaded: user.isDownloaded,
                ),
              );
      });
    });
    // A check nobody answered changes nothing on screen, so say why.
    ref.listen(localUpdatesProvider, (previous, next) {
      if (local &&
          (previous?.running ?? false) &&
          !next.running &&
          next.failed > 0 &&
          next.checkedAt == previous?.checkedAt) {
        ref
            .read(toastProvider)
            ?.showError(localErrorMessage(context, const SocketException('')));
      }
    });
    ref.listen(localLibraryIndexProvider, (_, next) {
      if (local && next.hasValue && !next.isLoading) {
        unawaited(ref.read(localUpdatesProvider.notifier).refreshMarks());
      }
    });
    // Custom covers arrive through meta the cached rows were fetched without.
    final coverRevision = ref.watch(customCoverRevisionProvider);
    final isCoverRevisionMount = useRef(true);
    useEffect(() {
      if (isCoverRevisionMount.value) {
        isCoverRevisionMount.value = false;
        return null;
      }
      resetList();
      return null;
    }, [coverRevision]);
    // Use the running-only socket to detect completion; prepend new rows without losing scroll position.
    final lastRunningUpdates = useRef<bool>(false);
    Future<void> liveUpdate() async {
      final gen = generation.value;
      final existingIds = {
        for (final item in controller.items ?? <ChapterWithMangaDto>[]) item.id,
      };
      final newItems = <ChapterWithMangaDto>[];
      // Cap at three pages; larger backlogs reset instead of prepending many stale entries.
      const maxPages = 3;
      for (var pageNo = 0; pageNo < maxPages; pageNo++) {
        final snapshot = await AsyncValue.guard(
          () => updatesRepository.getRecentChaptersPage(
            pageNo: pageNo,
            filter: latestFilter.value,
          ),
        );
        if (generation.value != gen) return;
        final page = snapshot.asData?.value;
        if (page == null) return;
        final result = extractNewUpdatesFromPage(page.nodes, existingIds);
        newItems.addAll(result.items);
        if (result.boundaryFound) break;
        if (!page.hasNextPage) break;
        if (pageNo == maxPages - 1) {
          resetList();
          return;
        }
      }
      if (newItems.isEmpty || !screenContext.mounted) return;
      // Prepend within the first page to preserve page keys and the next fetch key.
      final pages = controller.pages;
      if (pages == null || pages.isEmpty) return;
      controller.value = controller.value.copyWith(
        pages: [
          [...newItems, ...pages.first],
          ...pages.skip(1),
        ],
      );
    }

    // Local mode has no server to poll for library updates.
    if (!local) {
      ref.listen(updateRunningSocketProvider, (_, next) {
        final running = next.value;
        if (running == null) return;
        if (lastRunningUpdates.value && !running) {
          liveUpdate();
        }
        lastRunningUpdates.value = running;
      });
    }
    // Skip the mount run to avoid fetching page zero twice; later server-side filter changes reset all pages.
    final isFilterMount = useRef(true);
    useEffect(() {
      if (isFilterMount.value) {
        isFilterMount.value = false;
        return null;
      }
      resetList();
      return null;
    }, [filter]);
    final selecting = selectedChapters.value.isNotEmpty;
    final desktop = context.usesDesktopShell;
    final topBar = showsMergedTopBar(context);
    final pageScope = useMemoized(FocusScopeNode.new);
    useEffect(() => pageScope.dispose, [pageScope]);
    final wasSelecting = usePrevious(selecting);
    useEffect(() {
      if (!desktop) return null;
      if (selecting && wasSelecting != true) pageScope.requestFocus();
      if (!selecting && wasSelecting == true) selectionAnchor.value = null;
      return null;
    }, [selecting]);
    void clearSelection() {
      selectedChapters.value = ({});
      selectionAnchor.value = null;
    }

    final search = DesktopSearchField(
      query: ref.watch(unifiedSearchQueryProvider),
      onChanged: (value) =>
          ref.read(unifiedSearchQueryProvider.notifier).state = value,
      onNavigate: () =>
          ref.read(unifiedSearchQueryProvider.notifier).state = '',
    );
    final scheme = context.theme.colorScheme;
    final filterButtonKey = useMemoized(GlobalKey.new);
    final displayButtonKey = useMemoized(GlobalKey.new);
    // Around it changes with the layout; what it remembers has to live on.
    final listPlace = useMemoized(GlobalKey.new);
    final selectionMoreButtonKey = useMemoized(GlobalKey.new);
    final filterFocus = useMemoized(FocusNode.new);
    final displayFocus = useMemoized(FocusNode.new);
    useEffect(() {
      return () {
        filterFocus.dispose();
        displayFocus.dispose();
      };
    }, [filterFocus, displayFocus]);
    DesktopToolbarBox buildFilterBox(bool compact) => DesktopToolbarBox(
      key: filterButtonKey,
      borderColor: hasActiveFilters ? scheme.primary : null,
      child: InkWell(
        focusNode: filterFocus,
        onTap: () => showAnchoredPanel(
          context: context,
          buttonKey: filterButtonKey,
          focusNode: filterFocus,
          panelWidth: 400,
          child: const UpdatesFilterPanel(),
        ),
        child: Padding(
          padding: compact
              ? const EdgeInsets.all(9)
              : const EdgeInsets.only(left: 12, right: 6),
          child: Row(
            spacing: 8,
            children: [
              const Icon(FluentIcons.filter_24_regular, size: 20),
              if (!compact) Text(context.l10n.filter),
              if (!compact)
                const Icon(FluentIcons.caret_down_24_filled, size: 20),
            ],
          ),
        ),
      ),
    );
    DesktopToolbarBox buildDisplayBox(bool compact) => DesktopToolbarBox(
      key: displayButtonKey,
      child: Tooltip(
        message: context.l10n.display,
        child: InkWell(
          focusNode: displayFocus,
          onTap: () => showAnchoredPanel(
            context: context,
            buttonKey: displayButtonKey,
            focusNode: displayFocus,
            panelWidth: 400,
            child: const UpdatesDisplayPanel(),
          ),
          child: Padding(
            padding: compact
                ? const EdgeInsets.all(9)
                : const EdgeInsets.only(left: 10, right: 6),
            child: Row(
              spacing: 2,
              children: [
                const Icon(FluentIcons.grid_24_regular, size: 20),
                if (!compact)
                  const Icon(FluentIcons.caret_down_24_filled, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
    final updateState = updateStatusOf(
      local ? const AsyncData(null) : ref.watch(updateProgressSocketProvider),
      context.l10n.update,
    );
    DesktopToolbarBox buildUpdateBox(bool compact) => DesktopToolbarBox(
      borderColor: updateState.running ? scheme.primary : null,
      child: InkWell(
        onTap: () => toggleLibraryUpdate(ref, updateState.running),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: compact
              ? Icon(
                  updateState.running
                      ? FluentIcons.stop_24_regular
                      : FluentIcons.arrow_clockwise_24_regular,
                  size: 20,
                )
              : Row(
                  spacing: 8,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      updateState.running
                          ? FluentIcons.stop_24_regular
                          : FluentIcons.arrow_clockwise_24_regular,
                      size: 20,
                    ),
                    Text(updateState.label),
                  ],
                ),
        ),
      ),
    );
    DesktopToolbarBox buildUpcomingBox(bool compact) => DesktopToolbarBox(
      child: InkWell(
        onTap: () => const UpcomingRoute().push(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: compact
              ? const Icon(FluentIcons.calendar_month_24_regular, size: 20)
              : Row(
                  spacing: 8,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(FluentIcons.calendar_month_24_regular, size: 20),
                    Text(context.l10n.upcoming),
                  ],
                ),
        ),
      ),
    );
    List<Widget> desktopActions(bool compact) => [
      if (compact)
        Tooltip(message: updateState.label, child: buildUpdateBox(true))
      else
        buildUpdateBox(false),
      if (compact)
        Tooltip(message: context.l10n.upcoming, child: buildUpcomingBox(true))
      else
        buildUpcomingBox(false),
      if (compact)
        Tooltip(message: context.l10n.filter, child: buildFilterBox(true))
      else
        buildFilterBox(false),
      buildDisplayBox(compact),
      IconTheme.merge(
        data: const IconThemeData(size: 20),
        child: SyncYomiSyncButton(onSynced: resetList),
      ),
      IconTheme.merge(
        data: const IconThemeData(size: 20),
        child: const UpdateStatusPopupMenu(),
      ),
    ];
    final actions = <Widget>[
      if (desktop)
        ...desktopActions(false)
      else ...[
        if (!local) SyncYomiSyncButton(onSynced: resetList),
        AppleGlassToolbar(
          joined: true,
          actions: [
            if (phone && !persistentBox)
              AppleGlassToolbarAction(
                id: 'search-updates',
                symbol: 'magnifyingglass',
                label: context.l10n.search,
                fallbackIcon: FluentIcons.search_24_regular,
                onPressed: () => searching.value = true,
              ),
            AppleGlassToolbarAction(
              id: 'filter-updates',
              symbol: 'line.3.horizontal.decrease',
              label: context.l10n.filter,
              fallbackIcon: FluentIcons.filter_24_regular,
              color: hasActiveFilters ? scheme.primary : null,
              onPressed: () => showAppBottomSheet<void>(
                context: context,
                toBottomEdge: true,
                builder: (_) => const UpdatesFilterSheet(),
              ),
            ),
            AppleGlassToolbarAction(
              id: 'upcoming',
              symbol: 'calendar',
              label: context.l10n.upcoming,
              fallbackIcon: FluentIcons.calendar_month_24_regular,
              onPressed: () => const UpcomingRoute().push(context),
            ),
          ],
        ),
        const UpdateStatusPopupMenu(),
      ],
    ];
    final selectionHeader = selecting && desktop
        ? ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final rows = controller.items ?? const <ChapterWithMangaDto>[];
              final loadedChapters =
                  combined?.shown(rows).values.toList() ?? rows;
              return ChapterSelectionHeader(
                selected: selectedChapters.value.values.toList(),
                ordered: loadedChapters,
                bulk: loadedChapters,
                anchorId: selectionAnchor.value,
                desktop: true,
                seriesUrl: null,
                moreButtonKey: selectionMoreButtonKey,
                onClear: clearSelection,
                onSelectAll: () => selectedChapters.value = {
                  for (final c in loadedChapters) c.id: c,
                },
                loadSeriesChapters: (mangaId) =>
                    loadSeriesChapters(ref, mangaId),
                refresh: (_) => afterAction(),
                onSelect: (next, anchorId) {
                  selectedChapters.value = next;
                  selectionAnchor.value = anchorId;
                },
              );
            },
          )
        : null;
    final showLastUpdated =
        lastUpdated != null &&
        !(desktop && selecting) &&
        (int.tryParse(lastUpdated) ?? 0) > 0;
    final phoneSearch = phone && !persistentBox && searching.value;
    void selectShown() {
      final rows = controller.items ?? const <ChapterWithMangaDto>[];
      final query = phoneSearch ? titleQuery.value : '';
      selectedChapters.value = {
        for (final row in combined?.shown(rows).values ?? rows)
          if (_titleMatches(row, query)) row.id: row,
      };
    }

    final scaffold = ScrollUnderScaffold(
      appBar: topBar
          ? null
          : phoneSearch
          ? AppBar(
              automaticallyImplyLeading: false,
              titleSpacing: kAppleGlassSearchBarSpacing,
              title: SearchField(
                initialText: titleQuery.value,
                onChanged: (value) => titleQuery.value = value ?? '',
                onClose: () {
                  titleQuery.value = '';
                  searching.value = false;
                },
                closesOnBack: true,
              ),
            )
          : AppBar(
              centerTitle: ApplePageTitle.centered(context),
              title: context.usesDesktopShell
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: search,
                      ),
                    )
                  : ApplePageTitle(
                      context.l10n.updates,
                      onCloud: !local && !ref.watch(serverUnreachableProvider)
                          ? () => openSyncSettings(context)
                          : null,
                    ),
              bottom: persistentBox
                  ? const PhoneSearchBoxBottom(origin: PhoneSearchOrigin.plain)
                  : null,
              actions: actions,
            ),
      body: SelectionBarHost(
        selecting: selecting,
        onClear: clearSelection,
        bar: !selecting || desktop
            ? null
            : MultiChaptersActionsBottomAppBar(
                selectedChapters: selectedChapters,
                afterOptionSelected: afterAction,
                onSelectAll: selectShown,
              ),
        child: Column(
          children: [
            ?selectionHeader,
            Expanded(
              child: Builder(
                builder: (context) => RefreshIndicator(
                  // Below the bar the list scrolls under.
                  edgeOffset: MediaQuery.paddingOf(context).top,
                  onRefresh: () async => local
                      ? unawaited(
                          ref
                              .read(localUpdatesProvider.notifier)
                              .check(force: true),
                        )
                      : resetList(),
                  child: KeepsListPlace(
                    key: listPlace,
                    layout: MediaQuery.sizeOf(context).width,
                    idOf: (widget) => switch (widget) {
                      ChapterMangaListTile(:final chapterWithMangaDto) =>
                        chapterWithMangaDto.id,
                      ChapterMangaGroupedTile(:final head) => head.id,
                      UpdatesGridCard(:final group) => group.head.id,
                      _ => null,
                    },
                    ids: () => [
                      for (final page
                          in controller.value.pages ??
                              const <List<ChapterWithMangaDto>>[])
                        for (final item in page) item.id,
                    ],
                    child: CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: MediaQuery.paddingOf(context).top,
                          ),
                        ),
                        // The list is already there; a check only adds to it.
                        // The line alone follows how far the check is.
                        if (showLastUpdated || local)
                          SliverToBoxAdapter(
                            child: Consumer(
                              builder: (context, ref, _) {
                                final progress = local
                                    ? ref.watch(
                                        localUpdatesProvider.select(
                                          (state) => state.progress,
                                        ),
                                      )
                                    : null;
                                return showLastUpdated
                                    ? _lastUpdatedLine(
                                        context,
                                        lastUpdated,
                                        progress,
                                      )
                                    : progress == null
                                    ? const SizedBox.shrink()
                                    : _localCheckingLine(context, progress);
                              },
                            ),
                          ),
                        _UpdatesPagedList(
                          controller: controller,
                          groupingMode: groupingMode,
                          displayMode: displayMode,
                          gridWidth: gridWidth,
                          fixedColumns: fixedColumns,
                          selectedChapters: selectedChapters,
                          selectionAnchor: selectionAnchor,
                          getGeneration: () => generation.value,
                          screenContext: screenContext,
                          resetList: resetList,
                          refetchChapter: (id) => refetchChapter(ref, id),
                          lastUpdatedAboveList: showLastUpdated,
                          combined: combined,
                          titleQuery: phoneSearch ? titleQuery.value : '',
                        ),
                        const SliverBottomInset(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    Widget content = scaffold;
    if (desktop) {
      content = FocusScope(
        node: pageScope,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape &&
              selecting) {
            clearSelection();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: content,
      );
    }
    if (!topBar) return content;
    return TopBarSlot(
      content: LayoutBuilder(
        builder: (context, constraints) {
          final compact = updatesToolbarIsCompact(
            context,
            constraints,
            updateLabel: updateState.label,
            upcomingLabel: context.l10n.upcoming,
            filterLabel: context.l10n.filter,
          );
          return desktopToolbarRow(
            search: search,
            actions: desktopActions(compact),
            spacedActionCount: 4,
            gap: compact ? 4 : kDesktopTopBarGap,
          );
        },
      ),
      minWidth: updatesTopBarSlotMinWidth(),
      child: content,
    );
  }
}
