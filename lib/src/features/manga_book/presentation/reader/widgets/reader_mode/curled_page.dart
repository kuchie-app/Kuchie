import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/theme/reader_overlay_colors.dart';

/// A page that lifts off like paper while the pages after it lie still
/// beneath. Only a clip and a gradient are drawn, with no snapshot of the
/// page, so it costs no extra memory on older devices.
class CurledPage extends StatelessWidget {
  const CurledPage({
    super.key,
    required this.extent,
    required this.slotOffset,
    required this.dragOffset,
    required this.forward,
    required this.canvas,
    required this.child,
  });

  /// Width of the viewport.
  final double extent;
  final double slotOffset;
  final ValueListenable<double> dragOffset;

  /// 1 when the next page comes from the right, -1 from the left.
  final int forward;

  /// Behind the page, so the one beneath does not show through its margins.
  final Color canvas;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: dragOffset,
    child: ColoredBox(color: canvas, child: child),
    builder: (context, drag, child) {
      final slot = slotOffset + drag;
      final away = slot.abs() >= extent - .5;
      final turned = extent <= 0 ? 0.0 : -slot * forward / extent;
      final fold = away || turned <= 0 ? null : PageFold(turned, forward);
      return Transform.translate(
        offset: Offset(away ? slot : 0, 0),
        child: CustomPaint(
          foregroundPainter: fold == null ? null : _FoldPainter(fold),
          child: ClipPath(
            clipper: fold == null ? null : _FrontClipper(fold),
            clipBehavior: fold == null ? Clip.none : Clip.antiAlias,
            child: child,
          ),
        ),
      );
    },
  );
}

/// Where the paper bends when a page is [turned] (0 flat, 1 gone).
@immutable
class PageFold {
  const PageFold(this.turned, this.forward);

  final double turned;
  final int forward;

  double get _lift => math.sin(math.pi * turned.clamp(0, 1));

  /// The free edge of the page, which follows the finger.
  double edge(double width) => width * (1 - turned);

  /// How far the back of the page reaches past the free edge.
  double flap(double width) => width * .16 * _lift;

  /// The edge leans a little, as paper held at its lower corner does.
  double lean(double width) => width * .04 * _lift;

  @override
  bool operator ==(Object other) =>
      other is PageFold && other.turned == turned && other.forward == forward;

  @override
  int get hashCode => Object.hash(turned, forward);
}

class _FrontClipper extends CustomClipper<Path> {
  const _FrontClipper(this.fold);

  final PageFold fold;

  @override
  Path getClip(Size size) {
    final edge = fold.edge(size.width);
    final lean = fold.lean(size.width);
    double x(double value) => fold.forward > 0 ? value : size.width - value;
    return Path()
      ..moveTo(x(0), 0)
      ..lineTo(x(edge + lean), 0)
      ..lineTo(x(edge - lean), size.height)
      ..lineTo(x(0), size.height)
      ..close();
  }

  @override
  bool shouldReclip(_FrontClipper oldClipper) => oldClipper.fold != fold;
}

class _FoldPainter extends CustomPainter {
  const _FoldPainter(this.fold);

  final PageFold fold;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final edge = fold.edge(width);
    final flap = fold.flap(width);
    final lean = fold.lean(width);
    if (flap <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (fold.forward < 0) {
      canvas
        ..translate(width, 0)
        ..scale(-1, 1);
    }
    void band(double from, double to, List<Color> colors) {
      final path = Path()
        ..moveTo(from + lean, 0)
        ..lineTo(to + lean, 0)
        ..lineTo(to - lean, size.height)
        ..lineTo(from - lean, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(from, 0),
            Offset(to, 0),
            colors,
            [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)],
          ),
      );
    }

    // The shadow on the page beneath, then on the page itself, then the back
    // of the paper over both.
    band(edge + flap, edge + flap * 1.7, ReaderOverlayColors.pageCurlShadow);
    band(edge, edge - flap * .5, ReaderOverlayColors.pageCurlShadow);
    band(edge, edge + flap, ReaderOverlayColors.pageCurlBack);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FoldPainter oldDelegate) => oldDelegate.fold != fold;
}
