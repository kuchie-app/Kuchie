import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../utils/device_name.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../../utils/motion/reduce_motion.dart';

/// The iPhone and the server tied by Kuchie's bookmark scarf. While
/// [working], the scarf flutters and paper pages ride it from the server to
/// the iPhone; when done it settles and the iPhone shows a tick.
///
/// One painter on one ticker, so it costs little on older iPhones; it holds
/// a still frame with Reduce Motion.
class ScarfLink extends StatefulWidget {
  const ScarfLink({super.key, required this.working, this.height = 132});

  final bool working;
  final double height;

  @override
  State<ScarfLink> createState() => _ScarfLinkState();
}

class _ScarfLinkState extends State<ScarfLink> with TickerProviderStateMixin {
  late final _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    value: widget.working ? 0 : 1,
  );
  late final _repaint = Listenable.merge([_loop, _settle]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(ScarfLink oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.working != widget.working) {
      if (context.reduceMotion) {
        _settle.value = widget.working ? 0 : 1;
      } else {
        widget.working ? _settle.reverse() : _settle.forward();
      }
      _run();
    }
  }

  void _run() {
    final animate =
        widget.working &&
        context.motionLoops &&
        TickerMode.valuesOf(context).enabled;
    if (animate && !_loop.isAnimating) {
      _loop.repeat();
    } else if (!animate && _loop.isAnimating) {
      _loop.stop();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: CustomPaint(
        painter: _ScarfPainter(
          loop: _loop,
          settle: _settle,
          repaint: _repaint,
          accent: scheme.primary,
          ink: scheme.onSurface,
          paper: Color.lerp(scheme.surface, scheme.onSurface, .9)!,
          surface: scheme.surface,
        ),
      ),
    );
  }
}

class _ScarfPainter extends CustomPainter {
  _ScarfPainter({
    required this.loop,
    required this.settle,
    required Listenable repaint,
    required this.accent,
    required this.ink,
    required this.paper,
    required this.surface,
  }) : super(repaint: repaint);

  final Animation<double> loop;
  final Animation<double> settle;
  final Color accent, ink, paper, surface;

  static const _pages = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final phone = Rect.fromCenter(
      center: Offset(size.width * .16, cy),
      width: kuchieOnTablet ? 52 : 40,
      height: 68,
    );
    final server = Rect.fromCenter(
      center: Offset(size.width * .84, cy),
      width: 60,
      height: 50,
    );
    final t = loop.value;
    final done = Curves.easeOutCubic.transform(settle.value);
    final start = Offset(server.left - 4, cy);
    final end = Offset(phone.right + 4, cy);

    // The scarf: a ribbon whose middle flutters and whose ends stay tied.
    final amplitude = 9 * (1 - done);
    Offset at(double u) {
      final x = start.dx + (end.dx - start.dx) * u;
      final wave = math.sin(2 * math.pi * (u * 1.4 - t * 2));
      return Offset(x, cy + amplitude * wave * math.sin(math.pi * u));
    }

    final ribbon = Path()..moveTo(start.dx, start.dy);
    for (var i = 1; i <= 40; i++) {
      final p = at(i / 40);
      ribbon.lineTo(p.dx, p.dy);
    }
    canvas
      ..drawPath(
        ribbon,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      // A fold line along the cloth.
      ..drawPath(
        ribbon.shift(const Offset(0, -1.6)),
        Paint()
          ..color = surface.withValues(alpha: .28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );

    // The scarf's forked tail, as on the app icon, hanging from the server.
    final tail = Path()
      ..moveTo(start.dx + 2, cy - 4)
      ..lineTo(start.dx + 2, cy + 22)
      ..lineTo(start.dx - 4, cy + 15)
      ..lineTo(start.dx - 10, cy + 22)
      ..lineTo(start.dx - 10, cy - 4)
      ..close();
    canvas.drawPath(tail, Paint()..color = accent);

    _server(canvas, server, t, done);
    _phone(canvas, phone, done);

    // Pages riding the scarf from the server to the iPhone.
    if (done < 1) {
      for (var i = 0; i < _pages; i++) {
        final u = (t * 2 + i / _pages) % 1;
        final fade = (math.min(u, 1 - u) * 8).clamp(0.0, 1.0) * (1 - done);
        final p = at(u);
        final slope = at(math.min(u + .02, 1)) - at(math.max(u - .02, 0));
        _page(canvas, p.translate(0, -13), slope.direction * .5, fade);
      }
    }
  }

  void _server(Canvas canvas, Rect rect, double t, double done) {
    final stroke = Paint()
      ..color = ink.withValues(alpha: .75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final unit = rect.height / 2 - 3;
    for (var i = 0; i < 2; i++) {
      final box = Rect.fromLTWH(
        rect.left,
        rect.top + i * (unit + 6),
        rect.width,
        unit,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(6)),
        stroke,
      );
      // The top light blinks while working.
      final on = i == 1 || done > .5 || (t * 6 % 1) < .5;
      canvas
        ..drawCircle(
          Offset(box.right - 10, box.center.dy),
          2.6,
          Paint()..color = on ? accent : ink.withValues(alpha: .25),
        )
        ..drawLine(
          Offset(box.left + 9, box.center.dy),
          Offset(box.left + 26, box.center.dy),
          stroke..strokeWidth = 1.6,
        );
    }
  }

  void _phone(Canvas canvas, Rect rect, double done) {
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        Paint()..color = surface,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        Paint()
          ..color = ink.withValues(alpha: .75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    // Only an iPhone has the Dynamic Island.
    if (!kuchieOnTablet) {
      canvas.drawLine(
        Offset(rect.center.dx - 6, rect.top + 6),
        Offset(rect.center.dx + 6, rect.top + 6),
        Paint()
          ..color = ink.withValues(alpha: .5)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    if (done <= 0) return;
    // The tick draws itself as the scarf settles.
    final c = rect.center;
    final tick = Path()
      ..moveTo(c.dx - 9, c.dy + 1)
      ..lineTo(c.dx - 2, c.dy + 8)
      ..lineTo(c.dx + 10, c.dy - 7);
    final metric = tick.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * done),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// A sheet with its top corner folded, the paper corner of the app icon.
  void _page(Canvas canvas, Offset center, double angle, double opacity) {
    if (opacity <= 0) return;
    const w = 13.0, h = 16.0, fold = 4.5;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(angle);
    final sheet = Path()
      ..moveTo(-w / 2, -h / 2)
      ..lineTo(w / 2 - fold, -h / 2)
      ..lineTo(w / 2, -h / 2 + fold)
      ..lineTo(w / 2, h / 2)
      ..lineTo(-w / 2, h / 2)
      ..close();
    canvas
      ..drawPath(sheet, Paint()..color = paper.withValues(alpha: opacity))
      ..drawPath(
        Path()
          ..moveTo(w / 2 - fold, -h / 2)
          ..lineTo(w / 2 - fold, -h / 2 + fold)
          ..lineTo(w / 2, -h / 2 + fold),
        Paint()
          ..color = accent.withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      )
      ..drawLine(
        Offset(-w / 2 + 3, 1),
        Offset(w / 2 - 3, 1),
        Paint()
          ..color = ink.withValues(alpha: .35 * opacity)
          ..strokeWidth = 1.2,
      )
      ..drawLine(
        Offset(-w / 2 + 3, 4.5),
        Offset(w / 2 - 5, 4.5),
        Paint()
          ..color = ink.withValues(alpha: .35 * opacity)
          ..strokeWidth = 1.2,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ScarfPainter old) =>
      old.accent != accent ||
      old.ink != ink ||
      old.paper != paper ||
      old.surface != surface;
}
