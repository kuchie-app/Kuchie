import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../utils/motion/motion_tier.dart';
import 'apple_glass_capability.dart';
import 'apple_glass_floating_header.dart';
import 'scroll_edge_blur.dart';
import 'side_bar.dart';

/// A [Scaffold] whose content scrolls on up behind its app bar instead of
/// stopping under it, as in iOS apps. Once content is under the bar, a
/// blur that thins out downward sets the bar apart (see [ScrollEdgeBlur]);
/// without glass the bar fills in with the page's background instead,
/// which costs nothing on older phones.
///
/// The body is laid out from the top of the screen. [MediaQuery]'s top
/// padding covers the bar, so a [ListView] without its own padding starts
/// below it by itself; a page that sets padding, or a [CustomScrollView],
/// adds `MediaQuery.paddingOf(context).top`.
class ScrollUnderScaffold extends StatefulWidget {
  const ScrollUnderScaffold({
    super.key,
    required this.appBar,
    required this.body,
    this.header,
    this.headerAway,
    this.scrollUnder = true,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
  });

  /// Null makes a plain [Scaffold], for a page whose bar the desktop top
  /// bar replaces.
  final PreferredSizeWidget? appBar;
  final Widget body;

  /// Tabs floating below the bar, over the content and above the blur;
  /// the body learns their room from [AppleGlassFloatingHeader.insetOf].
  final PreferredSizeWidget? header;

  /// True while [header] has stepped aside: the blur then ends below the
  /// title, as on a page without tabs.
  final ValueListenable<bool>? headerAway;

  /// False keeps a plain [Scaffold], with the body below the bar, for a
  /// layout whose content can't start under it.
  final bool scrollUnder;

  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final Color? backgroundColor;
  final bool? resizeToAvoidBottomInset;

  /// Where the bar ends, from a context above the scaffold: a pull to
  /// refresh starts its spinner there, below the bar.
  static double barBottomOf(BuildContext context) =>
      MediaQuery.paddingOf(context).top +
      (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight);

  /// How tall the thinning edge of a solid fill is: the bar's without glass,
  /// and [ListTopFade]'s.
  static const edgeFade = 24.0;

  /// The glass blur: even down to [end] (just below the title's buttons,
  /// or the middle of the tabs), thinning out only over its last stretch,
  /// as Tachimanga's does.
  static ({double height, double fade}) blurOf({
    required double statusBar,
    required double end,
  }) => (height: end, fade: math.min(_blurFade, end));

  /// The blur's short thinning edge.
  static const _blurFade = 32.0;

  @override
  State<ScrollUnderScaffold> createState() => _ScrollUnderScaffoldState();
}

class _ScrollUnderScaffoldState extends State<ScrollUnderScaffold> {
  /// 0 while nothing is under the bar, 1 once a little has gone under it.
  final _covered = ValueNotifier<double>(0);

  /// The body moves between the two scaffolds below when a phone unfolds.
  final _bodyKey = GlobalKey();

  /// From the middle of the title row to the bottom of its buttons.
  static const _titleHalfHeight = 24.0;

  /// Scrolled this far, the blur is at full strength: it comes in
  /// gradually as rows start to pass under the bar.
  static const _rampDistance = 72.0;

