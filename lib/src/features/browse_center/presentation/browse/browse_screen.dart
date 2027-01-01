// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart' hide useTabController;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_hooks/material_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/navigation.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/count_badge.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/desktop/desktop_view_switch.dart';
import '../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../widgets/ios/apple_glass_segments.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/ios/apple_page_title.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/shell/tab_bar_shrink.dart';
import '../../../../widgets/touch_tab_pager.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../migration/controller/bulk_migration_providers.dart';
import '../../../offline/data/server_reachability.dart';
import '../../../quick_open/presentation/unified_search/desktop_search_field.dart';
import '../../../quick_open/presentation/unified_search/unified_search_providers.dart';
import '../../../settings/presentation/library/widgets/persistent_search_bar/persistent_search_bar.dart';
import '../../../sync/presentation/sync_settings_screen.dart';
import '../extension/controller/extension_controller.dart';
import '../extension/controller/extension_update_badge.dart';
import '../extension/widgets/extension_language_filter_dialog.dart';
import '../extension/widgets/install_extension_file.dart';
import '../source/controller/source_controller.dart' hide SourceLanguageFilter;
import '../source/widgets/source_language_filter.dart';
import 'browse_filter_panel.dart';
import 'browse_reopened.dart';

class BrowseScreen extends HookConsumerWidget {
  const BrowseScreen({
    super.key,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.children,
  });
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabController = useTabController(
      initialLength: 3,
      initialIndex: currentIndex,
      animationDuration: context.reduceMotion
          ? Duration.zero
          : kTabScrollDuration,
      keys: [context.reduceMotion],
    );

    useEffect(() {
      if (currentIndex != tabController.index) {
        tabController.animateTo(currentIndex);
      }
      return null;
    }, [currentIndex]);
    // Opened from another tab: Sources at once, without the swipe there.
    useEffect(() {
      void reopened() {
        if (tabController.index != 0) tabController.index = 0;
      }

      browseReopened.addListener(reopened);
      return () => browseReopened.removeListener(reopened);
    }, [tabController]);

    useEffect(() {
      if (currentIndex != tabController.index) {
        Future.microtask(() => onDestinationSelected(tabController.index));
      }
      return null;
    }, [tabController.index]);
    useListenable(tabController);
    // The bar's buttons change as soon as a swipe passes halfway: the index
    // itself waits until the page has settled.
    final tabIndex = useListenableSelector(
      tabController.animation,
      () => tabController.indexIsChanging
          ? tabController.index
          : tabController.animation!.value.round(),
    );
    // Extensions and Migrate load once Browse has settled, so their first
    // visit shows the list instead of a blank page while it loads.
    final warm = useState(false);
    useEffect(() {
      runAfterAnimations(() {
        if (context.mounted) warm.value = true;
      });
      return null;
    }, const []);
    if (warm.value) {
      ref.listen(extensionProvider, (_, _) {});
      ref.listen(librarySourceGroupsProvider, (_, _) {});
    }

    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final persistentBox =
        phone && ref.watch(libraryPersistentSearchBarProvider).ifNull();

    final topBar = showsMergedTopBar(context);
    final desktop = context.usesDesktopShell;
    final search = _BrowseDesktopSearch(tabIndex: tabIndex);
    // Phones search Browse from the title row: one query filters Sources,
    // Extensions and Migrate alike, and stays while switching tabs.
    final searching = useState(
      phone && (ref.read(sourceSearchQueryProvider)?.isNotEmpty ?? false),
    );
    void setQuery(String? query) {
      final text = query?.isEmpty ?? true ? null : query;
      ref.read(sourceSearchQueryProvider.notifier).update(text);
      ref.read(extensionQueryProvider.notifier).update(text);
      ref.read(migrationSourcePickerQueryProvider.notifier).update(text ?? '');
    }

    void closeSearch() {
      setQuery(null);
      searching.value = false;
    }

    // Typing filters the sources by name; Enter looks for the title in all
    // of them.
    void searchSources(String? text) {
      final title = text?.trim() ?? '';
      if (tabIndex != 0 || title.isEmpty) return;
      openGlobalSearch(context, query: title, everySource: true);
    }

