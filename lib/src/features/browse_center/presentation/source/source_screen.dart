// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/shown_names.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/fast_scroller.dart';
import '../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../widgets/scroll_bottom_inset.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/sliver_jump_list.dart';
import '../../../quick_open/presentation/unified_search/phone_search_view.dart';
import '../../../settings/presentation/library/widgets/persistent_search_bar/persistent_search_bar.dart';
import '../../../sync/controller/sync_settling.dart';
import '../browse/browse_no_search_results.dart';
import '../browse/browse_reopened.dart';
import '../browse/browse_section_grid.dart';
import 'controller/source_controller.dart';
import 'widgets/pinned_sources_order.dart';
import 'widgets/source_card.dart';
import 'widgets/source_list_tile.dart';

class SourceScreen extends HookConsumerWidget {
  const SourceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reopened = useValueListenable(browseReopened);
    final sourceMapData = ref.watch(sourceMapFilteredAndQueriedProvider);
    final query = ref.watch(sourceSearchQueryProvider);
    final allPinned = ref.watch(pinnedSourcesProvider);
    final pinned = query.isBlank
        ? allPinned
        : allPinned.where((s) => s.name.query(query)).toList();

    // A search may show only some of them, and one alone has no order.
    final canReorder = query.isBlank && allPinned.length > 1;
    // Ends with a search too, and when Browse is opened from another tab.
    final ordering = useMemoized(() => ValueNotifier(false), [
      canReorder,
      reopened,
    ]);
    final inOrder = useValueListenable(ordering);
    final reorder = canReorder && !inOrder
        ? ReorderPinnedButton(onPressed: () => ordering.value = true)
        : null;
    final done = inOrder
        ? ReorderDoneButton(onPressed: () => ordering.value = false)
        : null;

    final sourceMap = {...?sourceMapData.value};
    final localSource = sourceMap.remove("localsourcelang");
    final lastUsed = sourceMap.remove("lastUsed");
    final allSource = sourceMap.remove("all");
    final headerInset = AppleGlassFloatingHeader.insetOf(context);

    refresh() => ref.refresh(sourceListProvider.future);
    useEffect(() {
      // Effect bodies run during build; invalidating a provider there throws.
      if (sourceMapData.isNotLoading) {
        // The refetch and its rebuild wait for the page to settle.
        runAfterAnimations(() {
          if (context.mounted) refresh();
        });
      }
      return;
    }, []);

    useEffect(() {
      // During a sync the page loads on and asks again by itself.
      if (!ref.read(syncSettlingProvider)) {
        sourceMapData.showToastOnError(
          ref.read(toastProvider),
          withMicrotask: true,
        );
      }
      return;
    }, [sourceMapData.value]);

