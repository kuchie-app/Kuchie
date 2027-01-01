import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/presentation/sign_in_again.dart';
import '../features/sync/controller/series_sides.dart';
import '../features/sync/controller/server_mode.dart';
import '../features/sync/controller/sync_scheduler.dart';
import '../widgets/selection_action_bar.dart';
import '../widgets/shell/nav_tabs_preference.dart';
import 'navigation.dart';
import 'router_config.dart';

/// What the page on top does when the server's screens and this iPhone's
/// copy change places.
enum ModePage {
  /// A tab, which fills from the other side where it is.
  tab,

  /// A list both sides have, over the tabs. It does the same.
  both,

  /// The same page on both sides, like most settings.
  shared,

  /// The server's own settings, empty while it is silent.
  server,

  /// A series' page: the other side has the series under its own number.
  series,

  /// A list or search of one side's series; none opens on the other side.
  list;

  static ModePage of(String location) => switch (Uri.parse(
    location,
  ).pathSegments) {
    ['library', _] ||
    [
      'updates' ||
          'history' ||
          'source' ||
          'extension' ||
          'migrate' ||
          'downloads' ||
          'more',
    ] => tab,
    ['library-duplicates' || 'library-update-errors' || 'upcoming'] ||
    ['more', 'history' || 'downloads'] ||
    ['more', 'settings', 'library', 'duplicates'] => both,
    ['manga', _] => series,
    ['more', 'account', ...] ||
    ['more', 'settings', 'server' || 'backup' || 'downloads', ...] => server,
    ['more', ...] || ['local-appearance' || 'local-reader-settings'] => shared,
    _ => list,
  };
}

/// Changes the screens from the server's to this iPhone's copy and back. When
/// only the server's answers changed, the reader stays where they were.
class ModePages {
  ModePages(this._ref);

  final Ref _ref;

  GoRouter get _router => _ref.read(routerConfigProvider);

  SeriesSides get _sides => _ref.read(seriesSidesProvider);

  RouteMatchList get _stack => _router.routerDelegate.currentConfiguration;

  /// Whether the server's screens would close what is open on this iPhone's
  /// copy, or not know yet what was just read there.
  bool get holdsReturn {
    final stack = _stack;
    if (stack.isEmpty) return false;
    if (_ref.read(syncSchedulerProvider.exists) &&
        _ref.read(syncSchedulerProvider).readGoesOut) {
      return true;
    }
    final top = stack.last.matchedLocation;
    return switch (ModePage.of(top)) {
      ModePage.list => true,
      // One only the server reads comes alive at once.
      ModePage.series when !_sides.needsServer(_seriesNumber(top)) => true,
      final page => selectionBarsShown.value > 0 || _covered(page),
    };
  }

  /// The screens now show the server's library, or this iPhone's.
  Future<void> switched({required bool toServer}) async {
    int? series;
    // Connecting and disconnecting start afresh on the tab.
    if (_ref.read(serverModeProvider.notifier).byAnswer && _stack.isNotEmpty) {
      final top = _stack.last;
      switch (ModePage.of(top.matchedLocation)) {
        case ModePage.shared:
          return _close((route) => route is PopupRoute);
        case ModePage.server when toServer:
          return;
        case ModePage.both:
          return _close((route) => route.settings is! Page);
        case ModePage.series:
          final open = _seriesNumber(top.matchedLocation);
          series = await _sides.find(open, onServer: toServer);
          // Switched again meanwhile: that one sees to the page.
          if (_ref.read(serverModeProvider) != toServer) return;
          if (_stack.lastOrNull != top) {
            series = null;
          } else if (series == open) {
            return;
          }
        case ModePage.tab || ModePage.server || ModePage.list:
      }
    }
    if (series == null) {
      // Both modes share one shell, so pages pushed by hand in one (Sync, the
      // connect flow) would still be open in the other's tabs.
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeOnTabs());
      _router.go(_tab(toServer: toServer));
      return;
    }
    _closeOnTabs();
    final location = MangaRoute(mangaId: series).location;
    final top = _stack.last;
    final under = _stack.remove(top);
    if (under.isNotEmpty &&
        ModePage.of(under.last.matchedLocation) == ModePage.tab) {
      // In place, without a page sliding in.
      _close((route) => route.settings is! Page && route is! TypingPageRoute);
      if (top is ImperativeRouteMatch) top.complete();
      unawaited(_router.replace<void>(location));
      return;
    }
    // Between the tab and the series lies a list of the side left behind.
    _router.go(_tab(toServer: toServer));
    unawaited(_router.push<void>(location));
  }

  /// The tab that is open, as the side shown now opens it. Going to Library
  /// threw away the last-opened tab each launch, once the server check
  /// finished.
  String _tab({required bool toServer}) {
    final branch = _ref.read(navigationShellStateProvider).shell?.currentIndex;
    final section = AppTab.values
        .where((tab) => tab.branch == branch)
        .firstOrNull
        ?.name;
    // Extensions and Migrate lie beside Sources in Browse, on both sides.
    if (section == AppTab.browse.name &&
        _ref.read(serverModeProvider.notifier).byAnswer &&
        _stack.isNotEmpty) {
      final open = _stack.uri.path;
      if (ModePage.of(open) == ModePage.tab) return open;
    }
    return toServer
        ? serverCollectionLocation(section)
        : localCollectionLocation(section);
  }

  int _seriesNumber(String location) =>
      int.tryParse(Uri.parse(location).pathSegments.last) ?? 0;

  /// The navigators from the one over everything down to the top page's own.
  Iterable<NavigatorState> get _navigators sync* {
    if (_router.routerDelegate.navigatorKey.currentState case final root?) {
      yield root;
    }
    var match = _stack.matches.lastOrNull;
    while (match is ShellRouteMatch) {
      if (match.navigatorKey.currentState case final navigator?) {
        yield navigator;
      }
      match = match.matches.last;
    }
  }

  /// Whether a dialog, a sheet or a page pushed by hand lies over the top
  /// page. Those over the tabs' own shell (General, Sync) don't count: they
  /// show the same on both sides, and stay.
  bool _covered(ModePage page) {
    final overTabs = page == ModePage.tab ? _stack.matches.lastOrNull : null;
    for (final navigator in _navigators) {
      Route<dynamic>? top;
      // Only looks: the first route it is shown ends it.
      navigator.popUntil((route) {
        top = route;
        return true;
      });
      if (top is PopupRoute) return true;
      if (top == null || top!.settings is Page) continue;
      if (overTabs is ShellRouteMatch &&
          overTabs.navigatorKey.currentState == navigator) {
        continue;
      }
      return true;
    }
    return false;
  }

  /// The sheet to sign in again asks the same over either side.
  bool _stays(Route<dynamic> route) => route.settings == signInAgainRoute;

  /// Closes the routes on top of the page that is open while they are [such].
  void _close(bool Function(Route<dynamic> route) such) {
    for (final navigator in _navigators.toList()) {
      navigator.popUntil(
        (route) => route.isFirst || _stays(route) || !such(route),
      );
    }
  }

  /// Closes the pages pushed outside the router on every tab, leaving each
  /// tab's routed pages.
  void _closeOnTabs() {
    final shell = _ref.read(navigationShellStateProvider).shell;
    for (final navigator in [
      _router.routerDelegate.navigatorKey.currentState,
      for (final branch
          in shell?.route.branches ?? const <StatefulShellBranch>[])
        branch.navigatorKey.currentState,
    ]) {
      navigator?.popUntil((route) => route.settings is Page || _stays(route));
    }
  }
}

final modePagesProvider = Provider<ModePages>(ModePages.new);
