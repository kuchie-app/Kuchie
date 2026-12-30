import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../constants/navigation_bar_data.dart';
import '../../features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import '../../features/offline/data/offline_nav_status.dart';
import '../../utils/extensions/custom_extensions.dart';
import '../ios/apple_glass_segments.dart';
import 'nav_badges.dart';
import 'nav_tabs_preference.dart';

/// Hands the shell's tabs to the pages below, which show them in their own
/// app bar instead of a title. A page that needs the bar, to search or to
/// select, takes it over without the shell having to know.
class TopTabsScope extends InheritedWidget {
  const TopTabsScope({super.key, required this.tabs, required super.child});

  /// Null while the tabs are at the bottom.
  final TopTabs? tabs;

  static TopTabs? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TopTabsScope>()?.tabs;

  @override
  bool updateShouldNotify(TopTabsScope oldWidget) => oldWidget.tabs != tabs;
}

/// The shell's tabs as one pill, for a phone on its side.
class TopTabs extends ConsumerWidget {
  const TopTabs({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<NavigationBarData> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extensionUpdates =
        ref.watch(extensionUpdateBadgeCountProvider).value ?? 0;
    final downloadsPaused = ref.watch(downloadsPausedBadgeProvider);
    final labels = [for (final tab in tabs) tab.label(context)];
    final iconsOnly = labels.every((label) => label.isEmpty);
    return AppleGlassSegments(
      labels: labels,
      symbols: [
        if (iconsOnly)
          for (final tab in tabs) tab.symbol,
      ],
      counts: [
        for (final tab in tabs)
          tab.motion == NavMotion.browse && extensionUpdates > 0
              ? extensionUpdates
              : null,
      ],
      alertCounts: true,
      selectedIndex: selectedIndex,
      onSelected: onSelected,
      scrollable: true,
      hug: true,
      // The app bar already keeps its distance.
      margin: 0,
      selectedColor: context.colorScheme.primary,
      fallback: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        // One pill like the glass control, the selected tab filled.
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: context.colorScheme.surfaceContainerHigh,
              shape: const StadiumBorder(),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, tab) in tabs.indexed)
                    Semantics(
                      selected: index == selectedIndex,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: const StadiumBorder(),
                          backgroundColor: index == selectedIndex
                              ? context.colorScheme.primary.withValues(
                                  alpha: 0.16,
                                )
                              : null,
                          foregroundColor: index == selectedIndex
                              ? context.colorScheme.primary
                              : context.colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => onSelected(index),
                        child: _label(
                          tab,
                          iconsOnly ? null : labels[index],
                          downloadsPaused,
                          extensionUpdates,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The shell's tabs as icons in the strip beside the page, for an iPhone Duo.
/// Phones show the tabs of Settings, the open Duo all of them, as an iPad.
class SideTabs extends ConsumerWidget implements PreferredSizeWidget {
  const SideTabs({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    this.visible = true,
  });

  /// Every branch, in route order, for a screen as wide as an iPad's.
  factory SideTabs.wide({
    required int selectedBranch,
    required ValueChanged<int> onSelected,
  }) => SideTabs(
    tabs: WideTopTabs._byBranch,
    selectedIndex: WideTopTabs._byBranch.indexWhere(
      (tab) => tab.branch == selectedBranch,
    ),
    onSelected: (index) => onSelected(WideTopTabs._byBranch[index].branch),
  );

  final List<AppTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Hidden tabs leave their room to the page's buttons.
  final bool visible;

  /// 44pt each inside the 2pt edge of the glass.
  @override
  Size get preferredSize => Size(48, visible ? 4 + 44.0 * tabs.length : 0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extensionUpdates =
        ref.watch(extensionUpdateBadgeCountProvider).value ?? 0;
    final downloadsPaused = ref.watch(downloadsPausedBadgeProvider);
    final data = [for (final tab in tabs) navTabData(tab, labels: true)];
    final scheme = context.colorScheme;
    final segments = AppleGlassSegments(
      upright: true,
      labels: [for (final tab in data) tab.label(context)],
      symbols: [for (final tab in data) tab.symbol],
      counts: [
        for (final tab in data)
          tab.motion == NavMotion.browse && extensionUpdates > 0
              ? extensionUpdates
              : null,
      ],
      alertCounts: true,
      selectedIndex: selectedIndex,
      onSelected: onSelected,
      selectedColor: scheme.primary,
      fallback: PreferredSize(
        preferredSize: Size(48, 4 + 44.0 * data.length),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: scheme.surfaceContainerHigh,
              shape: const StadiumBorder(),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, tab) in data.indexed)
                  Semantics(
                    selected: index == selectedIndex,
                    child: IconButton(
                      tooltip: tab.label(context),
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(44),
                        minimumSize: const Size.square(44),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: index == selectedIndex
                            ? scheme.primary.withValues(alpha: 0.16)
                            : null,
                        foregroundColor: index == selectedIndex
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      onPressed: () => onSelected(index),
                      icon: badgedNavIcon(
                        Icon(
                          index == selectedIndex ? tab.activeIcon : tab.icon,
                        ),
                        tab,
                        downloadsPaused,
                        extensionUpdates,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return Visibility(visible: visible, maintainState: true, child: segments);
  }
}

/// A tab's icon, or its label with any badge after it rather than over the
/// text.
Widget _label(
  NavigationBarData tab,
  String? label,
  bool downloadsPaused,
  int extensionUpdates,
) {
  if (label == null) {
    return badgedNavIcon(
      Icon(tab.icon),
      tab,
      downloadsPaused,
      extensionUpdates,
    );
  }
  final badge = badgedNavIcon(
    const SizedBox.shrink(),
    tab,
    downloadsPaused,
    extensionUpdates,
  );
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label),
      if (badge is Badge) ...[
        const SizedBox(width: 6),
        Badge(label: badge.label),
      ],
    ],
  );
}

/// The shell's tabs above the page on an iPad, where wide screens otherwise
/// have a sidebar. Every branch, in route order, like the sidebar.
class WideTopTabs extends ConsumerWidget {
  const WideTopTabs({
    super.key,
    required this.selectedBranch,
    required this.onSelected,
  });

  final int selectedBranch;

  /// Called with the branch to go to.
  final ValueChanged<int> onSelected;

  static final _byBranch = [...AppTab.values]
    ..sort((a, b) => a.branch.compareTo(b.branch));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = ref.watch(navTabsProvider.select((tabs) => tabs.labels));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Center(
        child: TopTabs(
          tabs: [for (final tab in _byBranch) navTabData(tab, labels: labels)],
          selectedIndex: _byBranch.indexWhere(
            (tab) => tab.branch == selectedBranch,
          ),
          onSelected: (index) => onSelected(_byBranch[index].branch),
        ),
      ),
    );
  }
}
