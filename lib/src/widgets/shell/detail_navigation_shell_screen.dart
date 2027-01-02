import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/browse_center/presentation/browse/browse_reopened.dart';
import '../../features/settings/presentation/more/more_split_view.dart';
import '../../routes/router_config.dart';
import '../../utils/extensions/custom_extensions.dart';
import '../desktop/desktop_page_frame.dart';
import '../desktop/desktop_top_bar.dart';
import '../ios/apple_glass_capability.dart';
import '../ios/apple_glass_toolbar.dart';
import '../ios/side_bar.dart';
import 'big_screen_navigation_bar.dart';
import 'nav_tabs_preference.dart';
import 'top_tabs.dart';

/// A detail page's plain app bar with its back button.
///
/// Use this, or [detailNavigationBar] for a customised [AppBar], rather than
/// `AppBar(leading: detailNavigationBackButton(...))`.
PreferredSizeWidget detailNavigationAppBar(
  BuildContext context, {
  required Widget title,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
}) {
  final toolbarHeight = AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight;
  return PreferredSize(
    preferredSize: Size.fromHeight(
      toolbarHeight + (bottom?.preferredSize.height ?? 0),
    ),
    child: detailNavigationBar(
      context,
      (leading) => AppBar(
        leading: leading,
        title: title,
        actions: actions,
        bottom: bottom,
      ),
    ),
  );
}

/// Builds [buildBar] with the page's back button as its leading widget.
///
/// The native glass back button hides any Flutter content painted after it,
/// such as the title, actions and a bottom tab bar. On glass the bar is
/// built with an empty leading slot and the button is laid over it last.
/// Pass [back] for a button that does something other than pop the route,
/// such as one from [detailBackButton].
Widget detailNavigationBar(
  BuildContext context,
  AppBar Function(Widget? leading) buildBar, {
  Widget? back,
}) {
  back ??= detailNavigationBackButton(context);
  if (SideControls.aside(context)) {
    return SideAppBar(buildBar(null), leading: back);
  }
  if (back == null || !supportsAppleGlass(context)) return buildBar(back);

  final bar = buildBar(const SizedBox.shrink());
  final theme = AppBarTheme.of(context);
  return Stack(
    children: [
      bar,
      Positioned.fill(
        child: SafeArea(
          bottom: false,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: bar.leadingWidth ?? theme.leadingWidth ?? kToolbarHeight,
              height:
                  bar.toolbarHeight ?? theme.toolbarHeight ?? kToolbarHeight,
              child: back,
            ),
          ),
        ),
      ),
    ],
  );
}

/// The glass back button detail pages use, running [onPressed].
Widget detailBackButton(VoidCallback onPressed) => Builder(
  builder: (context) {
    // An iPad's top bar follows iPadOS: a round button with a chevron, glass
    // when glass is on, never the Material arrow.
    final wide = context.usesTopTabBar;
    final button = AppleGlassToolbarButton(
      id: 'back',
      symbol: 'chevron.backward',
      label: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: onPressed,
      wide: wide,
      fallback: wide
          ? RoundBackButton(onPressed: onPressed)
          : BackButton(onPressed: onPressed),
    );
    if (!supportsAppleGlass(context) || SideBarAxis.uprightOf(context)) {
      return button;
    }
    // Mirrors the trailing actions' margin so both edges line up.
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: kAppleGlassBarInset),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        child: button,
      ),
    );
  },
);

/// A back button shaped like the iPadOS one, for where glass is off or not
/// there: a 44pt round button with a chevron, in a 48pt box like the glass one.
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: Center(
      child: IconButton(
        onPressed: onPressed,
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        style: IconButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          fixedSize: const Size.square(44),
          minimumSize: const Size.square(44),
          padding: EdgeInsets.zero,
          shape: const CircleBorder(),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
      ),
    ),
  );
}

