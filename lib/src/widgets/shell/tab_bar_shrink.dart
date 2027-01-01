import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Makes the floating tab bar small while the reader goes on through a list,
/// and large again as soon as they turn back or reach the top.
///
/// It only says so through [small]: the lists keep their room and are not
/// built again, so a scroll costs the same as without it.
class TabBarShrink extends StatefulWidget {
  const TabBarShrink({
    super.key,
    required this.small,
    required this.enabled,
    required this.page,
    required this.child,
  });

  final ValueNotifier<bool> small;

  /// False keeps the bar large, as with Reduce Motion or VoiceOver.
  final bool enabled;

  /// What is open, such as its address: another page starts with a large bar.
  final Object page;
  final Widget child;

  /// True while the bar is small, for what steps aside with it, such as the
  /// row of tabs under a page's title. Null where the bar does not float.
  static ValueListenable<bool>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabBarShrinkScope>()?.small;

  /// How far a list goes one way before the bar answers.
  static const reach = 12.0;

  /// A list that moves less than this has nothing to make room for.
  static const shortList = 160.0;

  @override
  State<TabBarShrink> createState() => _TabBarShrinkState();
}

class _TabBarShrinkState extends State<TabBarShrink> {
  ScrollDirection _direction = ScrollDirection.idle;
  double _moved = 0;

  @override
  void didUpdateWidget(TabBarShrink old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page || !widget.enabled) _grow();
  }

  void _grow() {
    _moved = 0;
    if (!widget.small.value) return;
    // Called while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.small.value = false;
    });
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (!widget.enabled) return false;
    // Swiping to the tab beside, as from Sources to Extensions.
    if (metrics is PageMetrics && metrics.axis == Axis.horizontal) {
      widget.small.value = false;
      _moved = 0;
    }
    if (metrics.axisDirection != AxisDirection.down) return false;
    if (notification is UserScrollNotification) {
      // Idle while a list moves by itself, as when series are added above.
      _direction = notification.direction;
      _moved = 0;
    } else if (notification is ScrollUpdateNotification) {
      if (metrics.pixels <= metrics.minScrollExtent) {
        widget.small.value = false;
        _moved = 0;
      } else if (_direction != ScrollDirection.idle &&
          // Springing back from the end is not turning back.
          metrics.pixels < metrics.maxScrollExtent) {
        final delta = notification.scrollDelta ?? 0;
        if (delta * _moved < 0) _moved = 0;
        _moved += delta;
        if (_moved < -TabBarShrink.reach) {
          widget.small.value = false;
        } else if (_moved > TabBarShrink.reach &&
            metrics.maxScrollExtent - metrics.minScrollExtent >
                TabBarShrink.shortList) {
          widget.small.value = true;
        }
      }
    }
    return false;
  }

  /// A list laid out at its top without being scrolled there: a new one, or
  /// one that was loaded again.
  bool _onLaidOut(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axisDirection == AxisDirection.down &&
        metrics.pixels <= metrics.minScrollExtent) {
      widget.small.value = false;
      _moved = 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _onLaidOut,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: _TabBarShrinkScope(small: widget.small, child: widget.child),
        ),
      );
}

class _TabBarShrinkScope extends InheritedWidget {
  const _TabBarShrinkScope({required this.small, required super.child});

  final ValueListenable<bool> small;

  @override
  bool updateShouldNotify(_TabBarShrinkScope old) => old.small != small;
}
