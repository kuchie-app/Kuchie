import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/theme/brand.dart';
import '../pull_refresh_indicator.dart';
import '../shell/detail_navigation_shell_screen.dart';
import 'apple_glass_capability.dart';
import 'apple_glass_floating_header.dart';
import 'apple_glass_toolbar.dart';

/// A browse screen with a large title that scrolls up into the navigation
/// bar and a row of filters that stays pinned under it, as in iOS apps.
///
/// [body] scrolls behind the bar and the filters. It reads its top padding
/// from [AppleGlassFloatingHeader.insetOf], and must report scrolling through
/// [ScrollNotification]s at depth 0.
///
/// With [onRefresh], pulling the content down moves the title and filters
/// down with it and shows the refresh arrow above the title; letting go past
/// the threshold refreshes.
class CollapsingTitleScaffold extends StatefulWidget {
  const CollapsingTitleScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.below,
    required this.pinned,
    required this.actions,
    required this.body,
    this.onRefresh,
    this.barSearch,
  });

  /// Replaces the bar's back button, small title and actions while set: a
  /// search field across the bar, within the page margins.
  final Widget? barSearch;

  final Future<void> Function()? onRefresh;

  final String title;
  final String? subtitle;

  /// Shown under the subtitle and scrolled away with it, such as a search
  /// field or a status line.
  final Widget? below;

  /// Stays under the navigation bar once the title has scrolled away.
  final PreferredSizeWidget pinned;
  final List<Widget> actions;
  final Widget body;

  @override
  State<CollapsingTitleScaffold> createState() =>
      _CollapsingTitleScaffoldState();
}

class _CollapsingTitleScaffoldState extends State<CollapsingTitleScaffold> {
  /// Scroll position of the body; negative while it is pulled down.
  final _offset = ValueNotifier<double>(0);