/// Shell ModalRoute.canPop misses outer pages; consult GoRouter for back navigation.
Widget? detailNavigationBackButton(BuildContext context) {
  const back = detailBackButton;
  // More on a wide screen: the list beside its first page is the way back.
  if (isFirstMorePanePage(context)) return null;
  // A page pushed as a plain route (Sync, Advanced) is unknown to GoRouter,
  // which would answer for the tab below it and show no button at all.
  final route = ModalRoute.of(context);
  if (route != null && route.settings is! Page && route.canPop) {
    // Pressed twice, it must not close the page under this one too.
    return back(() {
      if (route.isCurrent) Navigator.of(context).maybePop();
    });
  }
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    final navigator = Navigator.of(context);
    return navigator.canPop() ? back(navigator.maybePop) : null;
  }
  (List<RouteMatch>, ShellRouteBase?) flatten() {
    final goMatches = <RouteMatch>[];
    ShellRouteBase? shell;
    void collect(List<RouteMatchBase> matches) {
      for (final match in matches) {
        if (match is ShellRouteMatch) {
          shell = match.route;
          collect(match.matches);
        } else if (match is RouteMatch) {
          goMatches.add(match);
        }
      }
    }

    collect(router.routerDelegate.currentConfiguration.matches);
    return (goMatches, shell);
  }

  Future<void> press() async {
    // Let the shell PopScope handle selection before falling back to GoRouter at its root.
    if (router.canPop()) {
      if (!await Navigator.of(context).maybePop()) router.pop();
      return;
    }
    final matches = flatten();
    if (matches.$1.length > 1) {
      router.go(matches.$1[matches.$1.length - 2].matchedLocation);
      return;
    }
    const LibraryRoute(categoryId: 0).go(context);
  }

  final current = flatten();
  if (current.$1.length == 1 && current.$2 is StatefulShellRoute) return null;
  return back(press);
}

/// Keeps a page clear of the sensor housing on a phone on its side.
class PhonePageFrame extends StatelessWidget {
  const PhonePageFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: SideFrame(child: SafeArea(top: false, bottom: false, child: child)),
  );
}

class DetailNavigationShellScreen extends ConsumerWidget {
  const DetailNavigationShellScreen({
    super.key,
    this.framed = true,
    required this.child,
  });

  /// False when [child] is a navigator whose pages bring their own frames.
  final bool framed;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (context.windowSizeClass == WindowSizeClass.compact) {
      return framed ? PhonePageFrame(child: child) : child;
    }

    final shell = ref.read(navigationShellStateProvider).shell;
    final selectedIndex = shell?.currentIndex ?? 0;
    void goToBranch(int index) {
      // Back to the tab shell first. Pages pushed as plain routes (Sync,
      // Local settings) are not GoRouter's, so a branch change alone left them
      // on top of the new tab, also under a GoRouter page opened from them.
      detailNavigator(context).popUntil((route) => route.isFirst);
      // Browse opens on Sources, not the Extensions or Migrate tab left open.
      if (index == AppTab.browse.branch && index != selectedIndex) {
        browseReopened.value++;
        const BrowseSourceRoute().go(context);
        return;
      }
      if (shell != null) {
        shell.goBranch(index, initialLocation: index == selectedIndex);
        return;
      }
      switch (index) {
        case 0:
          const LibraryRoute(categoryId: 0).go(context);
        case 1:
          const UpdatesRoute().go(context);
        case 2:
          const HistoryTabRoute().go(context);
        case 3:
          const BrowseSourceRoute().go(context);
        case 4:
          const DownloadsRoute().go(context);
        case 5:
          const MoreRoute().go(context);
      }
    }

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SideFrame(
        tabs: SideTabs.wide(
          selectedBranch: selectedIndex,
          onSelected: goToBranch,
        ),
        child: SafeArea(
          child: Column(
            children: [
              if (context.usesTopTabBar && SideBar.maybeOf(context) == null)
                WideTopTabs(
                  selectedBranch: selectedIndex,
                  onSelected: goToBranch,
                ),
              if (showsMergedTopBar(context)) const DesktopTopBar(),
              // Move the keyed body across breakpoints without remounting scroll, focus or drafts.
              Expanded(
                key: const ValueKey('shellBody'),
                child: Row(
                  children: [
                    if (!context.usesTopTabBar)
                      BigScreenNavigationBar(
                        selectedIndex: selectedIndex,
                        onDestinationSelected: goToBranch,
                      ),
                    Expanded(
                      child: Scaffold(
                        body: framed ? DesktopPageFrame(child: child) : child,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
