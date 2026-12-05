part of '../router_config.dart';

class DownloadsBranch extends StatefulShellBranchData {
  const DownloadsBranch();
}

class DownloadsRoute extends GoRouteData with $DownloadsRoute {
  const DownloadsRoute();
  @override
  Widget build(context, state) => _downloadsScreen(context, state);
}

/// Downloads opened from More: a page over the tabs with a back button to
/// More, whether or not Downloads is also one of the tabs.
class MoreDownloadsRoute extends GoRouteData with $MoreDownloadsRoute {
  const MoreDownloadsRoute();

  static final $parentNavigatorKey = _quickOpenNavigatorKey;

  @override
  Widget build(context, state) => DetailNavigationShellScreen(
    child: _downloadsScreen(context, state, standalone: true),
  );

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      detailNavigationPage(
        context,
        state,
        _downloadsScreen(context, state, standalone: true),
      );
}

Widget _downloadsScreen(
  BuildContext context,
  GoRouterState state, {
  bool standalone = false,
}) {
  final query = state.uri.queryParameters;
  final local = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(localLibraryActiveProvider);
  final key = query['open'] == null ? null : ValueKey(query['open']);
  // Local mode: the chapters being saved on this iPhone.
  if (local) return LocalDownloadsScreen(key: key, standalone: standalone);
  return DownloadsScreen(key: key, openOnDevice: query['tab'] == 'device');
}
