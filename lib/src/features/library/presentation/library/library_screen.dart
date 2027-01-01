// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../constants/enum.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/count_badge.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../widgets/ios/apple_glass_segments.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/ios/apple_page_title.dart';
import '../../../../widgets/ios/scroll_edge_blur.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/ios/side_bar.dart';
import '../../../../widgets/kuchie_character_motion.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/shell/tab_bar_shrink.dart';
import '../../../../widgets/shell/top_tabs.dart';
import '../../../../widgets/shell/update_banner_state.dart';
import '../../../../widgets/touch_tab_pager.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../manga_book/data/updates/updates_repository.dart';
import '../../../manga_book/widgets/update_status_popup_menu.dart';
import '../../../offline/data/server_reachability.dart';
import '../../../offline/presentation/offline_server_mismatch_banner.dart';
import '../../../offline/presentation/offline_view_loading.dart';
import '../../../offline/presentation/server_unreachable_banner.dart';
import '../../../quick_open/presentation/unified_search/phone_search_view.dart';
import '../../../quick_open/presentation/unified_search/search_tips.dart';
import '../../../settings/presentation/library/widgets/persistent_search_bar/persistent_search_bar.dart';
import '../../../settings/presentation/syncyomi/syncyomi_sync.dart';
import '../../../sync/controller/server_mode.dart';
import '../../../sync/presentation/sync_settings_screen.dart';
import '../../../sync/presentation/sync_status_icon.dart';
import '../../domain/category/category_model.dart';
import '../../domain/library_group.dart';
import '../category/controller/edit_category_controller.dart';
import 'category_manga_list.dart';
import 'controller/category_library_options.dart';
import 'controller/library_controller.dart';
import 'controller/library_grouping.dart';
import 'controller/library_manga_list.dart';
import 'library_navigation.dart';
import 'widgets/category_tab_strip.dart';
import 'widgets/desktop_library_toolbar.dart';
import 'widgets/library_manga_grid_view.dart';
import 'widgets/library_manga_organizer.dart';
import 'widgets/library_random_entry.dart';
import 'widgets/library_sections_view.dart';

/// Whether the phone library's title bar is see-through, with covers
/// scrolling on behind it as in Local mode.
bool _seeThroughLibraryBar(BuildContext context) =>
    !context.usesDesktopShell &&
    !showsMergedTopBar(context) &&
    context.windowSizeClass == WindowSizeClass.compact &&
    AppleGlassFloatingHeader.enabled(context);

/// The sync status, as a button at the start of the bar, while the tabs take
/// the title's place.
Widget? _leadingSyncStatus(BuildContext context, {bool searching = false}) =>
    !searching && TopTabsScope.maybeOf(context) != null
    ? SyncStatusIcon(toolbar: true, onPressed: () => openSyncSettings(context))
    : null;

/// The bar while there is nothing to search or filter.
PreferredSizeWidget _plainLibraryBar(BuildContext context) => SideAppBar(
  AppBar(
    centerTitle: ApplePageTitle.centered(context),
    leading: _leadingSyncStatus(context),
    title: const _LibraryTitle(),
  ),
);

/// Keeps the mismatch banner inside the body; [grouped] chooses the provider Retry refreshes.
/// [header] stays fixed below banners.
Widget _libraryBody(
  WidgetRef ref,
  Widget body, {
  bool grouped = false,
  Widget? header,
  bool seeThrough = false,
}) {
  final context = ref.context;
  final floatingHeader =
      header is _LibraryTabBar &&
          supportsAppleGlass(context) &&
          MediaQuery.textScalerOf(context).scale(14) <= 18
      ? header
      : null;
  // Local mode has no server to report on.
  final banners = ref.watch(localLibraryActiveProvider)
      ? const <Widget>[]
      : [
          ServerUnreachableBanner(
            onRetry: () => ref.invalidate(
              grouped ? libraryGroupedTabsProvider : categoryControllerProvider,
            ),
          ),
          const OfflineServerMismatchBanner(),
        ];
  // A search offers every source too, below the category tabs.
  const link = _LibraryGlobalSearchLink();
  if (seeThrough) {
    final shown = floatingHeader ?? header;
    return _SeeThroughLibraryBody(
      banners: banners,
      header: shown == null
          ? link
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [shown, link],
            ),
      body: body,
    );
  }
  return Column(
    children: [
      ...banners,
      if (floatingHeader == null) ?header,
      link,
      Expanded(
        child: floatingHeader != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  LibraryCoverInset(child: body),
                  Positioned(top: 0, left: 0, right: 0, child: floatingHeader),
                ],
              )
            : body,
      ),
    ],
  );
}

