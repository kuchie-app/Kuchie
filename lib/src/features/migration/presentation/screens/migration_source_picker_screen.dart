// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../constants/enum.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/readable_error.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../widgets/ios/apple_glass_popup_button.dart';
import '../../../../widgets/ios/apple_glass_search.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/kuchie_face.dart';
import '../../../../widgets/scroll_bottom_inset.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/server_image.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../browse_center/presentation/source/controller/source_controller.dart';
import '../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../library/presentation/library/widgets/desktop_library_toolbar.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../controller/bulk_migration_providers.dart';
import '../../controller/migration_source_preferences.dart';
import '../../domain/migration_models.dart';
import 'migration_window.dart';

class MigrationSourcePickerScreen extends StatelessWidget {
  const MigrationSourcePickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.migrationPickSourceTitle);
    final scaffold = Scaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: const MigrationSourcePickerBody(),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}

class MigrationSourcePickerBody extends HookConsumerWidget {
  const MigrationSourcePickerBody({
    super.key,
    this.hideInnerSearchOnDesktop = false,
  });

  /// Browse supplies the desktop search box; standalone routes retain their own.
  final bool hideInnerSearchOnDesktop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final groupsAsync = ref.watch(librarySourceGroupsProvider);
    void retry() => ref.invalidate(librarySourceGroupsProvider);
    final sources = ref.watch(searchableSourcesProvider).value ?? const [];
    final iconById = {for (final s in sources) s.id: s.iconUrl};

    final query = ref.watch(migrationSourcePickerQueryProvider);
    final searchController = useTextEditingController(text: query);
    final preferences = (
      sort: ref.watch(migrationSourceSortProvider),
      ascending: ref.watch(migrationSourceAscendingProvider) ?? true,
      obsoleteOnly: ref.watch(migrationSourceObsoleteOnlyProvider) ?? false,
    );
    final setSort = ref.read(migrationSourceSortProvider.notifier).update;
    final setAscending = ref
        .read(migrationSourceAscendingProvider.notifier)
        .update;
    final setObsoleteOnly = ref
        .read(migrationSourceObsoleteOnlyProvider.notifier)
        .update;
    final selectedSource = useState<String?>(null);
    final desktop = context.usesDesktopShell;
    final headerInset = AppleGlassFloatingHeader.insetOf(context);
    String sourceName(String id, String name) =>
        name == id ? l10n.migrationSourceNotInstalled : name;