    final body = sourceMapData.showUiWhenData(context, (data) {
      final hasVisible =
          pinned.isNotEmpty ||
          localSource.isNotBlank ||
          lastUsed.isNotBlank ||
          allSource.isNotBlank ||
          sourceMap.values.any((list) => list.isNotBlank);
      if (!hasVisible) {
        if (query.isNotBlank) return const BrowseNoSearchResults();
        // Sources come from extensions, so a new install leads there.
        return EmptyUnlessFilling.extensions(
          child: Emoticons(
            title: context.l10n.noSourcesFound,
            button: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonal(
                  onPressed: () => const BrowseExtensionRoute().go(context),
                  child: Text(context.l10n.extensions),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: refresh,
                  child: Text(context.l10n.refresh),
                ),
              ],
            ),
          ),
        );
      }
      if (context.usesDesktopShell) {
        return RefreshIndicator(
          onRefresh: refresh,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: CustomScrollView(
              slivers: [
                if (lastUsed.isNotBlank) ...[
                  SliverToBoxAdapter(
                    child: BrowseSectionHeading(
                      title: browseGroupName(context.l10n, "lastUsed"),
                      topPadding: 16,
                    ),
                  ),
                  BrowseCardGrid.source(
                    itemCount: lastUsed!.length,
                    itemBuilder: (context, index) =>
                        SourceCard(source: lastUsed[index]),
                  ),
                ],
                if (pinned.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: BrowseSectionHeading(
                      title: browseGroupName(context.l10n, "pinned"),
                      topPadding: lastUsed.isBlank ? 16 : 24,
                      beside: reorder,
                      trailing: done,
                    ),
                  ),
                  if (inOrder)
                    PinnedSourcesOrder(sources: pinned)
                  else
                    BrowseCardGrid.source(
                      itemCount: pinned.length,
                      itemBuilder: (context, index) =>
                          SourceCard(source: pinned[index]),
                    ),
                ],
                if (allSource.isNotBlank) ...[
                  SliverToBoxAdapter(
                    child: BrowseSectionHeading(
                      title: browseGroupName(context.l10n, "all"),
                      topPadding: pinned.isEmpty && lastUsed.isBlank ? 16 : 24,
                    ),
                  ),
                  BrowseCardGrid.source(
                    itemCount: allSource!.length,
                    itemBuilder: (context, index) =>
                        SourceCard(source: allSource[index]),
                  ),
                ],
                for (final k in sourceMap.keys) ...[
                  if (sourceMap[k].isNotBlank) ...[
                    SliverToBoxAdapter(
                      child: BrowseSectionHeading(
                        title: browseGroupName(context.l10n, k),
                        topPadding: 24,
                      ),
                    ),
                    BrowseCardGrid.source(
                      itemCount: sourceMap[k]!.length,
                      itemBuilder: (context, index) =>
                          SourceCard(source: sourceMap[k]![index]),
                    ),
                  ],
                ],
                if (localSource.isNotBlank) ...[
                  SliverToBoxAdapter(
                    child: BrowseSectionHeading(
                      title: browseGroupName(context.l10n, "localsourcelang"),
                      topPadding: 24,
                    ),
                  ),
                  BrowseCardGrid.source(
                    itemCount: localSource!.length,
                    itemBuilder: (context, index) =>
                        SourceCard(source: localSource[index]),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return RefreshIndicator(
        onRefresh: refresh,
        edgeOffset: headerInset,
        child: FastScroller(
          top: headerInset > 0 ? headerInset : null,
          child: CustomScrollView(
            slivers: [
              if (headerInset > 0)
                SliverToBoxAdapter(child: SizedBox(height: headerInset)),
              if (lastUsed.isNotBlank) ...[
                SliverToBoxAdapter(
                  child: ListTile(
                    title: Text(browseGroupName(context.l10n, "lastUsed")),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SourceListTile(source: lastUsed!.first),
                ),
              ],
              if (pinned.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: ListTile(
                    // As high as the other headings, buttons and all.
                    minVerticalPadding: canReorder ? 0 : null,
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(browseGroupName(context.l10n, "pinned")),
                        ),
                        ?reorder,
                      ],
                    ),
                    trailing: done,
                  ),
                ),
                if (inOrder)
                  PinnedSourcesOrder(sources: pinned)
                else
                  SliverJumpList.builder(
                    itemCount: pinned.length,
                    itemBuilder: (context, index) =>
                        SourceListTile(source: pinned[index]),
                  ),
              ],
              if (allSource.isNotBlank) ...[
                SliverToBoxAdapter(
                  child: ListTile(
                    title: Text(browseGroupName(context.l10n, "all")),
                  ),
                ),
                SliverJumpList.builder(
                  itemCount: allSource!.length,
                  itemBuilder: (context, index) =>
                      SourceListTile(source: allSource[index]),
                ),
              ],
              for (final k in sourceMap.keys) ...[
                if (sourceMap[k].isNotBlank) ...[
                  SliverToBoxAdapter(
                    child: ListTile(
                      title: Text(browseGroupName(context.l10n, k)),
                    ),
                  ),
                  SliverJumpList.builder(
                    itemCount: sourceMap[k]!.length,
                    itemBuilder: (context, index) =>
                        SourceListTile(source: sourceMap[k]![index]),
                  ),
                ],
              ],
              if (localSource.isNotBlank) ...[
                SliverToBoxAdapter(
                  child: ListTile(
                    title: Text(
                      browseGroupName(context.l10n, "localsourcelang"),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SourceListTile(source: localSource!.first),
                ),
              ],
              const SliverBottomInset(),
            ],
          ),
        ),
      );
    }, refresh: refresh);

    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final persistentBox =
        phone && ref.watch(libraryPersistentSearchBarProvider).ifNull();
    return Column(
      children: [
        if (persistentBox)
          const PhoneSearchEntry(origin: PhoneSearchOrigin.sources, box: true),
        // A new list each time Browse is opened from another tab, so it
        // starts at the top.
        Expanded(
          child: KeyedSubtree(key: ValueKey(reopened), child: body),
        ),
      ],
    );
  }
}
