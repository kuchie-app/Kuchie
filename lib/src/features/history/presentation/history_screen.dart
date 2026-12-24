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

import '../../../constants/app_sizes.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/app_utils.dart';
import '../../../utils/misc/readable_error.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../widgets/desktop/desktop_page_frame.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/emoticons.dart';
import '../../../widgets/ios/apple_glass_capability.dart';
import '../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../widgets/ios/apple_page_title.dart';
import '../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../widgets/kuchie_face.dart';
import '../../../widgets/popup_widgets/confirm_action.dart';
import '../../../widgets/scroll_bottom_inset.dart';
import '../../../widgets/search_field.dart';
import '../../../widgets/selection_action_bar.dart';
import '../../../widgets/server_image.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../offline/data/server_reachability.dart';
import '../../quick_open/presentation/unified_search/desktop_search_field.dart';
import '../../quick_open/presentation/unified_search/phone_search_view.dart';
import '../../quick_open/presentation/unified_search/unified_search_results.dart';
import '../../settings/presentation/incognito/incognito_mode.dart';
import '../../settings/presentation/library/widgets/persistent_search_bar/persistent_search_bar.dart';
import '../../sync/presentation/sync_settings_screen.dart';
import '../domain/history_item.dart';
import 'history_controller.dart';
import 'widgets/history_group_widget.dart';
import 'widgets/history_item_tile.dart';
import 'widgets/history_row_menu.dart';

