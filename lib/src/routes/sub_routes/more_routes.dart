part of '../router_config.dart';

class MoreBranch extends StatefulShellBranchData {
  const MoreBranch();
}

class MoreRoute extends GoRouteData with $MoreRoute {
  const MoreRoute();
  @override
  Page<void> buildPage(context, state) => NoTransitionPage(
    child: Consumer(
      // Local mode: this iPhone's settings.
      builder: (context, ref, _) {
        final list = ref.watch(localLibraryActiveProvider)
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

class AboutRoute extends GoRouteData with $AboutRoute {
  const AboutRoute();

  Widget get _screen => const AboutScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SettingsRoute extends GoRouteData with $SettingsRoute {
  const SettingsRoute();

  Widget get _screen => const SettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class LibrarySettingsRoute extends GoRouteData with $LibrarySettingsRoute {
  const LibrarySettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const LibrarySettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class EditCategoriesRoute extends GoRouteData with $EditCategoriesRoute {
  const EditCategoriesRoute();

  Widget get _screen => const EditCategoryScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ReaderSettingsRoute extends GoRouteData with $ReaderSettingsRoute {
  const ReaderSettingsRoute({this.section, this.highlight});

  /// Null opens the Reader page itself.
  final ReaderSettingsSection? section;

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen =>
      ReaderSettingsScreen(section: section, highlight: highlight);

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AppearanceSettingsRoute extends GoRouteData
    with $AppearanceSettingsRoute {
  const AppearanceSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const AppearanceScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class GeneralSettingsRoute extends GoRouteData with $GeneralSettingsRoute {
  const GeneralSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const GeneralScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class BrowseSettingsRoute extends GoRouteData with $BrowseSettingsRoute {
  const BrowseSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const BrowseSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ExtensionStoreRoute extends GoRouteData with $ExtensionStoreRoute {
  const ExtensionStoreRoute();

  Widget get _screen => const ExtensionStoreScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class BackupRoute extends GoRouteData with $BackupRoute {
  const BackupRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const BackupScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerSettingsRoute extends GoRouteData with $ServerSettingsRoute {
  const ServerSettingsRoute();

  Widget get _screen => const ServerScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerNetworkRoute extends GoRouteData with $ServerNetworkRoute {
  const ServerNetworkRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ServerNetworkScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerWebInterfaceRoute extends GoRouteData
    with $ServerWebInterfaceRoute {
  const ServerWebInterfaceRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ServerWebInterfaceScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerOpdsRoute extends GoRouteData with $ServerOpdsRoute {
  const ServerOpdsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ServerOpdsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerImagesRoute extends GoRouteData with $ServerImagesRoute {
  const ServerImagesRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ServerImagesScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerSignInRoute extends GoRouteData with $ServerSignInRoute {
  const ServerSignInRoute({this.highlight});

  final String? highlight;

  Widget get _screen => const ServerSignInScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerDatabaseRoute extends GoRouteData with $ServerDatabaseRoute {
  const ServerDatabaseRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ServerDatabaseScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ServerLogsRoute extends GoRouteData with $ServerLogsRoute {
  const ServerLogsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ServerLogsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SyncRoute extends GoRouteData with $SyncRoute {
  const SyncRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const SyncScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AdvancedRoute extends GoRouteData with $AdvancedRoute {
  const AdvancedRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const AdvancedScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ImageProcessingRoute extends GoRouteData with $ImageProcessingRoute {
  const ImageProcessingRoute({this.type = 'download'});

  /// Which conversion map the editor opens: `download` or `serve`.
  final String type;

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

class DownloadsSettingsRoute extends GoRouteData with $DownloadsSettingsRoute {
  const DownloadsSettingsRoute({this.highlight, this.tab});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  /// Kept for old links; the page no longer has tabs.
  final int? tab;

  Widget get _screen => const DownloadsSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class OfflineSettingsRoute extends GoRouteData with $OfflineSettingsRoute {
  const OfflineSettingsRoute();

  Widget get _screen => const OfflineSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class NotificationsSettingsRoute extends GoRouteData
    with $NotificationsSettingsRoute {
  const NotificationsSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const NotificationsSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ConnectionRoute extends GoRouteData with $ConnectionRoute {
  const ConnectionRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const ConnectionScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class TrackingSettingsRoute extends GoRouteData with $TrackingSettingsRoute {
  const TrackingSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const TrackingSettingsScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class SyncYomiSettingsRoute extends GoRouteData with $SyncYomiSettingsRoute {
  const SyncYomiSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const SyncScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class KoreaderSyncSettingsRoute extends GoRouteData
    with $KoreaderSyncSettingsRoute {
  const KoreaderSyncSettingsRoute({this.highlight});

  /// Scroll to and pulse the matching SettingsHighlightTarget; null skips highlighting.
  final String? highlight;

  Widget get _screen => const SyncScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class HotkeysSettingsRoute extends GoRouteData with $HotkeysSettingsRoute {
  const HotkeysSettingsRoute();

  Widget get _screen => const HotkeysSettingsScreen();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AccountRoute extends GoRouteData with $AccountRoute {
  const AccountRoute();

  Widget get _screen => const ConnectionScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class ManageUsersRoute extends GoRouteData with $ManageUsersRoute {
  const ManageUsersRoute();

  Widget get _screen => const ManageUsersScreen();

  @override
  Widget build(context, state) => DetailNavigationShellScreen(child: _screen);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, _screen);
}

class AccountCodesRoute extends GoRouteData with $AccountCodesRoute {
  const AccountCodesRoute();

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
    with $SettingsLibraryDuplicatesRoute {
  const SettingsLibraryDuplicatesRoute();

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(context, state, const LibraryDuplicatesScreen());
}
