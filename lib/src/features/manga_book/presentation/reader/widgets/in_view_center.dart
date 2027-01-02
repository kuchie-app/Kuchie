import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Centres [child] in the part of its space that is on screen, and keeps it
/// there while scrolling. The room kept for a webtoon page can be many
/// screens tall: a loading sign in its middle would leave the screen black.
/// Only repaints as it scrolls; nothing is laid out or rebuilt.
class InViewCenter extends StatelessWidget {
  const InViewCenter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) return Center(child: child);
    return Flow(
      delegate: _InViewDelegate(context, scrollable),
      children: [child],
    );
  }
}

class _InViewDelegate extends FlowDelegate {
  _InViewDelegate(this.space, this.scrollable)
    : super(repaint: scrollable.position);

  final BuildContext space;
  final ScrollableState scrollable;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size;
    final child = context.getChildSize(0)!;
    var x = (size.width - child.width) / 2;
    var y = (size.height - child.height) / 2;
    final viewport = scrollable.context.findRenderObject();
    final box = space.findRenderObject();
    if (viewport is RenderBox && box is RenderBox && viewport.hasSize) {
      final at = box.localToGlobal(Offset.zero, ancestor: viewport);
      if (axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical) {
        y = _centred(at.dy, size.height, viewport.size.height, child.height);
      } else {
        x = _centred(at.dx, size.width, viewport.size.width, child.width);
      }
    }
    context.paintChild(0, transform: Matrix4.translationValues(x, y, 0));
  }

  /// Where a [child] starts to be centred in the visible part of a space of
  /// [extent] that begins [at] in a viewport of [viewport], without leaving
  /// that space.
  static double _centred(
    double at,
    double extent,
    double viewport,
    double child,
  ) {
    final from = (-at).clamp(0.0, extent);
    final to = (viewport - at).clamp(0.0, extent);
    return ((from + to - child) / 2).clamp(0.0, math.max(0.0, extent - child));
  }

  @override
  bool shouldRepaint(_InViewDelegate oldDelegate) =>
      oldDelegate.scrollable != scrollable || oldDelegate.space != space;
}
