part of '../router_config.dart';

class MangaRoute extends DetailShellRouteData with $MangaRoute {
  const MangaRoute({required this.mangaId, this.categoryId});
  final int mangaId;
  final int? categoryId;

  @override
  bool get edgeToEdge => true;

  // Its own state for each series: another one may take the page's place.
  @override
  Widget build(BuildContext context, GoRouterState state) => MangaDetailsScreen(
    key: ValueKey(mangaId),
    mangaId: mangaId,
    categoryId: categoryId,
  );
}

class RecommendsRoute extends DetailShellRouteData with $RecommendsRoute {
  const RecommendsRoute({required this.mangaId, this.mangaTitle});
  final int mangaId;
  final String? mangaTitle;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      RecommendsScreen(mangaId: mangaId, mangaTitle: mangaTitle);
}

class RecommendsBrowseRoute extends DetailShellRouteData
    with $RecommendsBrowseRoute {
  const RecommendsBrowseRoute({
    required this.mangaId,
    required this.providerName,
  });
  final int mangaId;
  final String providerName;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      RecommendsBrowseScreen(mangaId: mangaId, providerName: providerName);
}

class LibraryUpdateErrorsRoute extends DetailShellRouteData
    with $LibraryUpdateErrorsRoute {
  const LibraryUpdateErrorsRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const LibraryUpdateErrorsScreen();
}

class ReaderRoute extends GoRouteData with $ReaderRoute {
  const ReaderRoute({
    required this.mangaId,
    required this.chapterId,
    this.transVertical,
    this.toPrev,
    this.readerScanlatorGroup,
    this.showReaderLayoutAnimation = false,
    this.openAtEnd = false,
    this.openAt,
  });
  final int mangaId;
  final int chapterId;
  final bool? transVertical;
  final bool? toPrev;
  final String? readerScanlatorGroup;
  final bool showReaderLayoutAnimation;
  final bool openAtEnd;

  /// The page to open at, counted from 0, whatever was read.
  final int? openAt;

  static final $parentNavigatorKey = _quickOpenNavigatorKey;

  @override
  Page<void> buildPage(context, state) => pageWith(
    context,
    state.pageKey,
    ReaderGate(
      pages: ReaderScreen(
        mangaId: mangaId,
        chapterId: chapterId,
        readerScanlatorGroup: readerScanlatorGroup,
        showReaderLayoutAnimation: showReaderLayoutAnimation,
        openAtEnd: openAtEnd,
        openAt: openAt,
      ),
    ),
  );

  @visibleForTesting
  Page<void> pageWith(BuildContext context, LocalKey key, Widget reader) {
    final platform = _platformTransitionBuilder(context);
    // Swipe from the left edge to close, back to the series page.
    return ReaderSwipeBackPage(
      key: key,
      transitionDuration: _changesChapter
          ? const Duration(milliseconds: 300)
          : platform.transitionDuration,
      reverseTransitionDuration: platform.reverseTransitionDuration,
      transitionsBuilder: transitionsBuilder,
      child: reader,
    );
  }

  /// Takes the place of the chapter before it, instead of opening over a page.
  bool get _changesChapter => transVertical != null;

  @visibleForTesting
  Widget transitionsBuilder(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (context.reduceMotion) {
      return ReducedRouteTransition(animation: animation, child: child);
    }

    Offset offset = Offset.zero;
    offset += Offset(
      transVertical.ifNull() ? 0 : 1,
      transVertical.ifNull() ? 1 : 0,
    );
    if (toPrev.ifNull()) {
      offset *= -1;
    }

    // Closing always leads back to the page the reader was opened from.
    final changing =
        _changesChapter && animation.status != AnimationStatus.reverse;
    // A chapter slides over the one before it.
    final reader = ClipRect(
      child: SlideTransition(
        position: changing
            ? animation.drive(
                Tween(
                  begin: offset,
                  end: Offset.zero,
                ).chain(CurveTween(curve: Curves.easeOutCubic)),
              )
            : const AlwaysStoppedAnimation(Offset.zero),
        child: _ReaderBackground(child: child),
      ),
    );
    final route = ModalRoute.of(context);
    if (route is! PageRoute) return reader;
    // As every page comes and goes, with the one under it in sight.
    return Theme.of(context).pageTransitionsTheme.buildTransitions(
      route,
      context,
      changing ? kAlwaysCompleteAnimation : animation,
      kAlwaysDismissedAnimation,
      reader,
    );
  }
}

/// Moves along with the pages, so what they come over stays in sight.
class _ReaderBackground extends ConsumerWidget {
  const _ReaderBackground({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final background =
        ref.watch(readerBackgroundColorKeyProvider) ??
        DBKeys.readerBackgroundColor.initial;
    return ColoredBox(color: background.color(context), child: child);
  }
}

class GlobalSearchRoute extends DetailShellRouteData with $GlobalSearchRoute {
  const GlobalSearchRoute({
    this.query,
    this.fromSuggestion = false,
    this.everySource = false,
  });
  final String? query;
  final bool fromSuggestion;
  final bool everySource;

  @override
  Widget build(BuildContext context, GoRouterState state) => GlobalSearchScreen(
    key: ValueKey(query),
    initialQuery: query,
    fromSuggestion: fromSuggestion,
    everySource: everySource,
  );
}

class GlobalSearchSourceRoute extends DetailShellRouteData
    with $GlobalSearchSourceRoute {
  const GlobalSearchSourceRoute({required this.sourceId, this.query});
  final String sourceId;
  final String? query;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SourceMangaListScreen(
        key: ValueKey('$sourceId-${SourceType.SEARCH}'),
        sourceId: sourceId,
        sourceType: SourceType.SEARCH,
        initialQuery: query,
      );
}

/// The extension a series comes from, opened from the series page. It
/// stays above the tabs, so back returns to the series and Browse keeps
/// its own place; the Browse path switched the tab shell under the series
/// and left Browse blank.
class SeriesSourceRoute extends DetailShellRouteData with $SeriesSourceRoute {
  const SeriesSourceRoute({required this.sourceId});
  final String sourceId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SourceMangaListScreen(
        key: ValueKey('$sourceId-${SourceType.POPULAR}'),
        sourceId: sourceId,
        sourceType: SourceType.POPULAR,
      );
}

// A detail page like the series page, on the navigator above the tab shell,
// so its back button and back swipe work like theirs.
class UpcomingRoute extends DetailShellRouteData with $UpcomingRoute {
  const UpcomingRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const UpcomingScreen();
}

@TypedGoRoute<OnboardingRoute>(path: Routes.onboarding)
class OnboardingRoute extends GoRouteData with $OnboardingRoute {
  const OnboardingRoute();

  static final $parentNavigatorKey = rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const OnboardingScreen();
}
