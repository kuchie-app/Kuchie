part of '../router_config.dart';

class MoreBranch extends StatefulShellBranchData {
  const MoreBranch();
}

class MoreRoute extends GoRouteData with $MoreRoute {
  const MoreRoute();
  @override
  Page<void> buildPage(context, state) => NoTransitionPage(
    child: Consumer(
      // One More in both modes wherever Kuchie keeps its own library: a
      // connected server's own settings, downloads and backup sit on its
      // page under Sync. Elsewhere the server's settings.
      builder: (context, ref, _) {
        final list = supportsLocalCollection
            ? const LocalMoreScreen()
            : const MoreScreen();
        // An iPad, or an iPhone on its side: the list and its page side by
        // side, under the tabs.
        return moreSplitLayout(context) ? MoreSplitView(list: list) : list;
      },
    ),
  );
}

// Keep settings in the desktop window beneath the global-shortcut shell.

class AboutRoute extends GoRouteData with $AboutRoute, MorePaneRoute {
  const AboutRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const AboutScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SettingsRoute extends GoRouteData with $SettingsRoute, MorePaneRoute {
  const SettingsRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const SettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class LibrarySettingsRoute extends GoRouteData
    with $LibrarySettingsRoute, MorePaneRoute {
  const LibrarySettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const LibrarySettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class EditCategoriesRoute extends GoRouteData
    with $EditCategoriesRoute, MorePaneRoute {
  const EditCategoriesRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const EditCategoryScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ReaderSettingsRoute extends GoRouteData
    with $ReaderSettingsRoute, MorePaneRoute {
  const ReaderSettingsRoute({this.section, this.highlight});

  /// Null opens the Reader page itself.
  final ReaderSettingsSection? section;

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen =>
      ReaderSettingsScreen(section: section, highlight: highlight);

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AppearanceSettingsRoute extends GoRouteData
    with $AppearanceSettingsRoute, MorePaneRoute {
  const AppearanceSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const AppearanceScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class GeneralSettingsRoute extends GoRouteData
    with $GeneralSettingsRoute, MorePaneRoute {
  const GeneralSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const GeneralScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class BrowseSettingsRoute extends GoRouteData
    with $BrowseSettingsRoute, MorePaneRoute {
  const BrowseSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const BrowseSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ExtensionStoreRoute extends GoRouteData
    with $ExtensionStoreRoute, MorePaneRoute {
  const ExtensionStoreRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ExtensionStoreScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class BackupRoute extends GoRouteData with $BackupRoute, MorePaneRoute {
  const BackupRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const BackupScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerSettingsRoute extends GoRouteData
    with $ServerSettingsRoute, MorePaneRoute {
  const ServerSettingsRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerNetworkRoute extends GoRouteData
    with $ServerNetworkRoute, MorePaneRoute {
  const ServerNetworkRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerNetworkScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerWebInterfaceRoute extends GoRouteData
    with $ServerWebInterfaceRoute, MorePaneRoute {
  const ServerWebInterfaceRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerWebInterfaceScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerOpdsRoute extends GoRouteData with $ServerOpdsRoute, MorePaneRoute {
  const ServerOpdsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerOpdsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerImagesRoute extends GoRouteData
    with $ServerImagesRoute, MorePaneRoute {
  const ServerImagesRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerImagesScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerSignInRoute extends GoRouteData
    with $ServerSignInRoute, MorePaneRoute {
  const ServerSignInRoute({this.highlight});

  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerSignInScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerDatabaseRoute extends GoRouteData
    with $ServerDatabaseRoute, MorePaneRoute {
  const ServerDatabaseRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerDatabaseScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerLogsRoute extends GoRouteData with $ServerLogsRoute, MorePaneRoute {
  const ServerLogsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ServerLogsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SyncRoute extends GoRouteData with $SyncRoute, MorePaneRoute {
  const SyncRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const SyncScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AdvancedRoute extends GoRouteData with $AdvancedRoute, MorePaneRoute {
  const AdvancedRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const AdvancedScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ImageProcessingRoute extends GoRouteData
    with $ImageProcessingRoute, MorePaneRoute {
  const ImageProcessingRoute({this.type = 'download'});

  /// Which conversion map the editor opens: `download` or `serve`.
  final String type;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => ImageProcessingScreen(
    kind: type == 'serve'
        ? ImageProcessingKind.serve
        : ImageProcessingKind.download,
  );

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class DownloadsSettingsRoute extends GoRouteData
    with $DownloadsSettingsRoute, MorePaneRoute {
  const DownloadsSettingsRoute({this.highlight, this.tab});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  /// Kept for old links; the page no longer has tabs.
  final int? tab;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const DownloadsSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class OfflineSettingsRoute extends GoRouteData
    with $OfflineSettingsRoute, MorePaneRoute {
  const OfflineSettingsRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const OfflineSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class NotificationsSettingsRoute extends GoRouteData
    with $NotificationsSettingsRoute, MorePaneRoute {
  const NotificationsSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const NotificationsSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ConnectionRoute extends GoRouteData with $ConnectionRoute, MorePaneRoute {
  const ConnectionRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ConnectionScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class TrackingSettingsRoute extends GoRouteData
    with $TrackingSettingsRoute, MorePaneRoute {
  const TrackingSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const TrackingSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SyncYomiSettingsRoute extends GoRouteData
    with $SyncYomiSettingsRoute, MorePaneRoute {
  const SyncYomiSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const SyncScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class KoreaderSyncSettingsRoute extends GoRouteData
    with $KoreaderSyncSettingsRoute, MorePaneRoute {
  const KoreaderSyncSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const SyncScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class HotkeysSettingsRoute extends GoRouteData
    with $HotkeysSettingsRoute, MorePaneRoute {
  const HotkeysSettingsRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const HotkeysSettingsScreen();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AccountRoute extends GoRouteData with $AccountRoute, MorePaneRoute {
  const AccountRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ConnectionScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ManageUsersRoute extends GoRouteData
    with $ManageUsersRoute, MorePaneRoute {
  const ManageUsersRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const ManageUsersScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AccountCodesRoute extends GoRouteData
    with $AccountCodesRoute, MorePaneRoute {
  const AccountCodesRoute();

  @override
  Widget get morePaneScreen => _screen;

  Widget get _screen => const AccountCodesScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SettingsWindowShellRoute extends ShellRouteData {
  const SettingsWindowShellRoute();

  static final $parentNavigatorKey = _quickOpenNavigatorKey;

  @override
  Page<void> pageBuilder(context, state, navigator) {
    final window = SettingsWindow(child: navigator);
    // Below the window size the shell is just its pages. Slide it in like a
    // detail page: shown instantly, its first page had no back swipe.
    if (context.windowSizeClass < WindowSizeClass.expanded) {
      return _detailNavigationPage(context, state, window);
    }
    return CustomTransitionPage<void>(
      key: state.pageKey,
      opaque: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          child,
      child: window,
    );
  }
}

class SettingsLibraryDuplicatesRoute extends GoRouteData
    with $SettingsLibraryDuplicatesRoute, MorePaneRoute {
  const SettingsLibraryDuplicatesRoute();

  @override
  Widget get morePaneScreen => const LibraryDuplicatesScreen();

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, const LibraryDuplicatesScreen());
}
