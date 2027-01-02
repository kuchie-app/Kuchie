import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion_tier.dart';

/// An icon that springs up once when what it stands for changes, as a heart
/// does when it fills. At rest it costs nothing.
class PopOnChange extends StatefulWidget {
  const PopOnChange({
    super.key,
    required this.value,
    this.burst,
    this.burstAfter = Duration.zero,
    required this.child,
  });

  /// Null while a change the reader asked for is on its way; the change that
  /// follows is felt as well as seen.
  final Object? value;

  /// True where the change is something to be glad about, as a series that
  /// joins the library: a wider spring, with a ring and small hearts in the
  /// colour of the icon. Null for an icon that never has one.
  final bool? burst;

  /// What covers the icon is still closing for this long.
  final Duration burstAfter;
  final Widget child;

  @override
  State<PopOnChange> createState() => _PopOnChangeState();
}

class _PopOnChangeState extends State<PopOnChange>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(vsync: this, value: 1);
  Object? _shown;
  bool _asked = false;
  bool _bursting = false;
  Animation<double> _burst = kAlwaysDismissedAnimation;

  @override
  void initState() {
    super.initState();
    _shown = widget.value;
  }

  @override
  void didUpdateWidget(PopOnChange old) {
    super.didUpdateWidget(old);
    final value = widget.value;
    if (value == null) {
      _asked = true;
      return;
    }
    final changed = _shown != null && _shown != value;
    final asked = _asked;
    _shown = value;
    _asked = false;
    if (!changed) return;
    if (asked) HapticFeedback.lightImpact().ignore();
    if (context.motionTier == MotionTier.off) return;
    _bursting = widget.burst == true && context.motionTier == MotionTier.full;
    if (_bursting) {
      const length = Duration(milliseconds: 1000);
      final all = widget.burstAfter + length;
      _pop.duration = all;
      _burst = _pop.drive(
        CurveTween(
          curve: Interval(
            widget.burstAfter.inMicroseconds / all.inMicroseconds,
            1,
          ),
        ),
      );
    } else {
      _pop.duration = context.motionDuration(const Duration(milliseconds: 360));
    }
    _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = ScaleTransition(
      scale: _bursting
          ? _burst.drive(_swell)
          : _pop
                .drive(
                  CurveTween(curve: context.motionCurve(Curves.easeOutBack)),
                )
                .drive(Tween(begin: .6, end: 1)),
      child: _bursting
          ? RotationTransition(turns: _burst.drive(_tilt), child: widget.child)
          : widget.child,
    );
    if (widget.burst == null) return icon;
    // Drawn apart, so the page around it isn't drawn with every step.
    return RepaintBoundary(
      child: CustomPaint(
        painter: _bursting
            ? _BurstPainter(
                _burst,
                IconTheme.of(context).color ??
                    Theme.of(context).colorScheme.primary,
              )
            : null,
        child: icon,
      ),
    );
  }
}

/// Small, well past its size, a little under and over it again, and at rest.
final _swell = TweenSequence<double>([
  for (final (begin, end, weight, curve) in const [
    (.4, 1.45, 24.0, Curves.easeOutCubic),
    (1.45, .86, 17.0, Curves.easeInOut),
    (.86, 1.12, 14.0, Curves.easeInOut),
    (1.12, 1.0, 13.0, Curves.easeInOut),
    (1.0, 1.0, 32.0, Curves.linear),
  ])
    TweenSequenceItem(
      tween: Tween(begin: begin, end: end).chain(CurveTween(curve: curve)),
      weight: weight,
    ),
]);

/// Rocks to one side and back as it swells.
final _tilt = TweenSequence<double>([
  for (final (begin, end, weight) in const [
    (.0, -.045, 20.0),
    (-.045, .035, 20.0),
    (.035, -.012, 16.0),
    (-.012, .0, 12.0),
    (.0, .0, 32.0),
  ])
    TweenSequenceItem(
      tween: Tween(
        begin: begin,
        end: end,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: weight,
    ),
]);

/// A ring that opens and thins out, then small hearts and dots that fly up
/// out of the icon. Only up: its name is beside it or under it.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.progress, this.color) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  static const _ring = Interval(.1, .46, curve: Curves.easeOutCubic);

  /// Turns away from straight up, how far and how large in sizes of the icon,
  /// and when it leaves.
  static const _sparks = [
    (turn: -.14, reach: 1.3, size: .36, from: .15, heart: true, soft: true),
    (turn: -.045, reach: 1.7, size: .5, from: .1, heart: true, soft: false),
    (turn: .035, reach: 1.25, size: .3, from: .22, heart: true, soft: true),
    (turn: .1, reach: 1.6, size: .42, from: .14, heart: true, soft: false),
    (turn: -.15, reach: .9, size: .13, from: .1, heart: false, soft: false),
    (turn: -.095, reach: 1.75, size: .11, from: .14, heart: false, soft: true),
    (turn: .0, reach: 2.0, size: .11, from: .16, heart: false, soft: false),
    (turn: .065, reach: .95, size: .12, from: .1, heart: false, soft: true),
    (turn: .14, reach: 1.2, size: .12, from: .12, heart: false, soft: false),
  ];

  /// One wide, around its middle.
  static final _heart = Path()
    ..moveTo(0, .44)
    ..cubicTo(-.2, .27, -.5, .07, -.5, -.18)
    ..cubicTo(-.5, -.35, -.37, -.46, -.24, -.46)
    ..cubicTo(-.13, -.46, -.05, -.4, 0, -.3)
    ..cubicTo(.05, -.4, .13, -.46, .24, -.46)
    ..cubicTo(.37, -.46, .5, -.35, .5, -.18)
    ..cubicTo(.5, .07, .2, .27, 0, .44)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final at = progress.value;
    if (at <= 0 || at >= 1) return;
    final center = size.center(Offset.zero);
    final unit = size.shortestSide;
    final ring = _ring.transform(at);
    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
        center,
        unit * (.35 + .55 * ring),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * .22 * (1 - ring)
          ..color = color.withValues(alpha: color.a * .7 * (1 - ring)),
      );
    }
    final paint = Paint();
    for (final spark in _sparks) {
      final way = Interval(spark.from, 1).transform(at);
      if (way <= 0) continue;
      final left =
          1 - const Interval(.5, 1, curve: Curves.easeIn).transform(way);
      final grown = const Interval(
        0,
        .3,
        curve: Curves.easeOutBack,
      ).transform(way);
      final width = unit * spark.size * grown * (.5 + .5 * left);
      final to =
          center +
          Offset.fromDirection(
            2 * pi * (spark.turn - .25),
            unit *
                (.3 + (spark.reach - .3) * Curves.easeOutCubic.transform(way)),
          ) +
          // Drifts on upwards as it fades.
          Offset(0, -.3 * unit * way * way);
      paint.color = color.withValues(
        alpha: color.a * (spark.soft ? .65 : 1) * left,
      );
      if (!spark.heart) {
        canvas.drawCircle(to, width / 2, paint);
        continue;
      }
      canvas
        ..save()
        ..translate(to.dx, to.dy)
        ..rotate(pi * spark.turn + .2 * sin(2 * pi * way))
        ..scale(width)
        ..drawPath(_heart, paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) =>
      old.progress != progress || old.color != color;
}
