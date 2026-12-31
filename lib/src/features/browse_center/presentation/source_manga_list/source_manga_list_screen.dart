// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../constants/db_keys.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/hooks/paging_controller_hook.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../utils/platform/platform_runtime.dart';
import '../../../../utils/webui_meta/webui_settings.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/desktop/desktop_view_switch.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../widgets/ios/apple_glass_segments.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/ios/apple_page_title.dart';
import '../../../../widgets/ios/collapsing_title_scaffold.dart';
import '../../../../widgets/ios/side_bar.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/server_image.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../library/presentation/library/widgets/desktop_library_panels.dart';
import '../../../library/presentation/library/widgets/desktop_library_toolbar.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../sync/controller/sync_settling.dart';
import '../../data/source_repository/source_repository.dart';
import '../../domain/filter/filter_model.dart';
import '../../domain/source/source_model.dart';
import '../source/controller/source_controller.dart';
import '../source/widgets/source_context_menu.dart';
import '../source_preference/controller/source_preference_controller.dart';
import 'controller/source_manga_controller.dart';
import 'source_page_sequence.dart';
import 'widgets/desktop_source_display_panel.dart';
import 'widgets/desktop_source_filter_panel.dart';
import 'widgets/desktop_source_search_box.dart';
import 'widgets/source_manga_display_icon_popup.dart';
import 'widgets/source_manga_display_view.dart';
import 'widgets/source_manga_filter.dart';
import 'widgets/source_switcher_menu.dart';
import 'widgets/source_type_selectable_chip.dart';

const double _sourceSwitcherNameMaxWidth = 220;
const double _sourceSearchMinWidth = 100;
const _sourceSwitcherBaseWidth = 16.0 + 28.0 + 8.0 + 4.0 + 20.0;
const double _glassSegmentHeight = 48;
const double _glassResultSpacing = 10;

// Compact controls first so the search retains its preferred width.
bool _sourceCatalogueIsCompact(
  BuildContext context,
  BoxConstraints constraints, {
  required String filterLabel,
  required double leadingWidth,
  required int actionCount,
}) {
  if (!constraints.hasBoundedWidth) return false;
  final labelWidth = measureToolbarLabelWidth(context, filterLabel);
  final neededBesidesSearch =
      2 * kDesktopToolbarSlotHPadding +
      (3 + (actionCount > 2 ? 1 : 0)) * kDesktopTopBarGap +
      leadingWidth +
      (kToolbarFilterFullChrome + labelWidth + kToolbarBoxBorderWidth) +
      (kToolbarDisplayBoxWidth + kToolbarBoxBorderWidth) +
      (actionCount - 2) * kDesktopToolbarIconButtonExtent;
  return constraints.maxWidth - neededBesidesSearch <
      kTopBarSearchPreferredWidth;
}

double _sourceSwitcherNameWidth(
  double maxWidth, {
  required double backWidth,
  required int actionCount,
}) {
  final fixedBesidesSearch =
      2 * kDesktopToolbarSlotHPadding +
      (3 + (actionCount > 2 ? 1 : 0)) * kDesktopTopBarGap +
      backWidth +
      _sourceSwitcherBaseWidth +
      (kToolbarFilterCompactWidth + kToolbarBoxBorderWidth) +
      (kToolbarDisplayBoxWidth + kToolbarBoxBorderWidth) +
      (actionCount - 2) * kDesktopToolbarIconButtonExtent;
  return (maxWidth - fixedBesidesSearch - _sourceSearchMinWidth)
      .clamp(0, _sourceSwitcherNameMaxWidth)
      .toDouble();
}

class SourceMangaListScreen extends HookConsumerWidget {
  const SourceMangaListScreen({
    super.key,
    required this.sourceId,
    required this.sourceType,
    this.initialQuery,
    this.keptSearch,
  });
  final String sourceId;
  final SourceType sourceType;
  final String? initialQuery;

  /// The search made earlier on this page, kept while browsing popular or
  /// latest so its tab stays until the search is cleared.
  final String? keptSearch;