    final phoneSearch = phone && searching.value;
    // One glass capsule on phones and tablets, like the other tabs' pages.
    final actions = <Widget>[
      if (desktop) ...[
        if (tabIndex != 2) BrowseFilterButton(tabIndex: tabIndex),
        if (tabIndex == 1) const InstallExtensionFile(),
      ] else
        AppleGlassToolbar(
          joined: true,
          actions: [
            if (phone && !persistentBox)
              AppleGlassToolbarAction(
                id: 'search-browse',
                symbol: 'magnifyingglass',
                label: context.l10n.search,
                onPressed: () => searching.value = true,
                fallbackIcon: FluentIcons.search_24_regular,
              ),
            if (tabIndex == 1) installExtensionAction(context, ref),
            if (tabIndex == 0)
              AppleGlassToolbarAction(
                id: 'filter-sources',
                symbol: 'line.3.horizontal.decrease',
                label: context.l10n.filterSources,
                onPressed: () => const SourceFilterRoute().push(context),
                fallbackIcon: FluentIcons.filter_24_regular,
              ),
            if (tabIndex != 2)
              AppleGlassToolbarAction(
                id: 'languages',
                symbol: 'translate',
                label: context.l10n.languages,
                onPressed: () => showDialog(
                  context: context,
                  builder: (context) => tabIndex == 0
                      ? const SourceLanguageFilter()
                      : const ExtensionLanguageFilterDialog(),
                  animationStyle: context.motionStyle,
                ),
                fallbackIcon: FluentIcons.translate_24_regular,
              ),
          ],
        ),
    ];
    final materialTabs = TabBar(
      dividerColor: Colors.transparent,
      isScrollable: true,
      controller: tabController,
      tabs: [
        Tab(text: context.l10n.sources),
        const Tab(child: _ExtensionsTabLabel()),
        Tab(text: context.l10n.migrate),
      ],
    );
    final extensionUpdates = phone
        ? ref.watch(extensionUpdateBadgeCountProvider).value ?? 0
        : 0;
    // The tabs make room while a list scrolls on, but stay with a search.
    final tabsAway = phoneSearch ? null : TabBarShrink.of(context);
    final PreferredSizeWidget tabBar = desktop
        ? _BrowseDesktopSwitchBar(
            controller: tabController,
            tabs: [
              context.l10n.sources,
              context.l10n.extensions,
              context.l10n.migrate,
            ],
          )
        : phone
        ? AppleGlassSegments(
            labels: [
              context.l10n.sources,
              context.l10n.extensions,
              context.l10n.migrate,
            ],
            counts: [
              null,
              extensionUpdates > 0 ? extensionUpdates : null,
              null,
            ],
            alertCounts: true,
            selectedIndex: tabController.index,
            onSelected: tabController.animateTo,
            // Follows the pages while they are swiped.
            position: tabController.animation,
            away: tabsAway,
            fallback: materialTabs,
          )
        : materialTabs;
    final floatingTabs =
        !desktop && !topBar && AppleGlassFloatingHeader.enabled(context);
    // A fresh pager each time Browse is opened from another tab: the old one
    // would play its slide back to Sources once Browse shows again, because
    // its animation can't run while Browse is hidden.
    final reopenedCount = useValueListenable(browseReopened);
    final pager = TouchTabPager(
      key: ValueKey(reopenedCount),
      controller: tabController,
      children: children,
    );
    // With the tabs floating, lists scroll on under the bar and the tabs,
    // blurring out by the tabs' bottom.
    final scaffold = ScrollUnderScaffold(
      scrollUnder: floatingTabs,
      header: floatingTabs ? tabBar : null,
      headerAway: tabsAway,
      appBar: topBar
          ? null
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
                  : phoneSearch
                  ? SearchField(
                      initialText: ref.read(sourceSearchQueryProvider),
                      autofocus: true,
                      onChanged: setQuery,
                      onSubmitted: searchSources,
                      onClose: closeSearch,
                      closesOnBack: true,
                    )
                  : ApplePageTitle(
                      context.l10n.browse,
                      onCloud:
                          !ref.watch(localLibraryActiveProvider) &&
                              !ref.watch(serverUnreachableProvider)
                          ? () => openSyncSettings(context)
                          : null,
                    ),
              // While searching, the field and its close button fill the
              // row within the page margins.
              automaticallyImplyActions: !phoneSearch,
              actions: phoneSearch ? null : actions,
              bottom: floatingTabs ? null : tabBar,
            ),
      body: topBar
          ? Column(
              children: [
                tabBar,
                Expanded(child: pager),
              ],
            )
          : floatingTabs
          ? pager
          : pager,
    );
    return topBar
        ? TopBarSlot(
            content: desktopSearchSlotContent(
              search: search,
              actions: actions,
              spacedActionCount: tabIndex != 2 ? 1 : 0,
            ),
            minWidth: searchTopBarSlotMinWidth(actions.length),
            child: scaffold,
          )
        : scaffold;
  }
}

class _ExtensionsTabLabel extends ConsumerWidget {
  const _ExtensionsTabLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(extensionUpdateBadgeCountProvider).value ?? 0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          context.l10n.extensions,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (count > 0) ...[const SizedBox(width: 6), CountBadge(count: count)],
      ],
    );
  }
}

class _BrowseDesktopSwitchBar extends ConsumerWidget
    implements PreferredSizeWidget {
  const _BrowseDesktopSwitchBar({required this.controller, required this.tabs});

  final TabController controller;
  final List<String> tabs;

  @override
  Size get preferredSize => const Size.fromHeight(68);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(extensionUpdateBadgeCountProvider).value ?? 0;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => DesktopViewSwitchBar(
        labels: tabs,
        counts: [0, count, 0],
        selectedIndex: controller.index,
        onChanged: controller.animateTo,
      ),
    );
  }
}

class _BrowseDesktopSearch extends ConsumerWidget {
  const _BrowseDesktopSearch({required this.tabIndex});

  final int tabIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final String query;
    final ValueChanged<String> onChanged;
    final String hint;
    switch (tabIndex) {
      case 1:
        query = ref.watch(extensionQueryProvider) ?? '';
        onChanged = (value) =>
            ref.read(extensionQueryProvider.notifier).update(value);
        hint = l10n.searchExtensionsHint;
      case 2:
        query = ref.watch(migrationSourcePickerQueryProvider);
        onChanged = (value) =>
            ref.read(migrationSourcePickerQueryProvider.notifier).update(value);
        hint = l10n.searchSourcesHint;
      default:
        query = ref.watch(sourceSearchQueryProvider) ?? '';
        onChanged = (value) =>
            ref.read(sourceSearchQueryProvider.notifier).update(value);
        hint = l10n.searchSourcesHint;
    }
    return DesktopSearchField(
      query: query,
      onChanged: onChanged,
      onNavigate: () => onChanged(''),
      // As on phones: from Sources, Enter searches every source.
      onSubmitLeading: tabIndex != 0
          ? null
          : () {
              final title = plainQueryText(query);
              if (title.isEmpty) return false;
              openGlobalSearch(context, query: title, everySource: true);
              return true;
            },
      hintText: hint,
    );
  }
}
