import 'package:material_ui/material_ui.dart';

import 'apple_glass_capability.dart';
import 'apple_glass_floating_header.dart';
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
    this.header,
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

  /// Tabs floating below the bar, over the content and above the blur;
  /// the body learns their room from [AppleGlassFloatingHeader.insetOf].
  final PreferredSizeWidget? header;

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

  /// How tall the blur's thinning edge is: it starts below the title, or
  /// is centred on the middle of the tabs, long enough to show no seam.
  static const edgeFade = 72.0;

  @override
  State<ScrollUnderScaffold> createState() => _ScrollUnderScaffoldState();
}

class _ScrollUnderScaffoldState extends State<ScrollUnderScaffold> {
  /// 0 while nothing is under the bar, 1 once a little has gone under it.
  final _covered = ValueNotifier<double>(0);

  /// From the middle of the title row to the bottom of its buttons (and
  /// under its text): the blur is full that far, then thins out.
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
    final statusBar = MediaQuery.paddingOf(context).top;
    final barBottom = statusBar + appBar.preferredSize.height;
    final header = widget.header;
    // The middle of the title row, or of the tabs below it.
    final toolbar = AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight;
    final middle = header == null
        ? statusBar + toolbar / 2
        : barBottom + header.preferredSize.height / 2;
    const fade = ScrollUnderScaffold.edgeFade;
    // Without glass a solid fill can't sit behind half the title: it
    // reaches the bar's (or the tabs') bottom.
    final blurHeight = header == null
        // Full down to the bottom of the bar's buttons, thinning out under.
        ? middle + _titleHalfHeight + fade
        : glass
        ? middle + fade / 2
        : middle * 2 - barBottom + fade / 2;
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
        ? widget.body
        : AppleGlassFloatingHeader(
            inset: barBottom + header.preferredSize.height + 8,
            child: widget.body,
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
            body,
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: blurHeight,
              child: IgnorePointer(
                child: ValueListenableBuilder<double>(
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
                      );
                    }
                    return ScrollEdgeBlur(
                      covered: covered,
                      height: blurHeight,
                      fade: fade,
                      tint: surface,
                      tintStrength: .55,
                    );
                  },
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
