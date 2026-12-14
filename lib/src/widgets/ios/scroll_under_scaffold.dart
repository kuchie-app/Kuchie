import 'package:material_ui/material_ui.dart';

import 'apple_glass_capability.dart';
import 'scroll_edge_blur.dart';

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
    this.blurBelow = 36,
    this.scrollUnder = true,
    this.bottomSheet,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
  });

  /// Null makes a plain [Scaffold], for a page whose bar the desktop top
  /// bar replaces.
  final PreferredSizeWidget? appBar;
  final Widget body;

  /// How far below the bar the blur reaches before it is gone: more for a
  /// page whose first rows sit close under the bar.
  final double blurBelow;

  /// False keeps a plain [Scaffold], with the body below the bar, for a
  /// layout whose content can't start under it.
  final bool scrollUnder;

  final Widget? bottomSheet;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final Color? backgroundColor;
  final bool? resizeToAvoidBottomInset;

  /// Where the bar ends, from a context above the scaffold: a pull to
  /// refresh starts its spinner there, below the bar.
  static double barBottomOf(BuildContext context) =>
      MediaQuery.paddingOf(context).top +
      (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight);

  @override
  State<ScrollUnderScaffold> createState() => _ScrollUnderScaffoldState();
}

class _ScrollUnderScaffoldState extends State<ScrollUnderScaffold> {
  /// 0 while nothing is under the bar, 1 once a little has gone under it.
  final _covered = ValueNotifier<double>(0);

  /// Scrolled this far, the blur is at full strength.
  static const _rampDistance = 24.0;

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
    final appBar = widget.appBar;
    if (appBar == null || !widget.scrollUnder) {
      return Scaffold(
        appBar: appBar,
        backgroundColor: widget.backgroundColor,
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        bottomSheet: widget.bottomSheet,
        bottomNavigationBar: widget.bottomNavigationBar,
        floatingActionButton: widget.floatingActionButton,
        body: widget.body,
      );
    }
    final theme = Theme.of(context);
    final surface = widget.backgroundColor ?? theme.scaffoldBackgroundColor;
    final glass = supportsAppleGlass(context);
    final barBottom =
        MediaQuery.paddingOf(context).top + appBar.preferredSize.height;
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
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: widget.backgroundColor,
      resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
      bottomSheet: widget.bottomSheet,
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
            widget.body,
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: barBottom + widget.blurBelow,
              child: IgnorePointer(
                child: ValueListenableBuilder<double>(
                  valueListenable: _covered,
                  builder: (context, covered, _) {
                    // Built only while content is under the bar, so a
                    // resting page pays nothing for it.
                    if (covered < .02) return const SizedBox.shrink();
                    if (!glass) {
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              surface.withValues(alpha: covered),
                              surface.withValues(alpha: covered),
                              surface.withValues(alpha: 0),
                            ],
                            stops: [
                              0,
                              barBottom / (barBottom + widget.blurBelow),
                              1,
                            ],
                          ),
                        ),
                      );
                    }
                    return ScrollEdgeBlur(
                      covered: covered,
                      height: barBottom + widget.blurBelow,
                      tint: surface,
                      tintStrength: .55,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