/// "Search for … globally" while the Library is searched: every source,
/// as the Browse search does.
class _LibraryGlobalSearchLink extends ConsumerWidget {
  const _LibraryGlobalSearchLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(libraryQueryProvider)?.trim() ?? '';
    if (query.isEmpty) return const SizedBox.shrink();
    return Center(
      child: TextButton(
        // A slim line between the tabs and the covers.
        style: TextButton.styleFrom(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        onPressed: () => GlobalSearchRoute(query: query).push(context),
        child: Text(
          context.l10n.librarySearchGlobally(query),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// Phones search the Library in place: the title row becomes the field and
/// its close button, then filter, within the page margins; the menu steps
/// aside so the field has the room.
Widget _phoneLibrarySearchField(
  WidgetRef ref, {
  required bool autofocus,
  required VoidCallback onClose,
}) => Row(
  children: [
    Expanded(
      child: SearchField(
        initialText: ref.read(libraryQueryProvider),
        autofocus: autofocus,
        onChanged: (val) => ref.read(libraryQueryProvider.notifier).update(val),
        onClose: onClose,
        closesOnBack: true,
      ),
    ),
    const SizedBox(width: kAppleGlassButtonGap),
    _organizerButton(),
  ],
);

/// Opens the in-place search on phones.
Widget _phoneLibrarySearchButton(VoidCallback onPressed) => Builder(
  builder: (context) => AppleGlassToolbarButton(
    id: 'search',
    symbol: 'magnifyingglass',
    label: context.l10n.search,
    fallbackIcon: FluentIcons.search_24_regular,
    onPressed: onPressed,
  ),
);

List<LibrarySection> _categorySections(List<CategoryDto> categories) => [
  for (final c in categories)
    (id: c.id.getValueOnNullOrNegative(), name: c.name),
];

List<LibrarySection> _groupSections(List<GroupedTab> tabs) => [
  for (final t in tabs) (id: t.id, name: t.name),
];

bool _useTabs(LibraryGroupStyle style, bool showAllCategories) =>
    style == LibraryGroupStyle.tabs || !showAllCategories;

Widget _organizerButton() => Builder(
  builder: (context) =>
      LibraryOrganizerButton(onPressed: () => _openLibraryOrganizer(context)),
);

Widget _libraryPageLayout(Widget? tabStrip, Widget child) =>
    DesktopPageLayoutScope(
      layout: tabStrip == null
          ? DesktopPageLayout.standard
          : DesktopPageLayout.header,
      child: child,
    );

bool _showTabBar(LibraryGroupStyle style, bool categoryTabsOn) =>
    style == LibraryGroupStyle.tabs && categoryTabsOn;

bool _showInlineHeaders(LibraryGroupStyle style, bool showAllCategories) =>
    style == LibraryGroupStyle.headers && !showAllCategories;

/// [key] lives as long as the screen: a phone that folds changes what is
/// around the lists, and they keep their place through it.
Widget _groupedBody({
  required GlobalKey key,
  required bool useTabs,
  required List<LibrarySection> sections,
  required bool byCategory,
  required bool showCounts,
  required List<Widget> Function() tabViews,
}) => Builder(
  key: key,
  builder: (context) => Padding(
    padding: context.usesDesktopShell ? EdgeInsets.zero : KEdgeInsets.h8.size,
    child: useTabs
        ? Builder(
            builder: (context) {
              final desktop = context.usesDesktopShell;
              // On a phone tabs share the ambient controller; scrollbars would
              // attach to multiple positions.
              return ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: desktop),
                child: TouchTabPager(
                  children: [
                    for (final tab in tabViews())
                      _TabScrollHost(
                        key: tab.key,
                        ownController: desktop,
                        child: tab,
                      ),
                  ],
                ),
              );
            },
          )
        : LibrarySectionsView(
            sections: sections,
            byCategory: byCategory,
            showCounts: showCounts,
          ),
  ),
);

/// Gives each desktop tab its own controller so the scrollbar attaches to only one position.
class _TabScrollHost extends HookWidget {
  const _TabScrollHost({
    super.key,
    required this.ownController,
    required this.child,
  });

  final bool ownController;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final own = useScrollController();
    final controller = ownController
        ? own
        : PrimaryScrollController.maybeOf(context);
    // The same widget either way, so the list below lives on.
    return controller == null
        ? PrimaryScrollController.none(child: child)
        : PrimaryScrollController(controller: controller, child: child);
  }
}

/// Which category tab is open, and which list belongs to each. The server and
/// this iPhone number the same categories differently, so names count too.
class _CategoryTabs {
  _CategoryTabs(this.openId);

  int openId;
  String? _openName;
  List<int> _ids = const [];
  List<String> _names = const [];

  /// The numbers the lists were first shown under, by today's.
  Map<int, int> _first = const {};

  void open(CategoryDto category) {
    openId = category.id.getValueOnNullOrNegative();
    _openName = category.name;
  }

  int openIndex(List<CategoryDto> categories) {
    final index = categories.indexWhere((c) => c.id == openId);
    return max(
      0,
      index >= 0 ? index : categories.indexWhere((c) => c.name == _openName),
    );
  }

  /// The same categories under other numbers keep their lists, and the place
  /// in each.
  void show(List<CategoryDto> categories) {
    final ids = [for (final category in categories) category.id];
    final names = [for (final category in categories) category.name];
    if (!listEquals(ids, _ids)) {
      final same = listEquals(names, _names);
      _first = {
        for (final (index, id) in ids.indexed)
          if (same)
            id: _first[_ids[index]] ?? _ids[index]
          else if (_first[id] case final first? when _ids.contains(id))
            id: first,
      };
    }
    _ids = ids;
    _names = names;
  }

  Key listKey(int id) => ValueKey(_first[id] ?? id);
}

/// Remembers the selected category so a rebuilt tab bar keeps it when still shown.
class _TabSelectionScope extends HookConsumerWidget {
  const _TabSelectionScope({
    required this.categories,
    required this.selected,
    required this.child,
  });

  final List<CategoryDto> categories;
  final _CategoryTabs selected;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = DefaultTabController.of(context);
    useEffect(() {
      void onChange() {
        if (controller.index < categories.length) {
          selected.open(categories[controller.index]);
          final id = selected.openId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              ref.read(libraryActiveCategoryProvider.notifier).update(id);
            }
          });
        }
      }

      controller.addListener(onChange);
      onChange();
      return () => controller.removeListener(onChange);
    }, [controller, categories]);
    // An import shows where its files are.
    ref.listen(libraryActiveCategoryProvider, (_, id) {
      if (id != filesTabId || selected.openId == id) return;
      final index = categories.indexWhere((category) => category.id == id);
      if (index >= 0) controller.animateTo(index);
    });
    return child;
  }
}

class LibraryScreen extends HookConsumerWidget {
  const LibraryScreen({super.key, required this.categoryId});
  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupType =
        ref.watch(libraryGroupTypeProvider) ?? kDefaultLibraryGroupType;

    // Seed from the current socket state; refresh on running→idle and ignore reconnect nulls.
    final lastRunning = useRef<bool>(
      ref.read(updateRunningSocketProvider).value ?? false,
    );
    ref.listen(updateRunningSocketProvider, (_, next) {
      final running = next.value;
      if (running == null) return;
      if (lastRunning.value && !running) {
        ref.invalidate(libraryMangaListProvider);
      }
      lastRunning.value = running;
    });

    final switching = ref.watch(librarySwitchingProvider);
    // Connecting or disconnecting: another library may take its place.
    if (switching && !ref.read(serverModeProvider.notifier).byAnswer) {
      return Scaffold(
        appBar: showsMergedTopBar(context) ? null : _plainLibraryBar(context),
        body: const OfflineViewLoading(),
      );
    }

    // The same library from the other side: what shows stays as it is until
    // the new series and categories are both here, then changes at once.
    return TickerMode(
      enabled: !switching,
      child: groupType == LibraryGroup.byDefault
          ? _DefaultLibraryScreen(categoryId: categoryId)
          : _GroupedLibraryScreen(groupType: groupType),
    );
  }
}

/// Refreshes the library after a watched SyncYomi sync may have changed entries or categories.
void _refreshLibraryAfterSync(WidgetRef ref) {
  ref.invalidate(libraryMangaListProvider);
  ref.invalidate(categoryControllerProvider);
}

void _openLibraryOrganizer(BuildContext context) {
  if (!context.mounted) return;
  if (context.windowSizeClass >= WindowSizeClass.medium) {
    Scaffold.of(context).openEndDrawer();
  } else {
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => const LibraryMangaOrganizer(inSheet: true),
    );
  }
}

/// Build under DefaultTabController so the toolbar and strip share the body's tab index.
Widget _desktopLibraryHeader({
  required VoidCallback onOpenOrganizer,
  required List<Widget> trailing,
  Widget? tabStrip,
}) => Builder(
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DesktopLibraryToolbar(
        onOpenOrganizer: onOpenOrganizer,
        trailing: trailing,
      ),
      ?tabStrip,
    ],
  ),
);

/// Empty and error states still need the desktop bar; random entry needs a library to pick from.
Widget _emptyLibraryTopBarSlot(WidgetRef ref, {required Widget child}) {
  final trailing = <Widget>[
    SyncYomiSyncButton(onSynced: () => _refreshLibraryAfterSync(ref)),
    UpdateStatusPopupMenu(getCategory: () => null, library: true),
  ];
  return Builder(
    builder: (context) {
      if (!context.usesDesktopShell) return child;
      return Scaffold(
        endDrawerEnableOpenDragGesture: false,
        endDrawer: const Drawer(
          width: kDrawerWidth,
          shape: RoundedRectangleBorder(),
          child: LibraryMangaOrganizer(),
        ),
        body: Builder(
          builder: (context) => TopBarSlot(
            content: DesktopLibraryToolbar(
              onOpenOrganizer: () => _openLibraryOrganizer(context),
              trailing: trailing,
            ),
            minWidth: libraryTopBarSlotMinWidth(trailing.length),
            child: child,
          ),
        ),
      );
    },
  );
}

