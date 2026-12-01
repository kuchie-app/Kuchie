part of '../router_config.dart';

class DownloadsBranch extends StatefulShellBranchData {
  const DownloadsBranch();
}

class DownloadsRoute extends GoRouteData with $DownloadsRoute {
  const DownloadsRoute();
  @override
  Widget build(context, state) {
    final query = state.uri.queryParameters;
    final local = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(localLibraryActiveProvider);
    // Local mode: the chapters being saved on this iPhone.
    if (local) {
      return LocalDownloadsScreen(
        key: query['open'] == null ? null : ValueKey(query['open']),
      );
    }
    final onDevice = query['tab'] == 'device';
    return DownloadsScreen(
      key: query['open'] == null ? null : ValueKey(query['open']),
      openOnDevice: onDevice,
    );
  }
}