    return groupsAsync.when(
      // A library reload (a sync, a change) keeps the list it replaces.
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, trace) => ErrorUnlessSyncing(
        error: e,
        trace: trace,
        onRetry: retry,
        child: Emoticons(
          face: KuchieFace.sad,
          title: readableError(context, e),
          button: TextButton(onPressed: retry, child: Text(l10n.retry)),
        ),
      ),
      data: (all) {
        final q = query.trim().toLowerCase();
        final noObsoleteSources =
            preferences.obsoleteOnly && !all.any((g) => g.isObsolete);
        var groups = [
          for (final g in all)
            if ((!preferences.obsoleteOnly || g.isObsolete) &&
                (q.isEmpty ||
                    sourceName(
                      g.sourceId,
                      g.displayName,
                    ).toLowerCase().contains(q)))
              g,
        ];
        groups = [...groups]
          ..sort((a, b) {
            final c = preferences.sort == MigrationSourceSort.alphabetical
                ? sourceName(a.sourceId, a.displayName).toLowerCase().compareTo(
                    sourceName(b.sourceId, b.displayName).toLowerCase(),
                  )
                : a.count.compareTo(b.count);
            return preferences.ascending ? c : -c;
          });
        if (all.isEmpty) {
          return Emoticons(title: l10n.migrationNoLibrarySources);
        }
        final selected =
            groups
                .where((g) => g.sourceId == selectedSource.value)
                .firstOrNull ??
            groups.firstOrNull;
        final controls = <Widget>[
          if (desktop)
            Padding(
              padding: const EdgeInsets.all(12).onDesktopPageLine(context),
              child: Row(
                children: [
                  Expanded(
                    child: DesktopToolbarBox(
                      child: AppleGlassPopupButton<MigrationSourceSort>(
                        tooltip: l10n.migrationSortMode,
                        initialValue: preferences.sort,
                        onSelected: setSort,
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: MigrationSourceSort.alphabetical,
                            child: Text(l10n.mangaSortAlphabetical),
                          ),
                          PopupMenuItem(
                            value: MigrationSourceSort.total,
                            child: Text(l10n.migrationSortCount),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  preferences.sort ==
                                          MigrationSourceSort.alphabetical
                                      ? l10n.mangaSortAlphabetical
                                      : l10n.migrationSortCount,
                                ),
                              ),
                              const Icon(
                                FluentIcons.chevron_down_24_regular,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.migrationSortDirection,
                    icon: Icon(
                      preferences.ascending
                          ? FluentIcons.arrow_sort_up_24_regular
                          : FluentIcons.arrow_sort_down_24_regular,
                    ),
                    onPressed: () => setAscending(!preferences.ascending),
                  ),
                  IconButton(
                    tooltip: l10n.migrationFilterObsolete,
                    isSelected: preferences.obsoleteOnly,
                    color: preferences.obsoleteOnly
                        ? context.colorScheme.error
                        : null,
                    icon: const Icon(FluentIcons.warning_24_regular),
                    onPressed: () => setObsoleteOnly(!preferences.obsoleteOnly),
                  ),
                ],
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: l10n.migrationFilterObsolete,
                  icon: const Icon(FluentIcons.warning_24_regular),
                  color: preferences.obsoleteOnly
                      ? context.colorScheme.error
                      : null,
                  onPressed: () => setObsoleteOnly(!preferences.obsoleteOnly),
                ),
                IconButton(
                  tooltip: l10n.migrationSortMode,
                  icon: Icon(
                    preferences.sort == MigrationSourceSort.alphabetical
                        ? FluentIcons.text_sort_ascending_24_regular
                        : FluentIcons.number_symbol_24_regular,
                  ),
                  onPressed: () => setSort(
                    preferences.sort == MigrationSourceSort.alphabetical
                        ? MigrationSourceSort.total
                        : MigrationSourceSort.alphabetical,
                  ),
                ),
                IconButton(
                  tooltip: l10n.migrationSortDirection,
                  icon: Icon(
                    preferences.ascending
                        ? FluentIcons.arrow_sort_up_24_regular
                        : FluentIcons.arrow_sort_down_24_regular,
                  ),
                  onPressed: () => setAscending(!preferences.ascending),
                ),
              ],
            ),
          // In Browse, desktop and phones search from the page's top bar.
          if (!hideInnerSearchOnDesktop ||
              (!context.usesDesktopShell &&
                  context.windowSizeClass != WindowSizeClass.compact))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SearchField(
                autofocus: false,
                controller: searchController,
                hintText: l10n.migrationSearchForSource,
                onChanged: (v) => ref
                    .read(migrationSourcePickerQueryProvider.notifier)
                    .update(v ?? ''),
                onClose: () => ref
                    .read(migrationSourcePickerQueryProvider.notifier)
                    .update(''),
              ),
            ),
        ];
        final empty = Emoticons(
          face: noObsoleteSources ? KuchieFace.empty : KuchieFace.noResults,
          title: noObsoleteSources
              ? l10n.migrationNoObsoleteSources
              : l10n.noSearchResults,
          button: TextButton(
            onPressed: () {
              if (noObsoleteSources) {
                setObsoleteOnly(false);
              } else {
                searchController.clear();
                ref
                    .read(migrationSourcePickerQueryProvider.notifier)
                    .update('');
              }
            },
            child: Text(
              noObsoleteSources
                  ? l10n.migrationShowAllSources
                  : l10n.migrationClearSearch,
            ),
          ),
        );
        Widget row(BuildContext context, int i) {
          final g = groups[i];
          return ListTile(
            contentPadding: const EdgeInsetsDirectional.only(
              start: 16,
              end: 24,
            ).onDesktopPageLine(context),
            selected: desktop && selected?.sourceId == g.sourceId,
            selectedTileColor: context.colorScheme.primaryContainer,
            leading: ClipRRect(
              borderRadius: KBorderRadius.r8.radius,
              child: ServerImage(
                imageUrl: iconById[g.sourceId] ?? '',
                size: const Size.square(40),
              ),
            ),
            title: Text(sourceName(g.sourceId, g.displayName)),
            subtitle: g.isObsolete
                ? Text(
                    g.displayName == g.sourceId
                        ? '${l10n.migrationObsoleteSource} · ${g.sourceId}'
                        : l10n.migrationObsoleteSource,
                    style: TextStyle(color: context.theme.colorScheme.error),
                  )
                : null,
            trailing: _CountBadge(g.count),
            onTap: desktop
                ? () => selectedSource.value = g.sourceId
                : () => MigrationSourceMangaRoute(
                    $extra: MigrationSourceMangaData(
                      sourceId: g.sourceId,
                      sourceName: sourceName(g.sourceId, g.displayName),
                    ),
                  ).push(context),
          );
        }