  @override
  void dispose() {
    _covered.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical) {
      _covered.value = (metrics.extentBefore / _rampDistance).clamp(0.0, 1.0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final appBar = switch (widget.appBar) {
      final AppBar bar => SideAppBar(bar),
      final other => other,
    };
    final page = KeyedSubtree(key: _bodyKey, child: widget.body);
    if (appBar == null || !widget.scrollUnder) {
      return Scaffold(
        appBar: appBar,
        backgroundColor: widget.backgroundColor,
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        bottomNavigationBar: widget.bottomNavigationBar,
        floatingActionButton: widget.floatingActionButton,
        body: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: page,
        ),
      );
    }
    final theme = Theme.of(context);
    final surface = widget.backgroundColor ?? theme.scaffoldBackgroundColor;
    final glass = supportsAppleGlass(context);
    final statusBar = MediaQuery.paddingOf(context).top;
    final barBottom = statusBar + appBar.preferredSize.height;
    final header = widget.header;
    // The middle of the title row, or of the tabs below it.
    final toolbar = AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight;
    final middle = header == null
        ? statusBar + toolbar / 2
        : barBottom + header.preferredSize.height / 2;
    // Glass: a long, even fade. Without glass a solid fill can't sit
    // behind half the title: it reaches the bar's (or the tabs') bottom.
    final edge = ScrollUnderScaffold.blurOf(
      statusBar: statusBar,
      end: header == null ? middle + _titleHalfHeight + 8 : middle,
    );
    final fade = glass ? edge.fade : ScrollUnderScaffold.edgeFade;
    final blurHeight = glass
        ? edge.height
        : (header == null ? barBottom : middle * 2 - barBottom) + fade;
    // The bar draws nothing of its own: the blur, or the fill without
    // glass, is behind it.
    final clearBar = Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
      ),
      child: appBar,
    );
    final body = header == null
        ? page
        : AppleGlassFloatingHeader(
            inset: barBottom + header.preferredSize.height + 8,
            child: page,
          );
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: widget.backgroundColor,
      resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
      bottomNavigationBar: widget.bottomNavigationBar,
      floatingActionButton: widget.floatingActionButton,
      appBar: PreferredSize(
        preferredSize: appBar.preferredSize,
        child: clearBar,
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          fit: StackFit.expand,
          children: [
            body,
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: HeaderBlurHeight(
                  away: header == null || !glass ? null : widget.headerAway,
                  shown: blurHeight,
                  without: statusBar + toolbar / 2 + _titleHalfHeight + 8,
                  builder: (blurHeight) => ValueListenableBuilder<double>(
                    valueListenable: _covered,
                    builder: (context, covered, _) {
                      // Built only while content is under the bar, so a
                      // resting page pays nothing for it.
                      if (covered < .02) return const SizedBox.shrink();
                      if (!glass) {
                        final solid = surface.withValues(alpha: covered);
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                solid,
                                solid,
                                surface.withValues(alpha: 0),
                              ],
                              stops: [0, (blurHeight - fade) / blurHeight, 1],
                            ),
                          ),
                          child: SizedBox(height: blurHeight),
                        );
                      }
                      return ScrollEdgeBlur(
                        covered: covered,
                        height: blurHeight,
                        fade: fade,
                        tint: surface,
                        tintStrength: .3,
                      );
                    },
                  ),
                ),
              ),
            ),
            // Tabs stay sharp, above the blur.
            if (header != null)
              Positioned(top: barBottom, left: 0, right: 0, child: header),
          ],
        ),
      ),
    );
  }
}

/// How far down a blur reaches: to [shown] with a row of tabs over it, or to
/// [without] while [away] says the row has stepped aside.
class HeaderBlurHeight extends StatelessWidget {
  const HeaderBlurHeight({
    super.key,
    required this.away,
    required this.shown,
    required this.without,
    required this.builder,
  });

  final ValueListenable<bool>? away;
  final double shown;
  final double without;
  final Widget Function(double height) builder;

  @override
  Widget build(BuildContext context) {
    final away = this.away;
    if (away == null) return builder(shown);
    return ValueListenableBuilder(
      valueListenable: away,
      builder: (context, away, _) => TweenAnimationBuilder(
        tween: Tween<double>(end: away ? without : shown),
        duration: context.motionDuration(const Duration(milliseconds: 260)),
        curve: Curves.easeOutCubic,
        builder: (context, height, _) => builder(height),
      ),
    );
  }
}

/// A list under controls that stay put, such as a search field or the
/// download queue's buttons: rows fade out at its top edge instead of being
/// cut off there. Draws nothing while the list is at its start.
class ListTopFade extends StatefulWidget {
  const ListTopFade({super.key, required this.child});

  final Widget child;

  @override
  State<ListTopFade> createState() => _ListTopFadeState();
}

class _ListTopFadeState extends State<ListTopFade> {
  final _covered = ValueNotifier<double>(0);

  @override
  void dispose() {
    _covered.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical) {
      _covered.value = (metrics.extentBefore / ScrollUnderScaffold.edgeFade)
          .clamp(0.0, 1.0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).scaffoldBackgroundColor;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: ScrollUnderScaffold.edgeFade,
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _covered,
                builder: (context, covered, _) => covered < .02
                    ? const SizedBox.shrink()
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              surface.withValues(alpha: covered),
                              surface.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