class HistoryScreen extends HookConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Local mode is a home tab with no server behind it.
    final local = ref.watch(localLibraryActiveProvider);
    final history = readingHistoryProvider(local: local);
    final historyGroups = ref.watch(filteredHistoryGroupsProvider);
    final historyState = ref.watch(history);
    final searchQuery = ref.watch(historySearchQueryProvider);
    final desktop = context.usesDesktopShell;
    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final compactGlass = supportsAppleGlass(context);
    final connected = !local && !ref.watch(serverUnreachableProvider);
    final incognito = compactGlass && ref.watch(incognitoModeProvider);
    final persistentBox =
        phone && ref.watch(libraryPersistentSearchBarProvider).ifNull();
    final historyTop = [
      for (final group in historyGroups) ...group.items,
    ].take(3).toList();
    final topBar = showsMergedTopBar(context);
    final search = DesktopSearchField(
      query: searchQuery,
      onChanged: (value) =>
          ref.read(historySearchQueryProvider.notifier).updateQuery(value),
      onNavigate: () =>
          ref.read(historySearchQueryProvider.notifier).clearQuery(),
      // Build synchronously so selectable rows receive the first keyboard indices in visual order.
      leadingBuilder: (selectable) => [
        if (historyTop.isNotEmpty) SearchSectionHeader(l10n.history),
        for (final item in historyTop)
          selectable(
            action: () {
              MangaRoute(mangaId: item.manga.id).push(context);
              ref.read(historySearchQueryProvider.notifier).clearQuery();
            },
            tile: (onTap) => HistoryDropdownRow(item: item, onTap: onTap),
          ),
      ],
      hasLeadingResults: historyTop.isNotEmpty,
      onSubmitLeading: historyTop.isEmpty
          ? null
          : () {
              MangaRoute(mangaId: historyTop.first.manga.id).push(context);
              return true;
            },
    );
    final scheme = context.theme.colorScheme;
    final picking = useState(false);
    // The standard search: the field takes the bar and the list filters
    // under it, as on Browse and a source's page.
    final searching = useState(phone && searchQuery.isNotBlank);
    final phoneSearch = phone && !persistentBox && searching.value;
    void closeSearch() {
      ref.read(historySearchQueryProvider.notifier).clearQuery();
      searching.value = false;
    }

    final picked = useState(const <int>{});
    final shown = [for (final group in historyGroups) ...group.items];
    usePruneSelection(picked, {for (final item in shown) item.id}, context);
    void stopPicking() {
      picking.value = false;
      picked.value = const {};
    }

    Future<void> forget(String title, {DateTime? since}) async {
      if (!await confirmAction(
            context,
            title: title,
            message: localText(
              context,
              'This takes it off your history. Reading progress stays.',
              'Ini menghapusnya dari riwayat. Progres baca tetap ada.',
            ),
            action: l10n.delete,
            destructive: true,
          ) ||
          !context.mounted) {
        return;
      }
      await AppUtils.guard(
        () => forgetHistory(ref, since: since),
        ref.read(toastProvider),
      );
    }

    AppleGlassToolbarMenuItem forgetRow(
      String id,
      String title,
      DateTime? Function() since, {
      String symbol = 'clock',
      IconData icon = FluentIcons.clock_24_regular,
      bool destructive = false,
    }) => AppleGlassToolbarMenuItem(
      id: 'history-$id',
      title: title,
      symbol: symbol,
      fallbackIcon: icon,
      destructive: destructive,
      onSelected: () => unawaited(forget(title, since: since())),
    );

    HistoryItemTile tileOf(HistoryItemDto item) => picking.value
        ? HistoryItemTile(
            item: item,
            selected: picked.value.contains(item.id),
            onTap: () => picked.value = picked.value.contains(item.id)
                ? ({...picked.value}..remove(item.id))
                : {...picked.value, item.id},
          )
        : HistoryItemTile(item: item);
    final today = DateUtils.dateOnly(DateTime.now());
    final trash = AppleGlassToolbarAction(
      id: 'history-trash',
      symbol: 'trash',
      fallbackIcon: FluentIcons.delete_24_regular,
      label: l10n.delete,
      onPressed: null,
      menu: shown.isEmpty
          ? const []
          : [
              AppleGlassToolbarMenuItem(
                id: 'history-select',
                title: l10n.select,
                symbol: 'checkmark.circle',
                fallbackIcon: FluentIcons.checkbox_unchecked_24_regular,
                onSelected: () => picking.value = true,
              ),
              forgetRow(
                'last-hour',
                localText(context, 'Last hour', 'Satu jam terakhir'),
                () => DateTime.now().subtract(const Duration(hours: 1)),
              ),
              forgetRow('today', l10n.today, () => today),
              forgetRow(
                'yesterday',
                localText(
                  context,
                  'Today and yesterday',
                  'Hari ini dan kemarin',
                ),
                () => DateTime(today.year, today.month, today.day - 1),
              ),
              forgetRow(
                'all',
                localText(context, 'All time', 'Semua waktu'),
                () => null,
                symbol: 'trash',
                icon: FluentIcons.delete_24_regular,
                destructive: true,
              ),
            ],
    );
    final actions = <Widget>[
      if (compactGlass)
        AppleGlassToolbarButton(
          id: 'history-incognito',
          symbol: 'eyeglasses',
          label: l10n.incognitoMode,
          color: incognito ? scheme.primary : null,
          fallbackIcon: FluentIcons.incognito_24_regular,
          onPressed: () =>
              ref.read(incognitoModeProvider.notifier).set(!incognito),
        ),
      // Search and delete share one glass capsule.
      AppleGlassToolbar(
        joined: phone && !persistentBox,
        actions: [
          if (phone && !persistentBox)
            AppleGlassToolbarAction(
              id: 'history-search',
              symbol: 'magnifyingglass',
              label: l10n.search,
              fallbackIcon: FluentIcons.search_24_regular,
              onPressed: () => searching.value = true,
            ),
          trash,
        ],
      ),
      if (!compactGlass)
        IconButton(
          onPressed: () => ref.read(history.notifier).refresh(),
          icon: const Icon(FluentIcons.arrow_clockwise_24_regular),
        ),
    ];
    final backButton = local ? null : detailNavigationBackButton(context);
    // The list scrolls on under the bar; a tablet's search field holds the
    // top instead.
    final searchAbove = !desktop && !phone;
    final scaffold = ScrollUnderScaffold(
      appBar: topBar
          ? null
          : AppBar(
              centerTitle: ApplePageTitle.centered(context),
              leading: phoneSearch ? null : backButton,
              automaticallyImplyLeading: !phoneSearch,
              titleSpacing: phoneSearch ? kAppleGlassSearchBarSpacing : null,
              title: phoneSearch
                  ? SearchField(
                      initialText: searchQuery,
                      onChanged: (query) => ref
                          .read(historySearchQueryProvider.notifier)
                          .updateQuery(query ?? ''),
                      onClose: closeSearch,
                      closesOnBack: true,
                    )
                  : desktop
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: search,
                      ),
                    )
                  : ApplePageTitle(
                      l10n.history,
                      onCloud: connected
                          ? () => openSyncSettings(context)
                          : null,
                    ),
              bottom: persistentBox
                  ? const PhoneSearchBoxBottom(
                      origin: PhoneSearchOrigin.history,
                    )
                  : null,
              actions: phoneSearch ? null : actions,
            ),
      body: Builder(
        builder: (context) {
          final underBar = MediaQuery.paddingOf(context).top;
          return PopScope(
            canPop: !picking.value,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) stopPicking();
            },
            child: Stack(
              children: [
                Column(
                  children: [
                    if (searchAbove)
                      Padding(
                        padding: EdgeInsets.fromLTRB(8, 8 + underBar, 8, 8),
                        child: SizedBox(
                          width:
                              context.windowSizeClass >=
                                  WindowSizeClass.expanded
                              ? context.widthScale(scale: .5)
                              : null,
                          child: Padding(
                            padding: KEdgeInsets.h16v4.size,
                            child: SearchField(
                              initialText: searchQuery,
                              onChanged: (query) => ref
                                  .read(historySearchQueryProvider.notifier)
                                  .updateQuery(query ?? ''),
                              onSubmitted: (query) => ref
                                  .read(historySearchQueryProvider.notifier)
                                  .updateQuery(query ?? ''),
                              labelText: l10n.searchHistory,
                              autofocus: false,
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: historyState.when(
                        // A refresh keeps the list in place: it re-reads the
                        // same history, so it never blinks to a loading state.
                        skipLoadingOnReload: true,
                        // Nor to an error while there are rows to show.
                        skipError: true,
                        data: (data) {
                          if (data == null || data.isEmpty) {
                            return const HistoryEmptyState();
                          }

                          if (historyGroups.isEmpty && searchQuery.isNotBlank) {
                            return const HistoryNoSearchResults();
                          }

                          final notifier = ref.read(history.notifier);
                          final rows = <(int, int)>[];
                          if (desktop || compactGlass) {
                            for (var g = 0; g < historyGroups.length; g++) {
                              final group = historyGroups[g];
                              if (group.isEmpty) continue;
                              if (desktop) rows.add((g, -1));
                              for (var i = 0; i < group.items.length; i++) {
                                rows.add((g, i));
                              }
                              if (desktop) rows.add((g, -2));
                            }
                          }
                          final list = RefreshIndicator(
                            edgeOffset: searchAbove ? 0 : underBar,
                            onRefresh: notifier.refresh,
                            child: desktop
                                ? CustomScrollView(
                                    slivers: [
                                      SliverPadding(
                                        padding: const EdgeInsets.all(
                                          8,
                                        ).onDesktopPageLine(context, top: true),
                                        sliver: SliverList.builder(
                                          itemCount: rows.length,
                                          itemBuilder: (context, index) {
                                            final (g, i) = rows[index];
                                            if (i == -2) {
                                              return const SizedBox(height: 16);
                                            }
                                            if (i == -1) {
                                              return HistoryGroupHeader(
                                                group: historyGroups[g],
                                                first: g == 0,
                                              );
                                            }
                                            return tileOf(
                                              historyGroups[g].items[i],
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  )
                                : compactGlass
                                ? ListView.builder(
                                    padding: EdgeInsets.fromLTRB(
                                      8,
                                      8 + (searchAbove ? 0 : underBar),
                                      8,
                                      MediaQuery.paddingOf(context).bottom + 8,
                                    ),
                                    itemCount: rows.length,
                                    itemBuilder: (context, index) {
                                      final (group, item) = rows[index];
                                      return tileOf(
                                        historyGroups[group].items[item],
                                      );
                                    },
                                  )
                                : ListView.builder(
                                    padding: EdgeInsets.fromLTRB(
                                      8,
                                      8 + (searchAbove ? 0 : underBar),
                                      8,
                                      scrollBottomInset(context, extra: 8),
                                    ),
                                    itemCount: historyGroups.length,
                                    itemBuilder: (context, index) =>
                                        HistoryGroupWidget(
                                          group: historyGroups[index],
                                          tileOf: tileOf,
                                        ),
                                  ),
                          );
                          return desktop
                              ? DesktopCentredColumn(child: list)
                              : list;
                        },
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (error, stack) => HistoryErrorState(
                          error: error,
                          onRetry: () => ref.read(history.notifier).refresh(),
                        ),
                      ),
                    ),
                  ],
                ),
                if (picking.value)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SelectionActionBar(
                      leading: [
                        IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).cancelButtonLabel,
                          icon: const Icon(FluentIcons.dismiss_24_regular),
                          onPressed: stopPicking,
                        ),
                        Text(
                          '${picked.value.length}',
                          style: context.textTheme.titleMedium,
                        ),
                      ],
                      actions: [
                        IconButton(
                          tooltip: l10n.selectAll,
                          icon: const Icon(
                            FluentIcons.select_all_on_24_regular,
                          ),
                          onPressed: () => picked.value = {
                            for (final item in shown) item.id,
                          },
                        ),
                        IconButton(
                          tooltip: l10n.delete,
                          icon: const Icon(FluentIcons.delete_24_regular),
                          onPressed: picked.value.isEmpty
                              ? null
                              : () {
                                  final items = [
                                    for (final item in shown)
                                      if (picked.value.contains(item.id)) item,
                                  ];
                                  stopPicking();
                                  unawaited(
                                    AppUtils.guard(
                                      () => forgetHistoryItems(ref, items),
                                      ref.read(toastProvider),
                                    ),
                                  );
                                },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    return topBar
        ? TopBarSlot(
            content: desktopSearchSlotContent(
              leading: backButton,
              search: search,
              actions: actions,
              spacedActionCount: 1,
            ),
            minWidth: searchTopBarSlotMinWidth(
              actions.length,
              backButton != null ? 48.0 : 0.0,
            ),
            child: scaffold,
          )
        : scaffold;
  }
}

/// The caller supplies the selectable wrapper to place history rows first in keyboard order.
class HistoryDropdownRow extends StatelessWidget {
  const HistoryDropdownRow({
    super.key,
    required this.item,
    required this.onTap,
  });

  final HistoryItemDto item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: ServerImage(
          imageUrl: item.manga.displayCoverUrl,
          fallbackImageUrl: item.manga.thumbnailUrl,
          coverVersion: item.manga.coverVersion,
          fallbackCoverVersion: item.manga.thumbnailUrlLastFetched,
          size: const Size(40, 56),
        ),
      ),
      title: Text(
        item.manga.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        item.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.textTheme.bodySmall,
      ),
      onTap: onTap,
    );
  }
}

class HistoryEmptyState extends StatelessWidget {
  const HistoryEmptyState({super.key});

  @override
  Widget build(BuildContext context) =>
      Emoticons(title: context.l10n.noHistoryFound);
}

class HistoryNoSearchResults extends StatelessWidget {
  const HistoryNoSearchResults({super.key});

  @override
  Widget build(BuildContext context) => Emoticons(
    face: KuchieFace.noResults,
    title: context.l10n.noSearchResults,
    subTitle: context.l10n.tryDifferentSearchTerm,
  );
}

class HistoryErrorState extends StatelessWidget {
  const HistoryErrorState({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Emoticons(
    face: KuchieFace.sad,
    title: context.l10n.errorOccurred,
    subTitle: readableError(context, error),
    button: TextButton(onPressed: onRetry, child: Text(context.l10n.retry)),
  );
}