        if (headerInset > 0) {
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: headerInset)),
              for (final control in controls)
                SliverToBoxAdapter(child: control),
              if (groups.isEmpty)
                // Emoticons sizes with a LayoutBuilder, which cannot report intrinsics.
                SliverFillRemaining(child: empty)
              else
                SliverList.builder(itemCount: groups.length, itemBuilder: row),
              const SliverBottomInset(),
            ],
          );
        }
        final sourceList = Column(
          children: [
            ...controls,
            Expanded(
              child: groups.isEmpty
                  ? empty
                  : ListView.builder(
                      itemCount: groups.length,
                      itemBuilder: row,
                    ),
            ),
          ],
        );
        if (!desktop) return sourceList;
        return Row(
          children: [
            SizedBox(width: 340, child: sourceList),
            const VerticalDivider(width: 1),
            Expanded(
              child: selected == null
                  ? const SizedBox.shrink()
                  : _DesktopSourceSeries(
                      key: ValueKey(selected.sourceId),
                      sourceId: selected.sourceId,
                      sourceName: sourceName(
                        selected.sourceId,
                        selected.displayName,
                      ),
                      iconUrl: iconById[selected.sourceId] ?? '',
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge(this.count);
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

List<MangaDto> sourceMangasByTitle(
  Iterable<MangaDto>? library,
  String sourceId,
) {
  final mangas = <MangaDto>[
    for (final m in library ?? const <MangaDto>[])
      if (m.sourceId == sourceId) m,
  ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return mangas;
}

List<MangaDto> filterMangasByTitle(List<MangaDto> mangas, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return mangas;
  return <MangaDto>[
    for (final m in mangas)
      if (m.title.toLowerCase().contains(q)) m,
  ];
}

Set<int> toggledSelection(Set<int> selection, int id) {
  final next = {...selection};
  next.contains(id) ? next.remove(id) : next.add(id);
  return next;
}

class MigrationSourceMangaScreen extends HookConsumerWidget {
  const MigrationSourceMangaScreen({super.key, required this.data});

  final MigrationSourceMangaData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final library = ref.watch(libraryMangaListProvider);
    final libraryMangas = library.value;
    final mangas = useMemoized(
      () => sourceMangasByTitle(libraryMangas, data.sourceId),
      [libraryMangas, data.sourceId],
    );
    final selection = useState<Set<int>>({});
    final selecting = selection.value.isNotEmpty;
    final searching = useState(false);
    final query = useState('');
    final searchController = useTextEditingController();
    final q = query.value.trim().toLowerCase();
    final visible = useMemoized(
      () => filterMangasByTitle(mangas, query.value),
      [mangas, query.value],
    );

    void toggle(int id) =>
        selection.value = toggledSelection(selection.value, id);
    void closeSelectionMode() => selection.value = const {};
    void startSearch() => searching.value = true;
    void selectAll() => selection.value = {for (final m in visible) m.id};
    void invertSelection() => selection.value = {
      for (final m in visible)
        if (!selection.value.contains(m.id)) m.id,
    };

    final topBar = showsMergedTopBar(context);
    final glass = supportsAppleGlass(context);
    final backButton = detailNavigationBackButton(context);
    final closeSelection = IconButton(
      tooltip: l10n.close,
      icon: const Icon(FluentIcons.dismiss_24_regular),
      onPressed: closeSelectionMode,
    );
    final pageTitle = Text(
      selecting ? l10n.numSelected(selection.value.length) : data.sourceName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final search = searching.value
        ? SearchField(
            controller: searchController,
            hintText: l10n.search,
            onChanged: (v) => query.value = v ?? '',
            onClose: () {
              query.value = '';
              searching.value = false;
            },
            closesOnBack: true,
          )
        : null;
    final title = search ?? pageTitle;
    final actions = <Widget>[
      if (!searching.value)
        IconButton(
          tooltip: l10n.search,
          icon: const Icon(FluentIcons.search_24_regular),
          onPressed: startSearch,
        ),
      IconButton(
        tooltip: l10n.migrationSelectAllSources,
        icon: const Icon(FluentIcons.select_all_on_24_regular),
        onPressed: selectAll,
      ),
      if (selecting)
        IconButton(
          tooltip: l10n.migrationInvertSelection,
          icon: const Icon(FluentIcons.arrow_swap_24_regular),
          onPressed: invertSelection,
        ),
    ];
    final glassActions = [
      if (!searching.value)
        AppleGlassToolbarAction(
          id: 'migration-search-titles',
          symbol: 'magnifyingglass',
          label: l10n.search,
          fallbackIcon: FluentIcons.search_24_regular,
          onPressed: startSearch,
        ),
      AppleGlassToolbarAction(
        id: 'migration-select-all-titles',
        symbol: 'checkmark.square',
        label: l10n.migrationSelectAllSources,
        fallbackIcon: FluentIcons.select_all_on_24_regular,
        onPressed: selectAll,
      ),
      if (selecting)
        AppleGlassToolbarAction(
          id: 'migration-invert-titles',
          symbol: 'arrow.left.arrow.right',
          label: l10n.migrationInvertSelection,
          fallbackIcon: FluentIcons.arrow_swap_24_regular,
          onPressed: invertSelection,
        ),
    ];
    final scaffold = Scaffold(
      appBar: topBar
          ? null
          : glass
          ? AppBar(
              leading: selecting
                  ? AppleGlassToolbarButton(
                      id: 'migration-clear-title-selection',
                      symbol: 'xmark',
                      label: l10n.close,
                      fallback: closeSelection,
                      onPressed: closeSelectionMode,
                    )
                  : backButton,
              title: pageTitle,
              actions: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: AppleGlassToolbar(joined: true, actions: glassActions),
                ),
              ],
              bottom: search == null
                  ? null
                  : PreferredSize(
                      preferredSize: Size.fromHeight(
                        MediaQuery.textScalerOf(
                              context,
                            ).scale(17).clamp(17.0, 64.0) +
                            AppleGlassSearchControl.height -
                            17 +
                            8,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
                        child: search,
                      ),
                    ),
            )
          : AppBar(
              leading: selecting ? closeSelection : backButton,
              title: title,
              actions: actions,
            ),
      body: library.isLoading
          ? const Center(child: CircularProgressIndicator())
          : visible.isEmpty && q.isNotEmpty
          ? Emoticons(face: KuchieFace.noResults, title: l10n.noSearchResults)
          : ListView.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) {
                final m = visible[i];
                final checked = selection.value.contains(m.id);
                return ListTile(
                  selected: checked,
                  leading: ClipRRect(
                    borderRadius: KBorderRadius.r8.radius,
                    child: ServerImage(
                      imageUrl: m.displayCoverUrl,
                      fallbackImageUrl: m.thumbnailUrl,
                      coverVersion: m.coverVersion,
                      fallbackCoverVersion: m.thumbnailUrlLastFetched,
                      size: const Size.square(40),
                    ),
                  ),
                  title: Text(
                    m.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: checked
                      ? const Icon(FluentIcons.checkmark_circle_24_filled)
                      : null,
                  onTap: () {
                    if (selecting) {
                      toggle(m.id);
                    } else {
                      startMigration(context, mangaIds: [m.id]);
                    }
                  },
                  onLongPress: () => toggle(m.id),
                );
              },
            ),
      bottomNavigationBar: selecting
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: () => startMigration(
                    context,
                    mangaIds: selection.value.toList(),
                  ),
                  icon: const Icon(FluentIcons.arrow_swap_24_regular),
                  label: Text(
                    glass
                        ? l10n.migrateSeriesCount(selection.value.length)
                        : l10n.migrate,
                  ),
                ),
              ),
            )
          : null,
    );
    if (!topBar) return scaffold;
    if (selecting) {
      return TopBarSlot(
        slotKey: 'selection',
        content: DesktopTitleSlot(
          leading: closeSelection,
          title: title,
          actions: actions,
        ),
        minWidth: titleTopBarSlotMinWidth(actions.length),
        child: scaffold,
      );
    }
    return titleTopBarSlot(
      topBar: topBar,
      leading: backButton,
      title: title,
      actions: actions,
      child: scaffold,
    );
  }
}

