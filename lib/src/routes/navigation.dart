// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/sync/controller/series_sides.dart';
import '../widgets/shell/detail_navigation_shell_screen.dart';
import 'back_order.dart';
import 'router_config.dart';

/// A page opened without go_router. It gets the frame go_router's pages have,
/// so it too stays clear of what the phone keeps at a side of the screen.
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({required super.builder});

  @override
  Widget buildContent(BuildContext context) => StaysWhilePageLeaves(
    child: PhonePageFrame(child: super.buildContent(context)),
  );
}

/// A page the reader types on, over a series' page. It stays when the screens
/// go from the server's to this iPhone's copy, so what was typed isn't lost;
/// it saves with [SeriesSides.current].
class TypingPageRoute<T> extends AppPageRoute<T> {
  TypingPageRoute({required super.builder});
}

/// Over the reader, its own series' page replaces the reader, so that page
/// is not stacked twice. Another series (a suggestion at the end) opens on
/// top, so back returns to the suggestions.
Future<T?> pushDetailPage<T extends Object?>(
  BuildContext context,
  String location,
) {
  final router = GoRouter.of(context);
  final configuration = router.routerDelegate.currentConfiguration;
  final top = configuration.last;
  if (top.route.path == Routes.reader &&
      !opensAnotherSeries(location, configuration.pathParameters['mangaId'])) {
    if (top is ImperativeRouteMatch) top.complete();
    return router.pushReplacement<T>(location);
  }
  return router.push<T>(location);
}

/// Push global search so replacing the stack cannot discard its return route.
void openGlobalSearch(
  BuildContext context, {
  String? query,
  bool fromSuggestion = false,
  bool everySource = false,
}) => pushDetailPage(
  context,
  GlobalSearchRoute(
    query: query,
    fromSuggestion: fromSuggestion,
    everySource: everySource,
  ).location,
);

/// Whether [location] is the page, or the suggestions, of a series other
/// than [readerMangaId].
@visibleForTesting
bool opensAnotherSeries(String location, String? readerMangaId) {
  final segments = Uri.parse(location).pathSegments;
  if (segments.length != 2) return false;
  if (segments.first != 'manga' && segments.first != 'recommends') {
    return false;
  }
  return segments.last != readerMangaId;
}