/// Recheck after builds as refresh can change header extent without a scroll event.
/// Missing or zero-height search bars are not hidden; this avoids two visible fields.
bool _useIsSearchBarHidden(
  ScrollController controller,
  GlobalKey searchBarKey,
) {
  final context = useContext();
  final isHidden = useState(false);
  final evaluate = useCallback(() {
    final box = searchBarKey.currentContext?.findRenderObject() as RenderBox?;
    final height = (box != null && box.hasSize) ? box.size.height : 0.0;
    final offset = controller.hasClients ? controller.offset : 0.0;
    isHidden.value = height > 0 && offset >= height - 4;
  }, [controller, searchBarKey]);
  useEffect(() {
    controller.addListener(evaluate);
    return () => controller.removeListener(evaluate);
  }, [controller, evaluate]);
  useEffect(() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) evaluate();
    });
    return null;
  });
  return isHidden.value;
}

class _DefaultLibraryScreen extends ConsumerWidget {
  const _DefaultLibraryScreen({required this.categoryId});
  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(libraryPersistentSearchBarProvider).ifNull()
      ? _DefaultLibraryStickySearch(categoryId: categoryId)
      : _DefaultLibraryToggledSearch(categoryId: categoryId);
}

class _DefaultLibraryToggledSearch extends HookConsumerWidget {
  const _DefaultLibraryToggledSearch({required this.categoryId});
  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);
    final categoryList = ref.watch(libraryShownCategoryListProvider);
    final searchToggled = useState(false);
    final openTabs = useMemoized(() => _CategoryTabs(categoryId));
    final bodyKey = useMemoized(GlobalKey.new);
    final scaffoldKey = useMemoized(GlobalKey<ScaffoldState>.new);
    useEffect(() {
      openTabs.openId = categoryId;
      return null;
    }, [categoryId]);
    final style =
        ref.watch(libraryGroupStyleKeyProvider) ?? LibraryGroupStyle.tabs;
    final categoryTabsOn = ref.watch(categoryTabsProvider).ifNull(true);
    final showAllCategories = ref
        .watch(sectionHeadersShowAllCategoriesProvider)
        .ifNull(false);
    final useTabs = _useTabs(style, showAllCategories);
    final showTabBar = _showTabBar(style, categoryTabsOn);
    final showInlineHeaders = _showInlineHeaders(style, showAllCategories);
    final showCounts = ref.watch(categoryNumberOfItemsProvider).ifNull(false);
    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final showSearch =
        searchToggled.value || ref.watch(libraryQueryProvider).isNotBlank;
    final desktop = context.usesDesktopShell;
    final seeThrough = _seeThroughLibraryBar(context);
    final topBar = showsMergedTopBar(context);
    useEffect(() {
      categoryList.showToastOnError(toast, withMicrotask: true);
      return;
    }, [categoryList.value]);

    return categoryList.showUiWhenData(
      // A reload keeps the grid, and with it the scroll position.
      skipLoadingOnReload: true,
      context,
      loadingWidget: const OfflineViewLoading(),
      offlineEscapeHatch: true,
      (data) {
        if (data.isBlank) {
          return _emptyLibraryTopBarSlot(
            ref,
            child: Emoticons(
              illustration: KuchieCharacterPhase.empty,
              title: context.l10n.noVisibleCategories,
              button: TextButton(
                onPressed: () => const EditCategoriesRoute().push(context),
                child: Text(context.l10n.categories),
              ),
            ),
          );
        } else {
          openTabs.show(data!);
          return DefaultTabController(
            // Recreate the controller when categories change; active drags must not retain disposed animations.
            key: ValueKey('categories-${data.map((c) => c.id).join(',')}'),
            length: data.length,
            animationDuration: context.reduceMotion
                ? Duration.zero
                : kTabScrollDuration,
            // Route params are category IDs, not visible-tab indices; hidden/empty categories shift positions.
            initialIndex: openTabs.openIndex(data),
            child: Scaffold(
              key: scaffoldKey,
              extendBodyBehindAppBar: seeThrough,
              appBar: desktop
                  ? null
                  : SideAppBar(
                      AppBar(
                        backgroundColor: seeThrough ? Colors.transparent : null,
                        // Filter is its own button; no implied drawer button.
                        automaticallyImplyActions: false,
                        centerTitle: ApplePageTitle.centered(context),
                        leading: _leadingSyncStatus(
                          context,
                          searching: showSearch,
                        ),
                        titleSpacing: showSearch && phone
                            ? kAppleGlassSearchBarSpacing
                            : null,
                        title: !showSearch
                            ? _LibraryTitle(sections: _categorySections(data))
                            : phone
                            ? _phoneLibrarySearchField(
                                ref,
                                autofocus: searchToggled.value,
                                onClose: () => searchToggled.value = false,
                              )
                            : SizedBox(
                                width:
                                    context.windowSizeClass >=
                                        WindowSizeClass.expanded
                                    ? context.widthScale(scale: .5)
                                    : null,
                                child: Padding(
                                  padding: KEdgeInsets.h16v4.size,
                                  child: SearchField(
                                    initialText: ref.read(libraryQueryProvider),
                                    highlightDsl: true,
                                    // Programmatic tag searches must not steal focus and open the keyboard.
                                    autofocus: searchToggled.value,
                                    onChanged: (val) => ref
                                        .read(libraryQueryProvider.notifier)
                                        .update(val),
                                    onClose: () => searchToggled.value = false,
                                    closesOnBack: true,
                                    actions: [
                                      IconButton(
                                        icon: const Icon(
                                          FluentIcons
                                              .question_circle_24_regular,
                                        ),
                                        tooltip: context.l10n.searchTips,
                                        onPressed: () =>
                                            showSearchTips(context),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                        // While searching, the search row holds every control and runs
                        // to the page margin, with no trailing actions padding.
                        actions: showSearch
                            ? (phone ? null : const [SizedBox.shrink()])
                            : [
                                if (phone)
                                  _phoneLibrarySearchButton(
                                    () => searchToggled.value = true,
                                  )
                                else
                                  IconButton(
                                    tooltip: context.l10n.search,
                                    onPressed: () => searchToggled.value = true,
                                    icon: const Icon(
                                      FluentIcons.search_24_regular,
                                    ),
                                  ),
                                _organizerButton(),
                                SyncYomiSyncButton(
                                  onSynced: () => _refreshLibraryAfterSync(ref),
                                ),
                                Builder(
                                  builder: (context) {
                                    return UpdateStatusPopupMenu(
                                      // Section headers have no current tab, so update the whole library.
                                      getCategory: () =>
                                          useTabs && data.isNotBlank
                                          ? data[DefaultTabController.of(
                                              scaffoldKey.currentContext!,
                                            ).index]
                                          : null,
                                      library: true,
                                      onSelect: () => ref
                                          .read(
                                            librarySelectModeProvider.notifier,
                                          )
                                          .set(true),
                                    );
                                  },
                                ),
                              ],
                      ),
                    ),
              endDrawerEnableOpenDragGesture: false,
              endDrawer: const Drawer(
                width: kDrawerWidth,
                shape: RoundedRectangleBorder(),
                child: LibraryMangaOrganizer(),
              ),
              body: Builder(
                builder: (bodyContext) {
                  // Capture this controller: shell-bar content lives outside its DefaultTabController.
                  final tabController = DefaultTabController.of(bodyContext);
                  final trailing = <Widget>[
                    LibraryRandomEntryButton(libraryContext: bodyContext),
                    SyncYomiSyncButton(
                      onSynced: () => _refreshLibraryAfterSync(ref),
                    ),
                    UpdateStatusPopupMenu(
                      // Section headers have no current tab, so update the whole library.
                      getCategory: () => useTabs && data.isNotBlank
                          ? data[tabController.index]
                          : null,
                      library: true,
                      onSelect: () => ref
                          .read(librarySelectModeProvider.notifier)
                          .set(true),
                    ),
                  ];
                  final tabStrip = showTabBar && data.length.isGreaterThan(1)
                      ? DesktopPageHeader(
                          child: DefaultCategoryTabStrip(categories: data),
                        )
                      : null;
                  final slot = TopBarSlot(
                    content: DesktopLibraryToolbar(
                      onOpenOrganizer: () => _openLibraryOrganizer(bodyContext),
                      trailing: trailing,
                    ),
                    minWidth: libraryTopBarSlotMinWidth(trailing.length),
                    child: _libraryBody(
                      ref,
                      seeThrough: seeThrough,
                      header: topBar
                          ? tabStrip
                          : desktop
                          ? _desktopLibraryHeader(
                              onOpenOrganizer: () =>
                                  _openLibraryOrganizer(bodyContext),
                              trailing: trailing,
                              tabStrip: tabStrip,
                            )
                          : showTabBar && data.length.isGreaterThan(1)
                          ? _LibraryTabBar(
                              sections: [
                                for (final c in data) (id: c.id, name: c.name),
                              ],
                              byCategory: true,
                            )
                          : null,
                      _groupedBody(
                        key: bodyKey,
                        useTabs: useTabs,
                        sections: _categorySections(data),
                        byCategory: true,
                        showCounts: showCounts,
                        tabViews: () => data.map((e) {
                          final id = e.id.getValueOnNullOrNegative();
                          final content = CategoryMangaList(
                            key: openTabs.listKey(id),
                            categoryId: id,
                          );
                          return showInlineHeaders
                              ? _PagedSection(
                                  key: openTabs.listKey(id),
                                  section: (id: id, name: e.name),
                                  byCategory: true,
                                  showCount: showCounts,
                                  child: content,
                                )
                              : content;
                        }).toList(),
                      ),
                    ),
                  );
                  return _TabSelectionScope(
                    categories: data,
                    selected: openTabs,
                    child: _libraryPageLayout(tabStrip, slot),
                  );
                },
              ),
            ),
          );
        }
      },
      refresh: () {
        ref.read(viewOfflineNowProvider.notifier).set(false);
        ref.read(serverUnreachableProvider.notifier).set(false);
        ref.invalidate(categoryControllerProvider);
      },
      wrapper: (body) => _emptyLibraryTopBarSlot(
        ref,
        child: Scaffold(
          appBar: showsMergedTopBar(context) ? null : _plainLibraryBar(context),
          body: _libraryBody(ref, body),
        ),
      ),
    );
  }
}

class _DefaultLibraryStickySearch extends HookConsumerWidget {
  const _DefaultLibraryStickySearch({required this.categoryId});
  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);
    final categoryList = ref.watch(libraryShownCategoryListProvider);
    final openTabs = useMemoized(() => _CategoryTabs(categoryId));
    final bodyKey = useMemoized(GlobalKey.new);
    useEffect(() {
      openTabs.openId = categoryId;
      return null;
    }, [categoryId]);
    final scrollController = useScrollController();
    final searchBarKey = useMemoized(() => GlobalKey());
    final scaffoldKey = useMemoized(GlobalKey<ScaffoldState>.new);
    final isSearchBarHidden = _useIsSearchBarHidden(
      scrollController,
      searchBarKey,
    );

    useEffect(() {
      categoryList.showToastOnError(toast, withMicrotask: true);
      return;
    }, [categoryList.value]);

    return categoryList.showUiWhenData(
      // A reload keeps the grid, and with it the scroll position.
      skipLoadingOnReload: true,
      context,
      loadingWidget: const OfflineViewLoading(),
      offlineEscapeHatch: true,
      (data) {
        if (data.isBlank) {
          return _emptyLibraryTopBarSlot(
            ref,
            child: Scaffold(
              appBar: showsMergedTopBar(context)
                  ? null
                  : _plainLibraryBar(context),
              body: Emoticons(
                illustration: KuchieCharacterPhase.empty,
                title: context.l10n.noVisibleCategories,
                button: TextButton(
                  onPressed: () => const EditCategoriesRoute().push(context),
                  child: Text(context.l10n.categories),
                ),
              ),
            ),
          );
        }

        final style =
            ref.watch(libraryGroupStyleKeyProvider) ?? LibraryGroupStyle.tabs;
        final categoryTabsOn = ref.watch(categoryTabsProvider).ifNull(true);
        final showAllCategories = ref
            .watch(sectionHeadersShowAllCategoriesProvider)
            .ifNull(false);
        final useTabs = _useTabs(style, showAllCategories);
        final showInlineHeaders = _showInlineHeaders(style, showAllCategories);
        final showCounts = ref
            .watch(categoryNumberOfItemsProvider)
            .ifNull(false);
        final showTabs = data!.length > 1 && _showTabBar(style, categoryTabsOn);
        final desktop = context.usesDesktopShell;
        final topBar = showsMergedTopBar(context);
        final phone = context.windowSizeClass == WindowSizeClass.compact;

        openTabs.show(data);
        return DefaultTabController(
          // Recreate the controller when categories change; active drags must not retain disposed animations.
          key: ValueKey('categories-${data.map((c) => c.id).join(',')}'),
          length: data.length,
          animationDuration: context.reduceMotion
              ? Duration.zero
              : kTabScrollDuration,
          // Route params are category IDs, not visible-tab indices; hidden/empty categories shift positions.
          initialIndex: openTabs.openIndex(data),
          child: Scaffold(
            key: scaffoldKey,
            endDrawerEnableOpenDragGesture: false,
            endDrawer: const Drawer(
              width: kDrawerWidth,
              shape: RoundedRectangleBorder(),
              child: LibraryMangaOrganizer(),
            ),
            body: Builder(
              builder: (bodyContext) {
                // Capture this controller: shell-bar content lives outside its DefaultTabController.
                final tabController = DefaultTabController.of(bodyContext);
                final trailing = <Widget>[
                  LibraryRandomEntryButton(libraryContext: bodyContext),
                  SyncYomiSyncButton(
                    onSynced: () => _refreshLibraryAfterSync(ref),
                  ),
                  UpdateStatusPopupMenu(
                    getCategory: () => useTabs && data.isNotBlank
                        ? data[tabController.index]
                        : null,
                    library: true,
                    onSelect: () =>
                        ref.read(librarySelectModeProvider.notifier).set(true),
                  ),
                ];
                final tabStrip = showTabs
                    ? DesktopPageHeader(
                        child: DefaultCategoryTabStrip(categories: data),
                      )
                    : null;
                final slot = TopBarSlot(
                  content: DesktopLibraryToolbar(
                    onOpenOrganizer: () => _openLibraryOrganizer(bodyContext),
                    trailing: trailing,
                  ),
                  minWidth: libraryTopBarSlotMinWidth(trailing.length),
                  child: NestedScrollView(
                    controller: scrollController,
                    headerSliverBuilder: (context, innerBoxIsScrolled) {
                      if (topBar) {
                        if (tabStrip == null) return [];
                        return [
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _SliverFixedHeaderDelegate(
                              height:
                                  kCategoryTabStripHeight +
                                  DesktopPageHeader.gap,
                              child: tabStrip,
                            ),
                          ),
                        ];
                      }
                      if (desktop) {
                        return [
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _SliverFixedHeaderDelegate(
                              height: showTabs ? 64 + 44 : 64,
                              child: _desktopLibraryHeader(
                                onOpenOrganizer: () =>
                                    _openLibraryOrganizer(bodyContext),
                                trailing: trailing,
                                tabStrip: tabStrip,
                              ),
                            ),
                          ),
                        ];
                      }
                      return [
                        SideControls(
                          actions: [
                            _organizerButton(),
                            SyncYomiSyncButton(
                              onSynced: () => _refreshLibraryAfterSync(ref),
                            ),
                            Builder(
                              builder: (context) {
                                return UpdateStatusPopupMenu(
                                  // Section headers have no current tab, so update the whole library.
                                  getCategory: () => useTabs && data.isNotBlank
                                      ? data[DefaultTabController.of(
                                          scaffoldKey.currentContext!,
                                        ).index]
                                      : null,
                                  library: true,
                                  onSelect: () => ref
                                      .read(librarySelectModeProvider.notifier)
                                      .set(true),
                                );
                              },
                            ),
                          ],
                          builder: (context, _, actions) => SliverAppBar(
                            pinned: true,
                            floating: false,
                            title: phone || !isSearchBarHidden
                                ? _LibraryTitle(
                                    sections: _categorySections(data),
                                  )
                                : const _LibrarySearchBar(inAppBar: true),
                            bottom: phone
                                ? const PhoneSearchBoxBottom(
                                    origin: PhoneSearchOrigin.library,
                                  )
                                : null,
                            actions: actions,
                          ),
                        ),
                        if (!phone)
                          SliverToBoxAdapter(
                            child: KeyedSubtree(
                              key: searchBarKey,
                              child: const _LibrarySearchBar(inAppBar: false),
                            ),
                          ),
                      ];
                    },
                    // Remove the status-bar inset inside the body MediaQuery; header slivers already consume it.
                    body: Builder(
                      builder: (context) => MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: _libraryBody(
                          ref,
                          header: !desktop && !topBar && showTabs
                              ? _LibraryTabBar(
                                  sections: [
                                    for (final c in data)
                                      (id: c.id, name: c.name),
                                  ],
                                  byCategory: true,
                                )
                              : null,
                          _groupedBody(
                            key: bodyKey,
                            useTabs: useTabs,
                            sections: _categorySections(data),
                            byCategory: true,
                            showCounts: showCounts,
                            tabViews: () => data.map((e) {
                              final id = e.id.getValueOnNullOrNegative();
                              final content = CategoryMangaList(
                                key: openTabs.listKey(id),
                                categoryId: id,
                              );
                              return showInlineHeaders
                                  ? _PagedSection(
                                      key: openTabs.listKey(id),
                                      section: (id: id, name: e.name),
                                      byCategory: true,
                                      showCount: showCounts,
                                      child: content,
                                    )
                                  : content;
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                return _TabSelectionScope(
                  categories: data,
                  selected: openTabs,
                  child: _libraryPageLayout(tabStrip, slot),
                );
              },
            ),
          ),
        );
      },
      refresh: () {
        ref.read(viewOfflineNowProvider.notifier).set(false);
        ref.read(serverUnreachableProvider.notifier).set(false);
        ref.invalidate(categoryControllerProvider);
      },
      wrapper: (body) => _emptyLibraryTopBarSlot(
        ref,
        child: Scaffold(
          appBar: showsMergedTopBar(context) ? null : _plainLibraryBar(context),
          body: _libraryBody(ref, body),
        ),
      ),
    );
  }
}

class _GroupedLibraryScreen extends ConsumerWidget {
  const _GroupedLibraryScreen({required this.groupType});
  final int groupType;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(libraryPersistentSearchBarProvider).ifNull()
      ? _GroupedLibraryStickySearch(groupType: groupType)
      : _GroupedLibraryToggledSearch(groupType: groupType);
}

class _GroupedLibraryToggledSearch extends HookConsumerWidget {
  const _GroupedLibraryToggledSearch({required this.groupType});
  final int groupType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);
    final groupedTabsAsync = ref.watch(libraryGroupedTabsProvider);
    final bodyKey = useMemoized(GlobalKey.new);
    final searchToggled = useState(false);
    final style =
        ref.watch(libraryGroupStyleKeyProvider) ?? LibraryGroupStyle.tabs;
    final categoryTabsOn = ref.watch(categoryTabsProvider).ifNull(true);
    final showAllCategories = ref
        .watch(sectionHeadersShowAllCategoriesProvider)
        .ifNull(false);
    final useTabs = _useTabs(style, showAllCategories);
    final showTabBar = _showTabBar(style, categoryTabsOn);
    final showInlineHeaders = _showInlineHeaders(style, showAllCategories);
    final showCounts = ref.watch(categoryNumberOfItemsProvider).ifNull(false);
    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final showSearch =
        searchToggled.value || ref.watch(libraryQueryProvider).isNotBlank;
    final desktop = context.usesDesktopShell;
    final seeThrough = _seeThroughLibraryBar(context);
    final local = ref.watch(localLibraryActiveProvider);
    final topBar = showsMergedTopBar(context);
    useEffect(() {
      groupedTabsAsync.showToastOnError(toast, withMicrotask: true);
      return;
    }, [groupedTabsAsync.value]);

    return groupedTabsAsync.showUiWhenData(
      context,
      loadingWidget: const OfflineViewLoading(),
      offlineEscapeHatch: true,
      (tabs) {
        if (tabs.isEmpty) {
          return _emptyLibraryTopBarSlot(
            ref,
            child: Scaffold(
              appBar: showsMergedTopBar(context)
                  ? null
                  : _plainLibraryBar(context),
              body: Emoticons(
                illustration: KuchieCharacterPhase.empty,
                title: context.l10n.noVisibleCategories,
                button: TextButton(
                  onPressed: () => const EditCategoriesRoute().push(context),
                  child: Text(context.l10n.categories),
                ),
              ),
            ),
          );
        }
        return DefaultTabController(
          // Recreate the controller when tab IDs change so the selected index remains valid.
          key: ValueKey('group-$groupType-${tabs.length}'),
          length: tabs.length,
          animationDuration: context.reduceMotion
              ? Duration.zero
              : kTabScrollDuration,
          child: Scaffold(
            extendBodyBehindAppBar: seeThrough,
            appBar: desktop
                ? null
                : SideAppBar(
                    AppBar(
                      backgroundColor: seeThrough ? Colors.transparent : null,
                      // Filter is its own button; no implied drawer button.
                      automaticallyImplyActions: false,
                      centerTitle: ApplePageTitle.centered(context),
                      leading: _leadingSyncStatus(
                        context,
                        searching: showSearch,
                      ),
                      titleSpacing: showSearch && phone
                          ? kAppleGlassSearchBarSpacing
                          : null,
                      title: !showSearch
                          ? _LibraryTitle(sections: _groupSections(tabs))
                          : phone
                          ? _phoneLibrarySearchField(
                              ref,
                              autofocus: searchToggled.value,
                              onClose: () => searchToggled.value = false,
                            )
                          : SizedBox(
                              width:
                                  context.windowSizeClass >=
                                      WindowSizeClass.expanded
                                  ? context.widthScale(scale: .5)
                                  : null,
                              child: Padding(
                                padding: KEdgeInsets.h16v4.size,
                                child: SearchField(
                                  initialText: ref.read(libraryQueryProvider),
                                  highlightDsl: true,
                                  autofocus: searchToggled.value,
                                  onChanged: (val) => ref
                                      .read(libraryQueryProvider.notifier)
                                      .update(val),
                                  onClose: () => searchToggled.value = false,
                                  closesOnBack: true,
                                  actions: [
                                    IconButton(
                                      icon: const Icon(
                                        FluentIcons.question_circle_24_regular,
                                      ),
                                      tooltip: context.l10n.searchTips,
                                      onPressed: () => showSearchTips(context),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      // While searching, the search row holds every control and runs
                      // to the page margin, with no trailing actions padding.
                      actions: showSearch
                          ? (phone ? null : const [SizedBox.shrink()])
                          : [
                              if (phone)
                                _phoneLibrarySearchButton(
                                  () => searchToggled.value = true,
                                )
                              else
                                IconButton(
                                  tooltip: context.l10n.search,
                                  onPressed: () => searchToggled.value = true,
                                  icon: const Icon(
                                    FluentIcons.search_24_regular,
                                  ),
                                ),
                              if (!local)
                                IconButton(
                                  tooltip:
                                      context.l10n.migrationPickSourceTitle,
                                  onPressed: () =>
                                      const MigrationSourcePickerRoute().push(
                                        context,
                                      ),
                                  icon: const Icon(
                                    FluentIcons.arrow_swap_24_regular,
                                  ),
                                ),
                              _organizerButton(),
                              const UpdateStatusPopupMenu(library: true),
                              if (!local)
                                SyncYomiSyncButton(
                                  onSynced: () => _refreshLibraryAfterSync(ref),
                                ),
                            ],
                    ),
                  ),
            endDrawerEnableOpenDragGesture: false,
            endDrawer: const Drawer(
              width: kDrawerWidth,
              shape: RoundedRectangleBorder(),
              child: LibraryMangaOrganizer(),
            ),
            body: Builder(
              builder: (bodyContext) {
                final trailing = <Widget>[
                  LibraryRandomEntryButton(libraryContext: bodyContext),
                  IconButton(
                    tooltip: bodyContext.l10n.migrationPickSourceTitle,
                    onPressed: () =>
                        const MigrationSourcePickerRoute().push(context),
                    icon: const Icon(FluentIcons.arrow_swap_24_regular),
                  ),
                  SyncYomiSyncButton(
                    onSynced: () => _refreshLibraryAfterSync(ref),
                  ),
                ];
                final tabStrip = showTabBar && tabs.length > 1
                    ? DesktopPageHeader(
                        child: GroupedCategoryTabStrip(groupedTabs: tabs),
                      )
                    : null;
                final slot = TopBarSlot(
                  content: DesktopLibraryToolbar(
                    onOpenOrganizer: () => _openLibraryOrganizer(bodyContext),
                    trailing: trailing,
                  ),
                  minWidth: libraryTopBarSlotMinWidth(trailing.length),
                  child: _libraryBody(
                    ref,
                    grouped: true,
                    seeThrough: seeThrough,
                    header: topBar
                        ? tabStrip
                        : desktop
                        ? _desktopLibraryHeader(
                            onOpenOrganizer: () =>
                                _openLibraryOrganizer(bodyContext),
                            trailing: trailing,
                            tabStrip: tabStrip,
                          )
                        : showTabBar && tabs.length > 1
                        ? _LibraryTabBar(
                            sections: _groupSections(tabs),
                            byCategory: false,
                          )
                        : null,
                    _groupedBody(
                      key: bodyKey,
                      useTabs: useTabs,
                      sections: _groupSections(tabs),
                      byCategory: false,
                      showCounts: showCounts,
                      tabViews: () => tabs.map((t) {
                        final content = _GroupedMangaList(
                          key: ValueKey(t.id),
                          tabId: t.id,
                        );
                        return showInlineHeaders
                            ? _PagedSection(
                                key: ValueKey(t.id),
                                section: (id: t.id, name: t.name),
                                byCategory: false,
                                showCount: showCounts,
                                child: content,
                              )
                            : content;
                      }).toList(),
                    ),
                  ),
                );
                return _libraryPageLayout(tabStrip, slot);
              },
            ),
          ),
        );
      },
      refresh: () {
        ref.read(viewOfflineNowProvider.notifier).set(false);
        ref.read(serverUnreachableProvider.notifier).set(false);
        ref.invalidate(libraryGroupedTabsProvider);
      },
      // Keep current tabs and their endDrawer visible while the new grouping loads.
      skipLoadingOnReload: true,
      wrapper: (body) => _emptyLibraryTopBarSlot(
        ref,
        child: Scaffold(
          appBar: showsMergedTopBar(context) ? null : _plainLibraryBar(context),
          body: _libraryBody(ref, body, grouped: true),
        ),
      ),
    );
  }
}

class _GroupedLibraryStickySearch extends HookConsumerWidget {
  const _GroupedLibraryStickySearch({required this.groupType});
  final int groupType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);
    final groupedTabsAsync = ref.watch(libraryGroupedTabsProvider);
    final bodyKey = useMemoized(GlobalKey.new);
    final scrollController = useScrollController();
    final searchBarKey = useMemoized(() => GlobalKey());
    final isSearchBarHidden = _useIsSearchBarHidden(
      scrollController,
      searchBarKey,
    );
    final style =
        ref.watch(libraryGroupStyleKeyProvider) ?? LibraryGroupStyle.tabs;
    final categoryTabsOn = ref.watch(categoryTabsProvider).ifNull(true);
    final showAllCategories = ref
        .watch(sectionHeadersShowAllCategoriesProvider)
        .ifNull(false);
    final useTabs = _useTabs(style, showAllCategories);
    final showTabBar = _showTabBar(style, categoryTabsOn);
    final showInlineHeaders = _showInlineHeaders(style, showAllCategories);
    final showCounts = ref.watch(categoryNumberOfItemsProvider).ifNull(false);
    final desktop = context.usesDesktopShell;
    final topBar = showsMergedTopBar(context);
    final phone = context.windowSizeClass == WindowSizeClass.compact;

    useEffect(() {
      groupedTabsAsync.showToastOnError(toast, withMicrotask: true);
      return;
    }, [groupedTabsAsync.value]);

    return groupedTabsAsync.showUiWhenData(
      context,
      loadingWidget: const OfflineViewLoading(),
      offlineEscapeHatch: true,
      (tabs) {
        if (tabs.isEmpty) {
          return _emptyLibraryTopBarSlot(
            ref,
            child: Scaffold(
              appBar: showsMergedTopBar(context)
                  ? null
                  : _plainLibraryBar(context),
              body: Emoticons(
                illustration: KuchieCharacterPhase.empty,
                title: context.l10n.noVisibleCategories,
                button: TextButton(
                  onPressed: () => const EditCategoriesRoute().push(context),
                  child: Text(context.l10n.categories),
                ),
              ),
            ),
          );
        }
        return DefaultTabController(
          // Recreate the controller when tab IDs change so the selected index remains valid.
          key: ValueKey('group-$groupType-${tabs.length}'),
          length: tabs.length,
          animationDuration: context.reduceMotion
              ? Duration.zero
              : kTabScrollDuration,
          child: Scaffold(
            endDrawerEnableOpenDragGesture: false,
            endDrawer: const Drawer(
              width: kDrawerWidth,
              shape: RoundedRectangleBorder(),
              child: LibraryMangaOrganizer(),
            ),
            body: Builder(
              builder: (bodyContext) {
                final trailing = <Widget>[
                  LibraryRandomEntryButton(libraryContext: bodyContext),
                  SyncYomiSyncButton(
                    onSynced: () => _refreshLibraryAfterSync(ref),
                  ),
                ];
                final tabStrip = showTabBar && tabs.length > 1
                    ? DesktopPageHeader(
                        child: GroupedCategoryTabStrip(groupedTabs: tabs),
                      )
                    : null;
                final slot = TopBarSlot(
                  content: DesktopLibraryToolbar(
                    onOpenOrganizer: () => _openLibraryOrganizer(bodyContext),
                    trailing: trailing,
                  ),
                  minWidth: libraryTopBarSlotMinWidth(trailing.length),
                  child: NestedScrollView(
                    controller: scrollController,
                    headerSliverBuilder: (context, innerBoxIsScrolled) {
                      if (topBar) {
                        if (tabStrip == null) return [];
                        return [
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _SliverFixedHeaderDelegate(
                              height:
                                  kCategoryTabStripHeight +
                                  DesktopPageHeader.gap,
                              child: tabStrip,
                            ),
                          ),
                        ];
                      }
                      if (desktop) {
                        return [
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _SliverFixedHeaderDelegate(
                              height: showTabBar && tabs.length > 1
                                  ? 64 + 44
                                  : 64,
                              child: _desktopLibraryHeader(
                                onOpenOrganizer: () =>
                                    _openLibraryOrganizer(bodyContext),
                                trailing: trailing,
                                tabStrip: tabStrip,
                              ),
                            ),
                          ),
                        ];
                      }
                      return [
                        SideControls(
                          actions: [
                            _organizerButton(),
                            const UpdateStatusPopupMenu(library: true),
                            SyncYomiSyncButton(
                              onSynced: () => _refreshLibraryAfterSync(ref),
                            ),
                          ],
                          builder: (context, _, actions) => SliverAppBar(
                            pinned: true,
                            floating: false,
                            title: phone || !isSearchBarHidden
                                ? _LibraryTitle(sections: _groupSections(tabs))
                                : const _LibrarySearchBar(inAppBar: true),
                            bottom: phone
                                ? const PhoneSearchBoxBottom(
                                    origin: PhoneSearchOrigin.library,
                                  )
                                : null,
                            actions: actions,
                          ),
                        ),
                        if (!phone)
                          SliverToBoxAdapter(
                            child: KeyedSubtree(
                              key: searchBarKey,
                              child: const _LibrarySearchBar(inAppBar: false),
                            ),
                          ),
                      ];
                    },
                    // Remove the body's status-bar inset; header slivers already consume it.
                    body: Builder(
                      builder: (context) => MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: _libraryBody(
                          ref,
                          grouped: true,
                          header:
                              !desktop &&
                                  !topBar &&
                                  showTabBar &&
                                  tabs.length > 1
                              ? _LibraryTabBar(
                                  sections: _groupSections(tabs),
                                  byCategory: false,
                                )
                              : null,
                          _groupedBody(
                            key: bodyKey,
                            useTabs: useTabs,
                            sections: _groupSections(tabs),
                            byCategory: false,
                            showCounts: showCounts,
                            tabViews: () => tabs.map((t) {
                              final content = _GroupedMangaList(
                                key: ValueKey(t.id),
                                tabId: t.id,
                              );
                              return showInlineHeaders
                                  ? _PagedSection(
                                      key: ValueKey(t.id),
                                      section: (id: t.id, name: t.name),
                                      byCategory: false,
                                      showCount: showCounts,
                                      child: content,
                                    )
                                  : content;
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                return _libraryPageLayout(tabStrip, slot);
              },
            ),
          ),
        );
      },
      refresh: () {
        ref.read(viewOfflineNowProvider.notifier).set(false);
        ref.read(serverUnreachableProvider.notifier).set(false);
        ref.invalidate(libraryGroupedTabsProvider);
      },
      // Keep current tabs and their endDrawer visible while the new grouping loads.
      skipLoadingOnReload: true,
      wrapper: (body) => _emptyLibraryTopBarSlot(
        ref,
        child: Scaffold(
          appBar: showsMergedTopBar(context) ? null : _plainLibraryBar(context),
          body: _libraryBody(ref, body, grouped: true),
        ),
      ),
    );
  }
}

/// The category tabs make room while covers scroll on, but stay with a
/// search, whose link is below them.
ValueListenable<bool>? _libraryTabsAway(BuildContext context, WidgetRef ref) =>
    _seeThroughLibraryBar(context) && ref.watch(libraryQueryProvider).isBlank
    ? TabBarShrink.of(context)
    : null;

class _LibraryTabBar extends ConsumerWidget {
  const _LibraryTabBar({required this.sections, required this.byCategory});

  final List<LibrarySection> sections;
  final bool byCategory;

  /// The section's count, filtered as the library shows it, offline data
  /// included; null while it loads.
  int? _count(WidgetRef ref, LibrarySection section) => byCategory
      ? ref
            .watch(
              categoryMangaListWithQueryAndFilterProvider(
                categoryId: section.id,
              ),
            )
            .value
            ?.length
      : ref
            .watch(
              groupedMangaListWithQueryAndFilterProvider(tabId: section.id),
            )
            .value
            ?.length;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nativeTrack = supportsAppleGlass(context);
    final includeCount =
        ref.watch(categoryNumberOfItemsProvider) ?? nativeTrack;
    final labels = [for (final section in sections) section.name];
    // Counts sit in a pill beside each name, as in Local mode.
    final counts = includeCount
        ? [for (final section in sections) _count(ref, section)]
        : const <int?>[];
    final fallback = TabBar(
      isScrollable: true,
      dividerColor: Colors.transparent,
      tabs: [
        for (final (index, label) in labels.indexed)
          Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Text(label),
                if (counts.isNotEmpty && counts[index] != null)
                  CountBadge(count: counts[index]!),
              ],
            ),
          ),
      ],
    );
    if (!nativeTrack || labels.length < 2) {
      return fallback;
    }
    final controller = DefaultTabController.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => AppleGlassSegments(
        labels: labels,
        counts: counts,
        selectedIndex: controller.index,
        onSelected: controller.animateTo,
        // Follows the category pages while they are swiped.
        position: controller.animation,
        away: _libraryTabsAway(context, ref),
        fallback: fallback,
        scrollable: true,
      ),
    );
  }
}

class _PagedSection extends ConsumerWidget {
  const _PagedSection({
    super.key,
    required this.section,
    required this.byCategory,
    required this.showCount,
    required this.child,
  });

  final LibrarySection section;
  final bool byCategory;
  final bool showCount;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var title = section.name;
    if (showCount) {
      final listAsync = byCategory
          ? ref.watch(
              categoryMangaListWithQueryAndFilterProvider(
                categoryId: section.id,
              ),
            )
          : ref.watch(
              groupedMangaListWithQueryAndFilterProvider(tabId: section.id),
            );
      final count = listAsync.value?.length;
      if (count != null) title = '$title ($count)';
    }
    return Column(
      children: [
        Container(
          height: 40,
          width: double.infinity,
          color: context.theme.colorScheme.surface,
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
          ).onDesktopPageLine(context),
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: context.theme.textTheme.titleSmall?.copyWith(
              color: context.theme.colorScheme.primary,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _GroupedMangaList extends ConsumerWidget {
  const _GroupedMangaList({super.key, required this.tabId});
  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mangaListAsync = ref.watch(
      groupedMangaListWithQueryAndFilterProvider(tabId: tabId),
    );

    return mangaListAsync.showUiWhenData(
      // A reload keeps the grid, and with it the scroll position.
      skipLoadingOnReload: true,
      context,
      loadingWidget: const OfflineViewLoading(),
      offlineEscapeHatch: true,
      (data) {
        if (data == null || data.isEmpty) {
          final searching = ref.watch(libraryQueryProvider).isNotBlank;
          final empty = Emoticons(
            title: context.l10n.noCategoryMangaFound,
            illustration: searching
                ? KuchieCharacterPhase.noResults
                : KuchieCharacterPhase.empty,
          );
          return searching ? empty : EmptyUnlessFilling.library(child: empty);
        }
        final items = data;
        return RefreshIndicator(
          // Grouped tabs have no single category; pull checks the whole library.
          onRefresh: () async {
            ref.read(updateOptimisticProvider.notifier).arm();
            unawaited(
              ref
                  .read(updatesRepositoryProvider)
                  .fetchUpdates()
                  .catchError((Object _) {}),
            );
            // Refresh categories too, since another client can add them between launches.
            ref.invalidate(categoryControllerProvider);
            ref.invalidate(libraryMangaListProvider);
            await ref.read(libraryMangaListProvider.future);
          },
          child: LibraryMangaGridView(
            items: items,
            onOpen: (manga) => openLibraryManga(context, manga),
          ),
        );
      },
      refresh: () {
        ref.read(viewOfflineNowProvider.notifier).set(false);
        ref.read(serverUnreachableProvider.notifier).set(false);
        ref.invalidate(libraryMangaListProvider);
      },
    );
  }
}

class _LibraryTitle extends ConsumerWidget {
  const _LibraryTitle({this.sections = const []});
  final List<LibrarySection> sections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style =
        ref.watch(libraryGroupStyleKeyProvider) ?? LibraryGroupStyle.tabs;
    final showAllCategories = ref
        .watch(sectionHeadersShowAllCategoriesProvider)
        .ifNull(false);
    final isSectionHeaders = !_useTabs(style, showAllCategories);
    final visibleId = ref.watch(libraryVisibleSectionProvider);
    final visibleName = isSectionHeaders && sections.length > 1
        ? sections.firstWhereOrNull((s) => s.id == visibleId)?.name
        : null;

    final local = ref.watch(localLibraryActiveProvider);
    final connected = !local && !ref.watch(serverUnreachableProvider);
    // The Server collection runs only where Local isn't supported.
    final tabsOnTop = TopTabsScope.maybeOf(context) != null;
    final Widget title = local
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: ApplePageTitle(context.l10n.library)),
              if (!tabsOnTop)
                SyncStatusIcon(onPressed: () => openSyncSettings(context)),
            ],
          )
        : ApplePageTitle(
            context.l10n.library,
            onCloud: connected ? () => openSyncSettings(context) : null,
          );
    if (visibleName == null || tabsOnTop) return title;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        Text(
          visibleName,
          overflow: TextOverflow.ellipsis,
          style: context.theme.textTheme.bodySmall?.copyWith(
            color: context.theme.appBarTheme.foregroundColor?.withValues(
              alpha: .7,
            ),
          ),
        ),
      ],
    );
  }
}

class _LibrarySearchBar extends ConsumerWidget {
  const _LibrarySearchBar({required this.inAppBar});
  final bool inAppBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mangaListLoaded = ref.watch(libraryMangaListProvider).value != null;
    if (!mangaListLoaded) return const SizedBox.shrink();

    final query = ref.watch(libraryQueryProvider) ?? '';
    final field = SearchField(
      initialText: query,
      hintText: context.l10n.searchLibraryHint,
      onChanged: (val) => ref.read(libraryQueryProvider.notifier).update(val),
      onClose: () => ref.read(libraryQueryProvider.notifier).update(''),
      autofocus: false,
      actions: [
        IconButton(
          icon: const Icon(FluentIcons.question_circle_24_regular),
          tooltip: context.l10n.searchTips,
          onPressed: () => showSearchTips(context),
        ),
      ],
      highlightDsl: true,
      hintBehavior: SearchFieldHintBehavior.forceHint,
    );

    return inAppBar
        ? field
        : Padding(
            padding: const EdgeInsets.fromLTRB(11, 0, 11, 4),
            child: field,
          );
  }
}

class _SliverFixedHeaderDelegate extends SliverPersistentHeaderDelegate {
  _SliverFixedHeaderDelegate({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: child,
    );
  }

  @override
  bool shouldRebuild(_SliverFixedHeaderDelegate oldDelegate) =>
      height != oldDelegate.height || child != oldDelegate.child;
}

/// The library below a see-through title bar: banners and the category
/// track float under the bar, and covers start below them at rest but
/// scroll on behind all of it.
class _SeeThroughLibraryBody extends ConsumerStatefulWidget {
  const _SeeThroughLibraryBody({
    required this.banners,
    required this.header,
    required this.body,
  });

  final List<Widget> banners;
  final Widget? header;
  final Widget body;

  @override
  ConsumerState<_SeeThroughLibraryBody> createState() =>
      _SeeThroughLibraryBodyState();
}

class _SeeThroughLibraryBodyState
    extends ConsumerState<_SeeThroughLibraryBody> {
  double _overlay = 0;
  double _banners = 0;

  /// How far covers have gone under the bar, 0 to 1.
  final _covered = ValueNotifier<double>(0);

  @override
  void dispose() {
    _covered.dispose();
    super.dispose();
  }

  /// Full over the status bar, thinning out down to the middle of the
  /// category tabs (or just below the title's buttons, without them).
  double _blurHeight(double bar, {required bool tabsShown}) {
    final tabs = tabsShown ? _overlay - _banners : 0;
    final toolbar = AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight;
    return ScrollUnderScaffold.blurOf(
      statusBar: MediaQuery.paddingOf(context).top,
      end: tabs > 0 ? bar + _banners + tabs / 2 : bar - toolbar / 2 + 32,
    ).height;
  }

  @override
  Widget build(BuildContext context) {
    // The Scaffold pads the body by the bar it extends under.
    final bar = MediaQuery.paddingOf(context).top;
    // Covers start 12pt below the category tabs (the tabs pad 2 themselves).
    final gap = widget.header == null ? 0.0 : 10.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            final metrics = notification.metrics;
            if (metrics.axis == Axis.vertical) {
              _covered.value = (metrics.extentBefore / 72).clamp(0.0, 1.0);
            }
            return false;
          },
          child: LibraryCoverInset(
            inset: bar + _overlay + gap,
            child: widget.body,
          ),
        ),
        // Covers blur out under the title and the category tabs, as on a
        // source page; the blur is gone a little below the tabs.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: HeaderBlurHeight(
              away: _libraryTabsAway(context, ref),
              shown: _blurHeight(bar, tabsShown: true),
              without: _blurHeight(bar, tabsShown: false),
              builder: (height) => ValueListenableBuilder<double>(
                valueListenable: _covered,
                builder: (context, covered, _) => covered < .02
                    ? const SizedBox.shrink()
                    : ScrollEdgeBlur(
                        covered: covered,
                        height: height,
                        fade: ScrollUnderScaffold.edgeFade,
                        tint: context.theme.scaffoldBackgroundColor,
                        tintStrength: .3,
                      ),
              ),
            ),
          ),
        ),
        // A shown banner is solid, so covers pass behind the title and
        // the banner together rather than peek out between them.
        if (_banners > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: bar + _banners,
            child: ColoredBox(color: context.theme.scaffoldBackgroundColor),
          ),
        Positioned(
          top: bar,
          left: 0,
          right: 0,
          child: _MeasureHeight(
            onHeight: (height) {
              if (mounted && height != _overlay) {
                setState(() => _overlay = height);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MeasureHeight(
                  onHeight: (height) {
                    if (mounted && height != _banners) {
                      setState(() => _banners = height);
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.banners,
                  ),
                ),
                ?widget.header,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Reports its child's height after each layout that changes it.
class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _reported) return;
    _reported = height;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(height));
  }
}
