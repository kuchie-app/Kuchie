// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/kuchie_character_motion.dart';

// Every animation here runs a fixed number of times and then stops, so the
// first-run screens never keep the GPU awake while the user reads or types.

/// Reduce Motion, or a hidden route, shows each animation's final frame.
bool _motionOff(BuildContext context) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
    !TickerMode.valuesOf(context).enabled;

/// Plays [controller] once when motion is allowed, else jumps to its end.
void _playOnce(BuildContext context, AnimationController controller) {
  if (_motionOff(context)) {
    controller.value = 1;
  } else if (controller.isDismissed) {
    controller.forward();
  }
}

/// Fades and lifts [child] in after [delay], for staggered first-run text.
class OnboardingEntrance extends StatefulWidget {
  const OnboardingEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, 0.25),
  });

  final Widget child;
  final Duration delay;

  /// Starting offset as a fraction of the child's size.
  final Offset offset;

  @override
  State<OnboardingEntrance> createState() => _OnboardingEntranceState();
}

class _OnboardingEntranceState extends State<OnboardingEntrance>
    with SingleTickerProviderStateMixin {
  static const _length = Duration(milliseconds: 520);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.delay + _length,
  );
  late final Animation<double> _progress = _controller.drive(
    CurveTween(
      curve: Interval(
        widget.delay.inMicroseconds / (widget.delay + _length).inMicroseconds,
        1,
        curve: Curves.easeOutCubic,
      ),
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playOnce(context, _controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _progress,
    child: SlideTransition(
      position: _progress.drive(Tween(begin: widget.offset, end: Offset.zero)),
      child: widget.child,
    ),
  );
}

/// The first-run background: a soft accent glow and manga halftone that settle
/// in once behind every step, matching the app's surface underneath.
class OnboardingBackdrop extends StatefulWidget {
  const OnboardingBackdrop({super.key, required this.child});

  final Widget child;

  @override
  State<OnboardingBackdrop> createState() => _OnboardingBackdropState();
}

class _OnboardingBackdropState extends State<OnboardingBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playOnce(context, _controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: colors.surface),
        RepaintBoundary(
          child: CustomPaint(
            painter: _BackdropPainter(
              progress: _controller.drive(
                CurveTween(curve: Curves.easeOutCubic),
              ),
              glow: colors.primary,
              tone: colors.secondary,
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({
    required this.progress,
    required this.glow,
    required this.tone,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color glow;
  final Color tone;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [
            glow.withValues(alpha: 0.16 * t),
            glow.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    // Halftone fans out from two corners like screentone on a manga page.
    _halftone(canvas, size, Offset(size.width, 0), glow, 0.20 * t, t);
    _halftone(canvas, size, Offset(0, size.height), tone, 0.10 * t, t);
  }

  void _halftone(
    Canvas canvas,
    Size size,
    Offset corner,
    Color color,
    double alpha,
    double t,
  ) {
    if (alpha <= 0) return;
    const step = 16.0;
    final reach = size.shortestSide * (0.45 + 0.25 * t);
    final paint = Paint()..color = color.withValues(alpha: alpha);
    for (var x = 0.0; x <= size.width; x += step) {
      for (var y = 0.0; y <= size.height; y += step) {
        final offset = Offset(
          x + (y / step).floor().isOdd.toInt() * step / 2,
          y,
        );
        final distance = (offset - corner).distance;
        if (distance > reach) continue;
        final radius = 3.2 * (1 - distance / reach);
        if (radius > 0.4) canvas.drawCircle(offset, radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.glow != glow || old.tone != tone || old.progress != progress;
}

extension on bool {
  int toInt() => this ? 1 : 0;
}

/// "You're all set": Kiri swoops in on a curved flight path trailing speed
/// lines and sparkles, lands with a burst, then hovers a few times and rests.
class FlyingKuchie extends StatefulWidget {
  const FlyingKuchie({super.key, required this.title, required this.subtitle});

  final Widget title;
  final Widget subtitle;

  @override
  State<FlyingKuchie> createState() => _FlyingKuchieState();
}

class _FlyingKuchieState extends State<FlyingKuchie>
    with TickerProviderStateMixin {
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  late final AnimationController _hover = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void initState() {
    super.initState();
    _flight.addStatusListener((status) {
      // A few gentle bobs, then still, so the screen can go idle.
      if (status == AnimationStatus.completed &&
          mounted &&
          !_motionOff(context)) {
        _hover.repeat(count: 3);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playOnce(context, _flight);
  }

  @override
  void dispose() {
    _flight.dispose();
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final artWidth = math.min(MediaQuery.sizeOf(context).width * 0.56, 230.0);
    final words = _flight.drive(
      CurveTween(curve: const Interval(0.62, 1, curve: Curves.easeOutBack)),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: artWidth * 1.25,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final area = Size(constraints.maxWidth, artWidth * 1.25);
              return AnimatedBuilder(
                animation: Listenable.merge([_flight, _hover]),
                builder: (context, child) {
                  final pose = _FlightPose.at(
                    _flight.value,
                    _hover.isAnimating ? _hover.value : 0,
                    area,
                  );
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _FlightTrailPainter(
                            progress: _flight.value,
                            area: area,
                            streak: colors.primary,
                            sparkle: colors.secondary,
                          ),
                        ),
                      ),
                      Positioned(
                        left: pose.center.dx - artWidth / 2,
                        top: pose.center.dy - artWidth * 0.375,
                        child: Transform.rotate(
                          angle: pose.angle,
                          child: Transform.scale(
                            scale: pose.scale,
                            child: child,
                          ),
                        ),
                      ),
                    ],
                  );
                },
                child: KuchieCharacterMotion(
                  phase: KuchieCharacterPhase.complete,
                  width: artWidth,
                  play: false,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        FadeTransition(
          opacity: words.drive(Tween(begin: 0, end: 1)),
          child: ScaleTransition(
            scale: words.drive(Tween(begin: 0.85, end: 1)),
            child: Column(
              children: [
                widget.title,
                const SizedBox(height: 8),
                widget.subtitle,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Where Kiri is along the flight, as a function of time only so the trail
/// painter can sample earlier points of the same path.
class _FlightPose {
  const _FlightPose(this.center, this.angle, this.scale);

  final Offset center;
  final double angle;
  final double scale;

  static Offset _path(double t, Size area) {
    final start = Offset(-area.width * 0.25, area.height * 1.05);
    final control = Offset(area.width * 0.12, -area.height * 0.25);
    final end = Offset(area.width / 2, area.height * 0.48);
    final u = 1 - t;
    return start * (u * u) + control * (2 * u * t) + end * (t * t);
  }

  static Offset pathAt(double progress, Size area) => _path(
    Curves.easeOutCubic.transform(progress.clamp(0, 0.75) / 0.75),
    area,
  );

  static _FlightPose at(double progress, double hover, Size area) {
    final t = Curves.easeOutCubic.transform(progress.clamp(0, 0.75) / 0.75);
    final bob = math.sin(2 * math.pi * hover);
    final center = _path(t, area) + Offset(0, -7 * bob);
    // Lean into the climb, then settle to a slight forward tilt.
    final lean = 0.45 * (1 - t) - 0.06 * t + 0.03 * bob;
    final landing = math.sin(math.pi * ((progress - 0.7) / 0.3).clamp(0, 1));
    return _FlightPose(center, lean, 0.55 + 0.45 * t + 0.06 * landing);
  }
}

class _FlightTrailPainter extends CustomPainter {
  const _FlightTrailPainter({
    required this.progress,
    required this.area,
    required this.streak,
    required this.sparkle,
  });

  final double progress;
  final Size area;
  final Color streak;
  final Color sparkle;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final flying = (1 - progress / 0.8).clamp(0.0, 1.0);
    // Speed lines trail behind Kiri along the path she just flew.
    final lines = Paint()..strokeCap = StrokeCap.round;
    for (var i = 1; i <= 6; i++) {
      final head = _FlightPose.pathAt(progress - 0.015 * i, area);
      final tail = _FlightPose.pathAt(progress - 0.015 * i - 0.06, area);
      final side = Offset(0, (i.isEven ? 1 : -1) * (8.0 + 6 * i));
      lines
        ..strokeWidth = 3.0 - i * 0.3
        ..color = streak.withValues(alpha: 0.6 * flying * (1 - i / 7));
      canvas.drawLine(head + side, tail + side, lines);
    }
    // Sparkles left behind along the path fade as she passes.
    final star = Paint();
    for (var i = 1; i <= 9; i++) {
      final at = progress - 0.05 * i;
      if (at <= 0) break;
      final point =
          _FlightPose.pathAt(at, area) +
          Offset(14.0 * (i % 3 - 1), 10.0 * ((i + 1) % 3 - 1));
      final fade = (1 - i / 10) * flying;
      star.color = (i.isEven ? sparkle : streak).withValues(alpha: 0.85 * fade);
      _drawSparkle(canvas, point, 3.0 + 3.5 * (i % 3), star);
    }
    // A ring and short rays mark the landing.
    final land = ((progress - 0.7) / 0.3).clamp(0.0, 1.0);
    if (land > 0) {
      final center = _FlightPose.pathAt(1, area);
      final fade = 1 - land;
      canvas.drawCircle(
        center,
        40 + 90 * land,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * fade
          ..color = streak.withValues(alpha: 0.5 * fade),
      );
      final rays = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = sparkle.withValues(alpha: 0.7 * fade);
      for (var i = 0; i < 10; i++) {
        final angle = i / 10 * 2 * math.pi;
        final direction = Offset(math.cos(angle), math.sin(angle));
        canvas.drawLine(
          center + direction * (70 + 50 * land),
          center + direction * (86 + 70 * land),
          rays,
        );
      }
    }
  }

  void _drawSparkle(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_FlightTrailPainter old) =>
      old.progress != progress ||
      old.area != area ||
      old.streak != streak ||
      old.sparkle != sparkle;
}