  Future<ServerPage<MangaDto>> _fetchPage(
    SourceRepository repository,
    int pageKey, {
    String? query,
    List<FilterChange>? filter,
    bool hideLibraryEntries = false,
  }) async {
    final page = await repository.fetchSourceManga(
      sourceId: sourceId,
      sourceType: sourceType,
      page: pageKey,
      query: query,
      filters: filter,
    );
    if (page == null) return (items: <MangaDto>[], hasNextPage: false);
    final items = visibleSourceMangas(
      page.mangas,
      hideLibraryEntries: hideLibraryEntries,
    );
    return (items: items, hasNextPage: page.hasNextPage.ifNull());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hideLibraryEntries = ref.watch(
      webUiBoolProvider('hideLibraryEntries'),
    );
    final appliedFilter = ref.watch(appliedSourceFilterProvider(sourceId));
    final appliedFilterNotifier = ref.watch(
      appliedSourceFilterProvider(sourceId).notifier,
    );
    final filtersProvider = baseSourceMangaFilterListProvider(sourceId);
    final filterList = ref.watch(filtersProvider).value;
    ref.listen(filtersProvider, (_, next) {
      if (next.value case final filters?) appliedFilterNotifier.follow(filters);
    });
    final source = ref.watch(sourceProvider(sourceId));

    final query = useState(initialQuery);
    final selecting = useState(false);
    final searchDraft = useRef(initialQuery);
    useEffect(() {
      searchDraft.value = query.value;
      return null;
    }, [query.value]);
    final glassLayout = supportsAppleGlass(context);
    // A search made here keeps its field open; a filter alone doesn't.
    final showSearch = useState(initialQuery.isNotBlank);
    final sourcePages = useMemoized(() => SourcePageSequence<MangaDto>());
    // Counts first pages asked for: a new one ends the wait for the last.
    final asked = useRef(0);
    final controller = useServerPagingController<MangaDto>(
      firstPageKey: 1,
      // Read per request because endpoint switches dispose the previous client.
      fetchPage: (pageKey) async {
        final repository = ref.read(sourceRepositoryProvider);
        final hideLibraryEntries = ref.read(
          webUiBoolProvider('hideLibraryEntries'),
        );
        final currentQuery = query.value;
        final currentFilter = ref.read(appliedSourceFilterProvider(sourceId));
        Future<ServerPage<MangaDto>> fetch() => sourcePages.fetch(
          pageKey,
          (sourcePage) => _fetchPage(
            repository,
            sourcePage,
            hideLibraryEntries: hideLibraryEntries,
            query: currentQuery,
            filter: currentFilter,
          ),
        );
        if (pageKey != 1) return fetch();
        final request = ++asked.value;
        final page = await untilReady(
          fetch,
          syncing: () => context.mounted && ref.read(syncSettlingProvider),
          wanted: () => context.mounted && request == asked.value,
        );
        // The filters were asked for too early as well.
        final filters = baseSourceMangaFilterListProvider(sourceId);
        if (context.mounted && ref.read(filters).hasError) {
          ref.invalidate(filters);
        }
        return page;
      },
    );
    void refresh() {
      sourcePages.refresh();
      controller.refresh();
    }

    // A phone that folds or turns has another page around the list, which
    // keeps its place and what is selected in it.
    final displayKey = useMemoized(GlobalKey.new);
    final filterButtonKey = useMemoized(GlobalKey.new);
    final displayButtonKey = useMemoized(GlobalKey.new);
    final switcherButtonKey = useMemoized(GlobalKey.new);
    final filterFocus = useFocusNode();
    final displayFocus = useFocusNode();
    final searchFocus = useFocusNode();

    useEffect(() {
      // Providers cannot update during build, and the write reorders the
      // Browse page below: wait until this page has slid in.
      runAfterAnimations(() {
        if (!context.mounted) return;
        ref.read(sourceRecentIdsProvider.notifier).recordOpened(sourceId);
      });
      return null;
    }, [sourceId]);

    useEffect(() {
      refresh();
      return null;
    }, [hideLibraryEntries]);

    // A source's settings decide what it lists, so it loads again after a
    // change: once, when the reader is back from them.
    final inSettings = useRef(false);
    final changedThere = useRef(false);
    void reload() {
      changedThere.value = false;
      // ignore: unused_result
      ref.refresh(filtersProvider);
      refresh();
    }

    ref.listen(sourcePreferenceChangesProvider(sourceId), (_, _) {
      if (inSettings.value) {
        changedThere.value = true;
      } else {
        reload();
      }
    });
    // Over the source, so back returns to it.
    Future<void> openSettings() async {
      inSettings.value = true;
      await SourcePreferenceRoute(sourceId: sourceId).push<void>(context);
      inSettings.value = false;
      if (context.mounted && changedThere.value) reload();
    }

    void resetFilters() {
      if (!context.mounted) return;
      appliedFilterNotifier.reset();
      // As Mihon's Reset: many extensions read genres from their site after
      // the first request and list them from the next. Before the series, as
      // an extension answers one request at a time and those wait for the site.
      // ignore: unused_result
      ref.refresh(filtersProvider);
      refresh();
    }

    return source.showUiWhenData(
      context,
      (data) {
        final topBar = showsMergedTopBar(context);
        final glass = glassLayout;
        final sourceName = data?.displayName ?? context.l10n.source;
        final sourceHome = Uri.tryParse(data?.homeUrl ?? '');
        final sourceHost =
            data?.id != '0' &&
                sourceHome != null &&
                (sourceHome.scheme == 'https' || sourceHome.scheme == 'http') &&
                sourceHome.host.contains('.') &&
                !sourceHome.host.toLowerCase().endsWith('.local') &&
                !RegExp(r'^\d+(\.\d+){3}$').hasMatch(sourceHome.host)
            ? '${sourceHome.scheme}://${sourceHome.host}'
            : null;
        final backButton = detailNavigationBackButton(context);
        final title = Text(sourceName);
        final supportsLatest = data?.supportsLatest == true;

        // The search the Search tab returns to.
        final activeSearch = sourceType == SourceType.SEARCH
            ? query.value
            : keptSearch;

        void openType(SourceType type, {String? withQuery}) {
          if (type == sourceType) {
            if (type == SourceType.SEARCH) {
              query.value = withQuery;
              showSearch.value = withQuery.isNotBlank;
              refresh();
            }
            return;
          }
          final searching = type == SourceType.SEARCH;
          // Popular and Latest start over: no search, no filters.
          if (!searching) appliedFilterNotifier.reset();
          SourceTypeRoute(
            sourceId: sourceId,
            sourceType: type,
            query: searching ? withQuery ?? activeSearch : null,
          ).go(context);
        }

        /// Drops the search, and with it the Search tab.
        void clearSearch() {
          showSearch.value = false;
          searchDraft.value = null;
          if (sourceType == SourceType.SEARCH) {
            appliedFilterNotifier.reset();
            SourceTypeRoute(
              sourceId: sourceId,
              sourceType: SourceType.POPULAR,
            ).go(context);
          } else if (keptSearch.isNotBlank) {
            SourceTypeRoute(
              sourceId: sourceId,
              sourceType: sourceType,
            ).go(context);
          }
        }

        Future<void> showFilters() async {
          final filters = filterList;
          if (filters == null || filters.isEmpty) {
            if (sourceType != SourceType.SEARCH) {
              openType(SourceType.SEARCH);
            } else if (showSearch.value) {
              searchFocus.requestFocus();
            } else {
              showSearch.value = true;
            }
            return;
          }
          await showAppBottomSheet<void>(
            context: context,
            builder: (sheetContext) => SourceMangaFilter(
              inSheet: true,
              sourceId: sourceId,
              appliedChanges: appliedFilter,
              currentQuery: () => searchDraft.value,
              onSavedSearchSelected: (savedQuery, changes) {
                Navigator.pop(sheetContext);
                if (!context.mounted) return;
                appliedFilterNotifier.apply(changes);
                openType(SourceType.SEARCH, withQuery: savedQuery);
              },
              onReset: resetFilters,
              onSubmitted: (value) {
                Navigator.pop(sheetContext);
                if (!context.mounted) return;
                appliedFilterNotifier.apply(value ?? const []);
                if (sourceType == SourceType.SEARCH) {
                  refresh();
                } else {
                  openType(
                    SourceType.SEARCH,
                    withQuery: searchDraft.value.isNotBlank
                        ? searchDraft.value
                        : null,
                  );
                }
              },
            ),
          );
        }

        final glassActions = <Widget>[
          Padding(
            padding: EdgeInsetsDirectional.only(
              end: SideControls.aside(context) ? 0 : 12,
            ),
            child: AppleGlassToolbar(
              joined: true,
              actions: [
                AppleGlassToolbarAction(
                  id: 'search-source',
                  symbol: 'magnifyingglass',
                  label: context.l10n.search,
                  onPressed: () => showSearch.value = true,
                  fallbackIcon: FluentIcons.search_24_regular,
                ),
                AppleGlassToolbarAction(
                  id: 'source-menu',
                  symbol: 'ellipsis',
                  label: context.l10n.more,
                  onPressed: null,
                  fallbackIcon: FluentIcons.more_horizontal_24_regular,
                  menu: [
                    AppleGlassToolbarMenuItem(
                      id: 'display',
                      title: context.l10n.displayMode,
                      symbol: 'square.grid.2x2',
                      fallbackIcon: FluentIcons.grid_24_regular,
                      onSelected: () =>
                          SourceMangaDisplayIconPopup.show(context, ref),
                    ),
                    if (data?.isConfigurable == true)
                      AppleGlassToolbarMenuItem(
                        id: 'settings',
                        title: context.l10n.settings,
                        symbol: 'gearshape',
                        fallbackIcon: FluentIcons.settings_24_regular,
                        onSelected: openSettings,
                      ),
                    if (data?.homeUrl.isNotBlank == true)
                      AppleGlassToolbarMenuItem(
                        id: 'home',
                        title: context.l10n.openHomepage,
                        symbol: 'globe',
                        fallbackIcon: FluentIcons.globe_24_regular,
                        onSelected: () =>
                            openSourceHomepage(context, ref, data?.homeUrl),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ];
        final actions = <Widget>[
          AppleGlassToolbarButton(
            id: 'search-source',
            symbol: 'magnifyingglass',
            label: context.l10n.search,
            onPressed: () => showSearch.value = true,
            fallbackIcon: FluentIcons.search_24_regular,
          ),
          // One menu, as with Liquid Glass: four icons cut the source's
          // name short on a small phone.
          PopupMenuButton<void>(
            icon: const Icon(FluentIcons.more_vertical_24_regular),
            tooltip: context.l10n.more,
            itemBuilder: (_) => [
              PopupMenuItem<void>(
                onTap: () => SourceMangaDisplayIconPopup.show(context, ref),
                child: Text(context.l10n.displayMode),
              ),
              if ((data?.isConfigurable).ifNull())
                PopupMenuItem<void>(
                  onTap: openSettings,
                  child: Text(context.l10n.settings),
                ),
              if (data?.homeUrl.isNotBlank ?? false)
                PopupMenuItem<void>(
                  onTap: () => openSourceHomepage(context, ref, data!.homeUrl),
                  child: Text(context.l10n.openHomepage),
                ),
            ],
          ),
        ];
        final catalogueChips = Row(
          children: [
            SourceTypeSelectableChip(
              value: SourceType.POPULAR,
              groupValue: sourceType,
              onSelected: (_) => openType(SourceType.POPULAR),
            ),
            if (supportsLatest)
              SourceTypeSelectableChip(
                value: SourceType.LATEST,
                groupValue: sourceType,
                onSelected: (_) => openType(SourceType.LATEST),
              ),
          ],
        );
        // Search results show under Filter, as a search is a filter; no
        // separate tab.
        final filterIndex = supportsLatest ? 2 : 1;
        final glassSegments = AppleGlassSegments(
          labels: [
            context.l10n.sourceTypePopular,
            if (supportsLatest) context.l10n.sourceTypeLatest,
            context.l10n.filter,
          ],
          symbols: [
            'heart',
            if (supportsLatest) 'clock',
            'line.3.horizontal.decrease',
          ],
          selectedIndex: switch (sourceType) {
            SourceType.LATEST when supportsLatest => 1,
            SourceType.SEARCH => filterIndex,
            _ => 0,
          },
          actionIndices: {filterIndex},
          onSelected: (index) {
            if (index == filterIndex) {
              showFilters();
            } else {
              openType(index == 0 ? SourceType.POPULAR : SourceType.LATEST);
            }
          },
          fallback: PreferredSize(
            preferredSize: const Size.fromHeight(_glassSegmentHeight),
            child: Row(
              children: [
                Flexible(child: catalogueChips),
                TextButton.icon(
                  onPressed: showFilters,
                  icon: const Icon(FluentIcons.filter_24_regular),
                  label: Text(context.l10n.filter),
                ),
              ],
            ),
          ),
        );
        final toolbarBottom = Column(
          children: [
            if (!glass) ...[
              // Longer words than a small phone's width scroll.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      SourceTypeSelectableChip(
                        value: SourceType.POPULAR,
                        groupValue: sourceType,
                        onSelected: (val) {
                          if (sourceType == SourceType.POPULAR) return;
                          SourceTypeRoute(
                            sourceId: sourceId,
                            sourceType: SourceType.POPULAR,
                          ).go(context);
                        },
                      ),
                      if ((data?.supportsLatest).ifNull())
                        SourceTypeSelectableChip(
                          value: SourceType.LATEST,
                          groupValue: sourceType,
                          onSelected: (val) {
                            if (sourceType == SourceType.LATEST) return;
                            SourceTypeRoute(
                              sourceId: sourceId,
                              sourceType: SourceType.LATEST,
                            ).go(context);
                          },
                        ),
                      Builder(
                        builder: (context) => SourceTypeSelectableChip(
                          value: SourceType.SEARCH,
                          groupValue: sourceType,
                          onSelected: (val) => SourceTypeRoute(
                            sourceId: sourceId,
                            sourceType: SourceType.SEARCH,
                          ).go(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 0),
            ],
            if (showSearch.value)
              Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: context.windowSizeClass >= WindowSizeClass.expanded
                      ? context.widthScale(scale: .5)
                      : null,
                  child: Padding(
                    // The large-title header already sets the side margins.
                    padding: glass
                        ? const EdgeInsets.symmetric(vertical: 4)
                        : KEdgeInsets.h16v4.size,
                    child: SearchField(
                      key: ValueKey(activeSearch),
                      initialText: activeSearch,
                      autofocus:
                          glass || isAndroidRuntime && activeSearch.isBlank,
                      focusNode: glass ? searchFocus : null,
                      labelText: glass
                          ? context.l10n.searchSourceHint(sourceName)
                          : null,
                      onChanged: (value) => searchDraft.value = value,
                      onClose: glass
                          ? clearSearch
                          : () => showSearch.value = (false),
                      closesOnBack: sourceType != SourceType.SEARCH,
                      onSubmitted: (val) {
                        if (glass && val.isBlank) {
                          clearSearch();
                        } else if (sourceType == SourceType.SEARCH) {
                          query.value = val;
                          refresh();
                        } else {
                          if (val == null) return;
                          SourceTypeRoute(
                            sourceId: sourceId,
                            sourceType: SourceType.SEARCH,
                            query: val,
                          ).go(context);
                        }
                      },
                    ),
                  ),
                ),
              ),
          ],
        );
        Widget displayView({required double topPadding}) =>
            SourceMangaDisplayView(
              key: displayKey,
              sourceId: sourceId,
              sourceType: sourceType,
              controller: controller,
              source: data,
              topPadding: topPadding,
              onSelectingChanged: (v) {
                if (context.mounted) selecting.value = v;
              },
            );
        final listBody = RefreshIndicator(
          onRefresh: () async => refresh(),
          child: displayView(
            topPadding: glass ? _glassSegmentHeight + _glassResultSpacing : 0,
          ),
        );
        if (context.usesDesktopShell) {
          void submitSearch(String? val) {
            if (sourceType == SourceType.SEARCH) {
              query.value = val;
              refresh();
            } else {
              if (val == null) return;
              SourceTypeRoute(
                sourceId: sourceId,
                sourceType: SourceType.SEARCH,
                query: val,
              ).go(context);
            }
          }

          void openFilterPanel() {
            final filters = filterList;
            if (filters == null) return;
            showAnchoredPanel(
              context: context,
              buttonKey: filterButtonKey,
              focusNode: filterFocus,
              panelWidth: 720,
              panelHeight: 600,
              child: DesktopSourceFilterPanel(
                sourceId: sourceId,
                appliedChanges: appliedFilter,
                currentQuery: () => searchDraft.value,
                onSavedSearchSelected: (savedQuery, changes) {
                  appliedFilterNotifier.apply(changes);
                  if (sourceType == SourceType.SEARCH) {
                    query.value = savedQuery;
                    refresh();
                  } else {
                    SourceTypeRoute(
                      sourceId: sourceId,
                      sourceType: SourceType.SEARCH,
                      query: savedQuery,
                    ).go(context);
                  }
                },
                onReset: resetFilters,
                onSubmitted: (value) {
                  appliedFilterNotifier.apply(value ?? const []);
                  if (sourceType == SourceType.SEARCH) {
                    refresh();
                  } else {
                    final draft = searchDraft.value;
                    SourceTypeRoute(
                      sourceId: sourceId,
                      sourceType: SourceType.SEARCH,
                      query: draft.isNotBlank ? draft : null,
                    ).go(context);
                  }
                },
              ),
            );
          }

          void openDisplayPanel() => showAnchoredPanel(
            context: context,
            buttonKey: displayButtonKey,
            focusNode: displayFocus,
            panelWidth: 320,
            child: const DesktopSourceDisplayPanel(),
          );

          void openWebView() {
            openSourceHomepage(context, ref, data?.homeUrl);
          }

          Widget switcherButton({
            double nameMaxWidth = _sourceSwitcherNameMaxWidth,
          }) => InkWell(
            key: switcherButtonKey,
            borderRadius: BorderRadius.circular(8),
            onTap: () => showSourceSwitcherMenu(
              context: context,
              ref: ref,
              buttonKey: switcherButtonKey,
              currentSourceId: sourceId,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: nameMaxWidth == 0 ? 6 : 8,
                vertical: 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: ServerImage(
                      imageUrl: data?.iconUrl ?? '',
                      size: const Size.square(28),
                    ),
                  ),
                  if (nameMaxWidth > 0) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Tooltip(
                        message: data?.displayName ?? context.l10n.source,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: nameMaxWidth),
                          child: Text(
                            data?.displayName ?? context.l10n.source,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(FluentIcons.chevron_down_24_regular, size: 20),
                  ],
                ],
              ),
            ),
          );

          Widget catalogueSearchBox() => ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kDesktopSearchMaxWidth),
            child: CatalogueSearchBox(
              key: ValueKey(query.value),
              initialText: query.value,
              hintText: context.l10n.searchSourceHint(
                data?.displayName ?? context.l10n.source,
              ),
              focusNode: searchFocus,
              autofocus: sourceType == SourceType.SEARCH && query.value.isBlank,
              onChanged: (value) => searchDraft.value = value,
              onSubmitted: submitSearch,
              onCleared: () {
                if (sourceType == SourceType.SEARCH) {
                  Navigator.of(context).maybePop();
                }
              },
            ),
          );

          List<Widget> desktopActions({
            bool compact = false,
            bool iconOnly = false,
          }) {
            final scheme = context.theme.colorScheme;
            final hasFilters = filterList != null;
            final displayMode =
                ref.watch(sourceDisplayModeProvider) ??
                DBKeys.sourceDisplayMode.initial;
            final filterBox = DesktopToolbarBox(
              key: filterButtonKey,
              borderColor: appliedFilter.isNotEmpty ? scheme.primary : null,
              child: InkWell(
                focusNode: filterFocus,
                onTap: hasFilters ? openFilterPanel : null,
                child: Padding(
                  padding: iconOnly
                      ? const EdgeInsets.all(9)
                      : const EdgeInsets.only(left: 12, right: 6),
                  child: Row(
                    spacing: 8,
                    children: [
                      const Icon(FluentIcons.filter_24_regular, size: 20),
                      if (!compact) Text(context.l10n.filter),
                      if (!iconOnly)
                        const Icon(FluentIcons.caret_down_24_filled, size: 20),
                    ],
                  ),
                ),
              ),
            );
            return [
              Opacity(
                opacity: hasFilters ? 1 : 0.38,
                child: compact
                    ? Tooltip(message: context.l10n.filter, child: filterBox)
                    : filterBox,
              ),
              DesktopToolbarBox(
                key: displayButtonKey,
                child: Tooltip(
                  message: context.l10n.display,
                  child: InkWell(
                    focusNode: displayFocus,
                    onTap: openDisplayPanel,
                    child: Padding(
                      padding: iconOnly
                          ? const EdgeInsets.all(9)
                          : const EdgeInsets.only(left: 10, right: 6),
                      child: Row(
                        spacing: 2,
                        children: [
                          Icon(displayMode.icon, size: 20),
                          if (!iconOnly)
                            const Icon(
                              FluentIcons.caret_down_24_filled,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (data?.homeUrl.isNotBlank ?? false)
                IconButton(
                  tooltip: context.l10n.openHomepage,
                  onPressed: openWebView,
                  icon: const Icon(FluentIcons.globe_24_regular),
                ),
              if ((data?.isConfigurable).ifNull())
                IconButton(
                  tooltip: context.l10n.settings,
                  onPressed: openSettings,
                  icon: const Icon(FluentIcons.settings_24_regular),
                ),
            ];
          }

          Widget desktopViewSwitch() {
            final types = [
              SourceType.POPULAR,
              if ((data?.supportsLatest).ifNull()) SourceType.LATEST,
              SourceType.SEARCH,
            ];
            String label(SourceType type) => switch (type) {
              SourceType.POPULAR => context.l10n.sourceTypePopular,
              SourceType.LATEST => context.l10n.sourceTypeLatest,
              SourceType.SEARCH => context.l10n.searchResults,
              SourceType.$unknown => '',
            };
            var selected = types.indexOf(sourceType);
            if (selected < 0) selected = 0;
            return DesktopViewSwitchBar(
              labels: [for (final type in types) label(type)],
              selectedIndex: selected,
              onChanged: (index) {
                final next = types[index];
                if (next == SourceType.SEARCH) {
                  final draft = searchDraft.value ?? query.value;
                  if (draft.isBlank) {
                    if (next != sourceType) {
                      SourceTypeRoute(
                        sourceId: sourceId,
                        sourceType: next,
                      ).go(context);
                    }
                    searchFocus.requestFocus();
                    return;
                  }
                  submitSearch(draft);
                  return;
                }
                if (next == sourceType) return;
                SourceTypeRoute(
                  sourceId: sourceId,
                  sourceType: next,
                ).go(context);
              },
            );
          }

          final desktopScaffold = Scaffold(
            body: Column(
              children: [
                desktopViewSwitch(),
                Expanded(child: listBody),
              ],
            ),
          );
          final backWidth = backButton != null
              ? kDesktopToolbarIconButtonExtent
              : 0.0;
          final iconCount =
              ((data?.homeUrl.isNotBlank ?? false) ? 1 : 0) +
              ((data?.isConfigurable).ifNull() ? 1 : 0);
          final slotActionCount = 2 + iconCount;
          final switcherWidth =
              _sourceSwitcherBaseWidth + _sourceSwitcherNameMaxWidth;
          final leadingWidth = backWidth + switcherWidth;
          return TopBarSlot(
            content: LayoutBuilder(
              builder: (context, constraints) {
                final compact = _sourceCatalogueIsCompact(
                  context,
                  constraints,
                  filterLabel: context.l10n.filter,
                  leadingWidth: leadingWidth,
                  actionCount: slotActionCount,
                );
                final nameWidth = compact
                    ? _sourceSwitcherNameWidth(
                        constraints.maxWidth,
                        backWidth: backWidth,
                        actionCount: slotActionCount,
                      )
                    : _sourceSwitcherNameMaxWidth;
                final aside = SideControls.aside(context);
                return desktopToolbarRow(
                  // The source's name has no room beside the page.
                  back: aside ? backButton : null,
                  leading: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (backButton != null && !aside)
                        SizedBox.square(
                          dimension: kDesktopToolbarIconButtonExtent,
                          child: backButton,
                        ),
                      Tooltip(
                        message: data?.displayName ?? context.l10n.source,
                        child: switcherButton(nameMaxWidth: nameWidth),
                      ),
                    ],
                  ),
                  search: catalogueSearchBox(),
                  actions: desktopActions(
                    compact: compact,
                    iconOnly: nameWidth == 0,
                  ),
                  spacedActionCount: 2,
                );
              },
            ),
            minWidth: searchTopBarSlotMinWidth(slotActionCount, leadingWidth),
            child: desktopScaffold,
          );
        }
        if (glass && !topBar) {
          // As on iOS: the large title scrolls up into the bar, the
          // segments stay pinned under it, and pulling down above the title
          // reloads the catalogue.
          return CollapsingTitleScaffold(
            title: sourceName,
            subtitle: sourceHost,
            // The search takes the bar's place, above the title.
            barSearch: showSearch.value
                ? SearchField(
                    key: ValueKey(activeSearch),
                    initialText: activeSearch,
                    autofocus: activeSearch.isBlank,
                    focusNode: searchFocus,
                    onChanged: (value) => searchDraft.value = value,
                    onClose: clearSearch,
                    closesOnBack: sourceType != SourceType.SEARCH,
                    onSubmitted: (val) {
                      if (val.isBlank) {
                        clearSearch();
                      } else {
                        openType(SourceType.SEARCH, withQuery: val);
                      }
                    },
                  )
                : null,
            pinned: glassSegments,
            actions: glassActions,
            onRefresh: () async => refresh(),
            body: Builder(
              builder: (context) => displayView(
                topPadding: AppleGlassFloatingHeader.insetOf(context),
              ),
            ),
          );
        }
        final scaffold = Scaffold(
          appBar: topBar
              ? null
              : SideAppBar(
                  AppBar(
                    leading: backButton,
                    title: glass ? null : title,
                    actions: glass ? glassActions : actions,
                    bottom: glass
                        ? null
                        : PreferredSize(
                            // Android's chips keep a 48 px touch target.
                            preferredSize: isAndroidRuntime
                                ? Size.fromHeight(showSearch.value ? 120 : 64)
                                : kCalculateAppBarBottomSize([
                                    true,
                                    showSearch.value,
                                  ]),
                            child: toolbarBottom,
                          ),
                  ),
                ),
          // Edge-drag conflicts with the system back gesture.
          endDrawerEnableOpenDragGesture: false,
          endDrawer: filterList != null
              ? Drawer(
                  width: kDrawerWidth,
                  shape: const RoundedRectangleBorder(),
                  child: Builder(
                    builder: (context) => SourceMangaFilter(
                      sourceId: sourceId,
                      appliedChanges: appliedFilter,
                      currentQuery: () => searchDraft.value,
                      onSavedSearchSelected: (savedQuery, changes) {
                        Navigator.pop(context);
                        appliedFilterNotifier.apply(changes);
                        if (sourceType == SourceType.SEARCH) {
                          query.value = savedQuery;
                          showSearch.value = savedQuery.isNotBlank;
                          refresh();
                        } else {
                          SourceTypeRoute(
                            sourceId: sourceId,
                            sourceType: SourceType.SEARCH,
                            query: savedQuery,
                          ).go(context);
                        }
                      },
                      onReset: resetFilters,
                      onSubmitted: (value) {
                        Navigator.pop(context);
                        appliedFilterNotifier.apply(value ?? const []);
                        refresh();
                      },
                    ),
                  ),
                )
              : null,
          body: glass
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 7, 20, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ApplePageTitle(sourceName),
                          if (sourceHost != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              sourceHost,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodyMedium?.copyWith(
                                color: context.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    toolbarBottom,
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          listBody,
                          Align(
                            alignment: Alignment.topCenter,
                            child: glassSegments,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : topBar
              ? Column(
                  children: [
                    toolbarBottom,
                    Expanded(child: listBody),
                  ],
                )
              : listBody,
          floatingActionButton:
              !glass &&
                  !selecting.value &&
                  sourceType == SourceType.SEARCH &&
                  filterList != null
              ? Builder(
                  builder: (context) => FloatingActionButton.extended(
                    icon: Icon(FluentIcons.filter_24_regular),
                    onPressed: () =>
                        context.windowSizeClass >= WindowSizeClass.medium
                        ? Scaffold.of(context).openEndDrawer()
                        : showAppBottomSheet<void>(
                            context: context,
                            builder: (context) => SourceMangaFilter(
                              inSheet: true,
                              sourceId: sourceId,
                              appliedChanges: appliedFilter,
                              currentQuery: () => searchDraft.value,
                              onSavedSearchSelected: (savedQuery, changes) {
                                Navigator.pop(context);
                                appliedFilterNotifier.apply(changes);
                                if (sourceType == SourceType.SEARCH) {
                                  query.value = savedQuery;
                                  showSearch.value = savedQuery.isNotBlank;
                                  refresh();
                                } else {
                                  SourceTypeRoute(
                                    sourceId: sourceId,
                                    sourceType: SourceType.SEARCH,
                                    query: savedQuery,
                                  ).go(context);
                                }
                              },
                              onReset: resetFilters,
                              onSubmitted: (value) {
                                Navigator.pop(context);
                                appliedFilterNotifier.apply(value ?? const []);
                                refresh();
                              },
                            ),
                          ),
                    label: Text(context.l10n.filter),
                  ),
                )
              : null,
        );
        return titleTopBarSlot(
          topBar: topBar,
          leading: backButton,
          title: title,
          actions: actions,
          child: scaffold,
        );
      },
      refresh: () => ref.refresh(sourceProvider(sourceId)),
      wrapper: (body) {
        final topBar = showsMergedTopBar(context);
        final backButton = detailNavigationBackButton(context);
        final title = Text(context.l10n.source);
        final scaffold = Scaffold(
          appBar: topBar
              ? null
              : SideAppBar(AppBar(leading: backButton, title: title)),
          body: body,
        );
        return titleTopBarSlot(
          topBar: topBar,
          leading: backButton,
          title: title,
          child: scaffold,
        );
      },
    );
  }
}