class _DesktopSourceSeries extends HookConsumerWidget {
  const _DesktopSourceSeries({
    super.key,
    required this.sourceId,
    required this.sourceName,
    required this.iconUrl,
  });

  final String sourceId;
  final String sourceName;
  final String iconUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryMangaListProvider);
    final mangas = sourceMangasByTitle(library.value, sourceId);
    final selection = useState<Set<int>>({});
    final searchController = useTextEditingController();
    final query = useState('');
    final q = query.value.trim().toLowerCase();
    final visible = filterMangasByTitle(mangas, query.value);
    final selectedIds = <int>[
      for (final m in mangas)
        if (selection.value.contains(m.id)) m.id,
    ];
    void toggle(int id) =>
        selection.value = toggledSelection(selection.value, id);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ServerImage(imageUrl: iconUrl, size: const Size.square(32)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sourceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                context.l10n.migrationSeriesCount(visible.length),
                style: context.textTheme.bodySmall,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SearchField(
                  autofocus: false,
                  controller: searchController,
                  hintText: context.l10n.search,
                  onChanged: (v) => query.value = v ?? '',
                  onClose: () => query.value = '',
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () =>
                    selection.value = {for (final m in visible) m.id},
                child: Text(context.l10n.migrationSelectAllSources),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: selectedIds.isEmpty
                    ? null
                    : () async {
                        await startMigration(context, mangaIds: selectedIds);
                        if (!context.mounted) return;
                        selection.value = {};
                      },
                child: Text(
                  context.l10n.migrateSeriesCount(selectedIds.length),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: visible.isEmpty && q.isNotEmpty
              ? Center(child: Text(context.l10n.noSearchResults))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: (visible.length / 2).ceil(),
                  itemBuilder: (context, row) => Row(
                    children: [
                      for (var column = 0; column < 2; column++)
                        Expanded(
                          child: row * 2 + column >= visible.length
                              ? const SizedBox.shrink()
                              : Builder(
                                  builder: (context) {
                                    final m = visible[row * 2 + column];
                                    final checked = selection.value.contains(
                                      m.id,
                                    );
                                    return Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Material(
                                        color: checked
                                            ? context
                                                  .colorScheme
                                                  .primaryContainer
                                            : context.colorScheme.surface,
                                        borderRadius: KBorderRadius.r8.radius,
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () => toggle(m.id),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 8,
                                              horizontal: 4,
                                            ),
                                            child: Row(
                                              children: [
                                                Checkbox(
                                                  value: checked,
                                                  onChanged: (_) =>
                                                      toggle(m.id),
                                                ),
                                                ClipRRect(
                                                  borderRadius:
                                                      KBorderRadius.r8.radius,
                                                  child: ServerImage(
                                                    imageUrl: m.displayCoverUrl,
                                                    fallbackImageUrl:
                                                        m.thumbnailUrl,
                                                    coverVersion:
                                                        m.coverVersion,
                                                    fallbackCoverVersion: m
                                                        .thumbnailUrlLastFetched,
                                                    size: const Size(40, 56),
                                                    fit: BoxFit.cover,
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        m.title,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      Text(
                                                        context.l10n
                                                            .noOfChapters(
                                                              m
                                                                  .chapters
                                                                  .totalCount,
                                                            ),
                                                        style: context
                                                            .textTheme
                                                            .bodySmall,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
