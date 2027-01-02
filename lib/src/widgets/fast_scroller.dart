import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/extensions/custom_extensions.dart';

/// A handle on the trailing edge of a long list: it shows while the list
/// scrolls, and holding and dragging it jumps through the whole list.
///
/// Wraps the scroll view itself and follows the first vertical scrollable
/// below it, so lists that share a controller (library tabs) work too. Hidden
/// it takes no touches, so covers along the edge stay tappable. Desktop keeps
/// its own scrollbar.
class FastScroller extends StatefulWidget {
  const FastScroller({
    super.key,
    required this.child,
    this.top,
    this.topInset = 0,
    this.bottomInset = 8,
  });

  final Widget child;

  /// Where the handle's track starts, from this widget's top edge, for a
  /// list whose header the safe area does not describe. Defaults to the top
  /// safe area plus [topInset].
  final double? top;

  /// Space above the track, below the top safe area (a pinned bar there).
  final double topInset;

  /// Space below the track, above the bottom safe area and tab bar.
  final double bottomInset;

  static const thumbKey = ValueKey('fast-scroller-thumb');

  /// Lists shorter than this many screens scroll fine without a handle.
  static const minScreens = 3.0;

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller>
    with SingleTickerProviderStateMixin {
  static const _thumbHeight = 48.0;
  static const _touchWidth = 40.0;

  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    reverseDuration: const Duration(milliseconds: 350),
  );
  final _fraction = ValueNotifier<double>(0);
  ScrollPosition? _position;
  Timer? _hide;
  bool _visible = false;
  bool _dragging = false;

  @override
  void dispose() {
    _hide?.cancel();
    _fade.dispose();
    _fraction.dispose();
    super.dispose();
  }

  static double _fractionOf(ScrollMetrics metrics) {
    final range = metrics.maxScrollExtent - metrics.minScrollExtent;
    if (range <= 0) return 0;
    return ((metrics.pixels - metrics.minScrollExtent) / range).clamp(0, 1);
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth != 0 || metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification &&
        (notification.scrollDelta ?? 0) != 0) {
      final range = metrics.maxScrollExtent - metrics.minScrollExtent;
      if (range < metrics.viewportDimension * (FastScroller.minScreens - 1)) {
        return false;
      }
      if (notification.context case final context?) {
        _position = Scrollable.maybeOf(context)?.position;
      }
      // The finger places the handle while dragging; extents still settle.
      if (!_dragging) _fraction.value = _fractionOf(metrics);
      _show();
    } else if (notification is ScrollEndNotification && !_dragging) {
      _scheduleHide();
    }
    return false;
  }

  void _show() {
    _hide?.cancel();
    if (!_visible) setState(() => _visible = true);
    if (!_fade.isForwardOrCompleted) _fade.forward();
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1400), () async {
      if (!mounted || _dragging) return;
      await _fade.reverse();
      if (mounted && !_dragging) setState(() => _visible = false);
    });
  }

  void _grab() {
    _hide?.cancel();
    _fade.forward();
    HapticFeedback.selectionClick().ignore();
    setState(() => _dragging = true);
  }

  void _drag(double dy, double track) {
    final position = _position;
    if (position == null || !position.hasContentDimensions || track <= 0) {
      return;
    }
    final fraction = (_fraction.value + dy / track).clamp(0.0, 1.0);
    _fraction.value = fraction;
    final range = position.maxScrollExtent - position.minScrollExtent;
    position.jumpTo(position.minScrollExtent + fraction * range);
  }

  void _release() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    if (_position case final position? when position.hasContentDimensions) {
      _fraction.value = _fractionOf(position);
    }
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    if (context.usesDesktopShell) return widget.child;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: LayoutBuilder(
        builder: (context, box) {
          final padding = MediaQuery.paddingOf(context);
          final top = widget.top ?? padding.top + widget.topInset;
          final track =
              box.maxHeight -
              top -
              padding.bottom -
              widget.bottomInset -
              _thumbHeight;
          return Stack(
            children: [
              widget.child,
              if (box.maxHeight.isFinite && track > _thumbHeight)
                ValueListenableBuilder<double>(
                  valueListenable: _fraction,
                  builder: (context, fraction, thumb) => PositionedDirectional(
                    end: switch (Directionality.of(context)) {
                      TextDirection.ltr => padding.right,
                      TextDirection.rtl => padding.left,
                    },
                    top: top + fraction * track,
                    child: thumb!,
                  ),
                  child: _thumb(context, track),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _thumb(BuildContext context, double track) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: IgnorePointer(
        ignoring: !_visible,
        child: FadeTransition(
          opacity: _fade,
          child: GestureDetector(
            key: FastScroller.thumbKey,
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragDown: (_) => _grab(),
            onVerticalDragUpdate: (details) => _drag(details.delta.dy, track),
            onVerticalDragEnd: (_) => _release(),
            onVerticalDragCancel: _release,
            child: SizedBox(
              width: _touchWidth,
              height: _thumbHeight,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  margin: const EdgeInsetsDirectional.only(end: 3),
                  width: _dragging ? 10 : 6,
                  height: _thumbHeight,
                  decoration: BoxDecoration(
                    color: _dragging
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: .55),
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
