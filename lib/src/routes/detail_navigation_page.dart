part of 'router_config.dart';

/// Fade sidebar-bearing pages on wide layouts to keep the sidebar visually still.
Page<void> detailNavigationPage(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  return _detailNavigationPage(
    context,
    state,
    _DetailPageFrame(
      inSettingsWindow: SettingsPaneScope.maybeOf(context) != null,
      child: child,
    ),
  );
}

/// Moves the page from one frame to the other when the window's width changes,
/// as a folding phone's does. Built anew it lost its place in its list and
/// what was typed on it.
class _DetailPageFrame extends StatefulWidget {
  const _DetailPageFrame({required this.inSettingsWindow, required this.child});

  final bool inSettingsWindow;
  final Widget child;

  @override
  State<_DetailPageFrame> createState() => _DetailPageFrameState();
}

class _DetailPageFrameState extends State<_DetailPageFrame> {
  final _pageKey = GlobalKey();

  @override
  Widget build(BuildContext context) => StaysWhilePageLeaves(
    child: widget.inSettingsWindow
        ? SettingsWindowPageBody(pageKey: _pageKey, child: widget.child)
        : DetailNavigationShellScreen(
            child: KeyedSubtree(key: _pageKey, child: widget.child),
          ),
  );
}

/// Outer shell pages also fade because their sidebars move with the page.
Page<void> navigationShellPage(
  BuildContext context,
  GoRouterState state,
  Widget shell,
) {
  return _detailNavigationPage(context, state, shell);
}

/// Fade the shell itself; inner pushes leave its sidebar outside the animation.
Page<void> detailNavigationShellPage(
  BuildContext context,
  GoRouterState state,
  Widget navigator,
) {
  return _detailNavigationPage(
    context,
    state,
    DetailNavigationShellScreen(framed: false, child: navigator),
  );
}

/// Each detail-shell page carries its own frame to keep its layout mid-transition.
abstract class DetailShellRouteData extends GoRouteData {
  const DetailShellRouteData();

  /// True for a page that keeps its own content clear of the sensor housing.
  bool get edgeToEdge => false;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      MaterialPage<void>(
        key: state.pageKey,
        name: state.name ?? state.path,
        arguments: <String, String>{
          ...state.pathParameters,
          ...state.uri.queryParameters,
        },
        restorationId: state.pageKey.value,
        child: edgeToEdge
            ? SideFrame(
                edgeToEdge: true,
                child: DesktopPageFrame(child: build(context, state)),
              )
            : PhonePageFrame(
                child: DesktopPageFrame(child: build(context, state)),
              ),
      );
}

Page<void> _detailNavigationPage(
  BuildContext context,
  GoRouterState state,
  Widget pageChild,
) {
  // Keep page type and key independent of width so resizing preserves route identity.
  final tablet = context.windowSizeClass >= WindowSizeClass.medium;
  final reduceMotion = context.reduceMotion;
  final platformBuilder = _platformTransitionBuilder(context);
  final Duration duration = reduceMotion
      ? Duration.zero
      : tablet
      ? const Duration(milliseconds: 150)
      : platformBuilder.transitionDuration;
  final Duration reverseDuration = reduceMotion
      ? Duration.zero
      : tablet
      ? const Duration(milliseconds: 150)
      : platformBuilder.reverseTransitionDuration;
  return CustomTransitionPage(
    key: state.pageKey,
    child: pageChild,
    transitionDuration: duration,
    reverseTransitionDuration: reverseDuration,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (tablet) {
        if (reduceMotion) {
          return ReducedRouteTransition(animation: animation, child: child);
        }
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
      }
      final route = ModalRoute.of(context);
      if (route is PageRoute) {
        return Theme.of(context).pageTransitionsTheme.buildTransitions(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        );
      }
      return child;
    },
  );
}

PageTransitionsBuilder _platformTransitionBuilder(BuildContext context) {
  final theme = Theme.of(context);
  return theme.pageTransitionsTheme.builders[theme.platform] ??
      switch (theme.platform) {
        TargetPlatform.iOS ||
        TargetPlatform.macOS => const CupertinoPageTransitionsBuilder(),
        _ => const ZoomPageTransitionsBuilder(),
      };
}