  // A first-frame estimate for one title line and one subtitle line, so the
  // filters do not jump when the measured height arrives.
  double _headerHeight = 76;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final pixels = notification.metrics.pixels;
    if (notification.depth == 0) {
      // While pulling to refresh, the title and filters follow the content.
      _offset.value = widget.onRefresh == null ? math.max(0, pixels) : pixels;
    } else if (notification.depth == 1 &&
        widget.onRefresh != null &&
        _offset.value <= 0) {
      // An empty or error state scrolls on its own; follow only its pull.
      _offset.value = math.min(
        0,
        pixels - notification.metrics.minScrollExtent,
      );
    }
    return false;
  }

  void _onHeaderSize(Size size) {
    if (mounted && (size.height - _headerHeight).abs() > .5) {
      setState(() => _headerHeight = size.height);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final barBottom = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final pinnedHeight = widget.pinned.preferredSize.height;
    final inset = barBottom + _headerHeight + pinnedHeight + 8;
    final glass = supportsAppleGlass(context);
    final surface = theme.scaffoldBackgroundColor;

    final below = widget.below;
    final header = IgnorePointer(
      ignoring: below == null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              20,
              4,
              20,
              below == null ? 10 : 0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (widget.subtitle case final subtitle?)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          // Full width, on the same side margins as the pinned segments.
          if (below != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
              child: below,
            ),
        ],
      ),
    );

    final appBar = PreferredSize(
      preferredSize: const Size.fromHeight(kToolbarHeight),
      child: ValueListenableBuilder<double>(
        valueListenable: _offset,
        builder: (context, offset, _) {
          // The bar darkens as content slides under it; the small title
          // appears once most of the large one has gone.
          final covered = (offset / math.max(1, _headerHeight)).clamp(0.0, 1.0);
          final titleOpacity =
              ((offset - _headerHeight * .55) / (_headerHeight * .45)).clamp(
                0.0,
                1.0,
              );
          AppBar bar(Widget? leading) => AppBar(
            leading: widget.barSearch == null ? leading : null,
            automaticallyImplyLeading: widget.barSearch == null,
            centerTitle: widget.barSearch == null,
            titleSpacing: widget.barSearch == null
                ? null
                : kAppleGlassSearchBarSpacing,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            backgroundColor: glass
                ? Colors.transparent
                : Color.lerp(surface.withValues(alpha: 0), surface, covered),
            flexibleSpace: glass
                ? IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          // Light scrim only, for the status bar and title;
                          // the covers stay visible behind the bar.
                          colors: [
                            OnImage.shadow.withValues(alpha: .35 * covered),
                            OnImage.shadow.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  )
                : null,
            title:
                widget.barSearch ??
                Opacity(
                  opacity: titleOpacity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (widget.subtitle case final subtitle?)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
            actions: widget.barSearch == null ? widget.actions : null,
          );
          // The search replaces the back button too, so no glass button is
          // laid over it.
          return widget.barSearch != null
              ? bar(null)
              : detailNavigationBar(context, bar);
        },
      ),
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: appBar,
      body: _withPullToRefresh(
        barBottom,
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: Stack(
            children: [
              Positioned.fill(
                child: AppleGlassFloatingHeader(
                  inset: inset,
                  child: widget.body,
                ),
              ),
              // Covers scrolling under the bar and the filters blur, as on
              // iOS. Built only once content is under the bar, so a resting
              // screen pays nothing for it.
              if (glass)
                ValueListenableBuilder<double>(
                  valueListenable: _offset,
                  builder: (context, offset, _) {
                    final covered = (offset / math.max(1, _headerHeight)).clamp(
                      0.0,
                      1.0,
                    );
                    if (covered < .02) return const SizedBox.shrink();
                    final bottom =
                        math.max(
                          barBottom,
                          barBottom + _headerHeight - offset,
                        ) +
                        widget.pinned.preferredSize.height;
                    // The blur thins out downward and is gone by
                    // the middle of the filters.
                    final end = bottom - widget.pinned.preferredSize.height / 2;
                    return Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: end,
                      child: IgnorePointer(
                        child: _ScrollEdgeBlur(covered: covered, height: end),
                      ),
                    );
                  },
                ),
              ValueListenableBuilder<double>(
                valueListenable: _offset,
                builder: (context, offset, child) {
                  final hidden = offset >= _headerHeight;
                  return Positioned(
                    top: barBottom - offset,
                    left: 0,
                    right: 0,
                    child: Visibility(
                      visible: !hidden,
                      maintainState: true,
                      maintainSize: true,
                      maintainAnimation: true,
                      child: Opacity(
                        opacity: (1 - offset / math.max(1, _headerHeight))
                            .clamp(0.0, 1.0),
                        child: child,
                      ),
                    ),
                  );
                },
                child: _SizeReporter(onSize: _onHeaderSize, child: header),
              ),
              ValueListenableBuilder<double>(
                valueListenable: _offset,
                builder: (context, offset, child) => Positioned(
                  top: math.max(barBottom, barBottom + _headerHeight - offset),
                  left: 0,
                  right: 0,
                  child: child!,
                ),
                // Glass chips float over the covers; plain buttons need a
                // backdrop to stay readable.
                child: glass
                    ? widget.pinned
                    : ColoredBox(color: surface, child: widget.pinned),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _withPullToRefresh(double barBottom, Widget child) =>
      switch (widget.onRefresh) {
        final onRefresh? => PullToRefresh(
          onRefresh: onRefresh,
          top: barBottom,
          child: child,
        ),
        null => child,
      };
}

/// The blur behind the bar and filters: full strength at the top, thinning
/// out in steps over [fadeHeight] and gone at the bottom of [height], like
/// iOS's scroll edge instead of ending on a hard line.
///
/// The strips never overlap, so they share one backdrop read.
class _ScrollEdgeBlur extends StatelessWidget {
  const _ScrollEdgeBlur({required this.covered, required this.height});

  static const fadeHeight = 56.0;
  static const bands = 7;
  static const _sigma = 6.0;
  static const _tint = .12;

  final double covered;
  final double height;

  Widget _band(double height, double strength, Color top, Color bottom) =>
      SizedBox(
        height: height,
        child: ClipRect(
          child: BackdropFilter.grouped(
            filter: ImageFilter.blur(
              sigmaX: _sigma * covered * strength,
              sigmaY: _sigma * covered * strength,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [top, bottom],
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    Color tint(double strength) =>
        OnImage.shadow.withValues(alpha: _tint * covered * strength);
    final full = tint(1);
    final fade = math.min(fadeHeight, height);
    return BackdropGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (height > fade) _band(height - fade, 1, full, full),
          for (var i = 0; i < bands; i++)
            _band(
              fade / bands,
              1 - (i + .5) / bands,
              tint(1 - i / bands),
              tint(1 - (i + 1) / bands),
            ),
        ],
      ),
    );
  }
}

/// Reports its child's size after layout.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onSize, required super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) => renderObject.onSize = onSize;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSize);

  ValueChanged<Size> onSize;
  Size? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final measured = size;
    if (measured == _reported) return;
    _reported = measured;
    SchedulerBinding.instance.addPostFrameCallback((_) => onSize(measured));
  }
}
