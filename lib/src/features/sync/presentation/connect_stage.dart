import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/device_name.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../local_collection/presentation/local_ui.dart';

/// What the stage shows while connecting to a server.
enum ConnectStageKind {
  /// Looking for the server: rings go out from it.
  find,

  /// Comparing the two libraries: a line scans across both.
  compare,

  /// Copying: pieces travel from this device to the server.
  copy,

  /// Done: the link turns solid and a check pops on the server.
  done,
}

/// A small dark stage with this device on the left and the server on the
/// right, for the steps of connecting. Light and Off motion hold it still.
class ConnectStage extends HookWidget {
  const ConnectStage({super.key, required this.kind});

  final ConnectStageKind kind;

  @override
  Widget build(BuildContext context) {
    final loops = context.motionLoops;
    final controller = useAnimationController(
      duration: const Duration(milliseconds: 1800),
    );
    useEffect(() {
      if (kind == ConnectStageKind.done) {
        if (loops) {
          controller.forward(from: 0);
        } else {
          controller.value = 1;
        }
      } else if (loops) {
        controller.repeat();
      } else {
        // Held still: the scan line in the middle, pieces spread out.
        controller.value = kind == ConnectStageKind.compare ? .25 : .5;
      }
      return null;
    }, [kind, loops]);
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: scheme.surfaceContainerLowest,
          child: SizedBox(
            height: 130,
            width: double.infinity,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _StagePainter(
                  kind: kind,
                  t: controller,
                  accent: scheme.primary,
                  onAccent: scheme.onPrimary,
                  ink: scheme.onSurface,
                  faint: scheme.outlineVariant,
                  tablet: kuchieOnTablet,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How the two libraries differ, as three bars on the same dark stage:
/// only on this device, on both, only on the server. They grow in once.
class ConnectBars extends StatelessWidget {
  const ConnectBars({
    super.key,
    required this.onlyHere,
    required this.both,
    required this.onlyServer,
  });

  final int onlyHere;
  final int both;
  final int onlyServer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final most = [onlyHere, both, onlyServer].reduce(math.max);
    Widget bar(String label, int count, double alpha) => Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            '$count',
            style: text.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: most == 0 ? 0 : count / most),
            duration: context.motionDuration(const Duration(milliseconds: 700)),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Container(
              width: 34,
              height: 4 + 56 * value,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: alpha),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
    return MergeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: scheme.surfaceContainerLowest,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            child: SizedBox(
              height: 112,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  bar(kuchieDeviceName, onlyHere, .55),
                  bar(localText(context, 'Both', 'Keduanya'), both, 1),
                  bar('Server', onlyServer, .55),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.kind,
    required this.t,
    required this.accent,
    required this.onAccent,
    required this.ink,
    required this.faint,
    required this.tablet,
  }) : super(repaint: t);

  final ConnectStageKind kind;
  final Animation<double> t;
  final Color accent;
  final Color onAccent;
  final Color ink;
  final Color faint;
  final bool tablet;

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    final cy = size.height / 2;
    final device = Offset(size.width * .24, cy);
    final server = Offset(size.width * .76, cy);
    final deviceSize = tablet ? const Size(52, 66) : const Size(36, 60);
    const radius = 24.0;
    final from = device.dx + deviceSize.width / 2 + 6;
    final to = server.dx - radius - 6;
    final done = kind == ConnectStageKind.done;
    final solid = done || kind == ConnectStageKind.copy;

    // The link.
    final link = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = solid ? accent.withValues(alpha: done ? 1 : .45) : faint;
    if (solid) {
      canvas.drawLine(Offset(from, cy), Offset(to, cy), link);
    } else {
      const dash = 6.0;
      final shift = kind == ConnectStageKind.find ? v * 2 * dash : 0.0;
      for (var x = from - 2 * dash + shift; x < to; x += 2 * dash) {
        final a = math.max(x, from);
        final b = math.min(x + dash, to);
        if (b > a) canvas.drawLine(Offset(a, cy), Offset(b, cy), link);
      }
    }

    // Rings going out from the server while it is looked for.
    if (kind == ConnectStageKind.find) {
      for (var i = 0; i < 3; i++) {
        final p = (v + i / 3) % 1;
        canvas.drawCircle(
          server,
          radius + p * 34,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = accent.withValues(alpha: (1 - p) * .5),
        );
      }
    }

    // Pieces on their way to the server.
    if (kind == ConnectStageKind.copy) {
      for (var i = 0; i < 3; i++) {
        final p = (v + i / 3) % 1;
        final x = from + (to - from) * p;
        final fade = p < .15
            ? p / .15
            : p > .85
            ? (1 - p) / .15
            : 1.0;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, cy), width: 10, height: 12),
            const Radius.circular(2.5),
          ),
          Paint()..color = accent.withValues(alpha: fade),
        );
      }
    }

    _device(canvas, device, deviceSize);
    _server(canvas, server, radius);

    // A line scanning across both libraries.
    if (kind == ConnectStageKind.compare) {
      final p = v < .5 ? v * 2 : 2 - v * 2;
      final x = size.width * (.12 + .76 * p);
      canvas.drawLine(
        Offset(x, cy - 44),
        Offset(x, cy + 44),
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = accent.withValues(alpha: .8),
      );
    }

    // The check, popping in once.
    if (done) {
      final pop = Curves.easeOutBack.transform(v.clamp(0, 1));
      final at = server + const Offset(radius * .75, -radius * .75);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(pop);
      canvas.drawCircle(Offset.zero, 11, Paint()..color = accent);
      canvas.drawPath(
        Path()
          ..moveTo(-4.5, .5)
          ..lineTo(-1.2, 3.8)
          ..lineTo(5, -3.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = onAccent,
      );
      canvas.restore();
    }
  }

  void _device(Canvas canvas, Offset center, Size size) {
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: size.width, height: size.height),
      Radius.circular(tablet ? 8 : 9),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ink,
    );
    // Tiles of the library on its screen.
    const tile = 7.0;
    const gap = 3.0;
    final columns = tablet ? 3 : 2;
    final width = columns * tile + (columns - 1) * gap;
    final left = center.dx - width / 2;
    final top = center.dy - 12;
    final paint = Paint()..color = accent.withValues(alpha: .8);
    for (var row = 0; row < 2; row++) {
      for (var column = 0; column < columns; column++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              left + column * (tile + gap),
              top + row * (tile + gap),
              tile,
              tile,
            ),
            const Radius.circular(1.5),
          ),
          paint,
        );
      }
    }
  }

  void _server(Canvas canvas, Offset center, double radius) {
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = accent.withValues(alpha: .16),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = accent,
    );
    final line = Paint()
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = accent;
    for (final dy in [-5.0, 5.0]) {
      canvas.drawLine(center + Offset(-9, dy), center + Offset(9, dy), line);
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.kind != kind ||
      old.accent != accent ||
      old.onAccent != onAccent ||
      old.ink != ink ||
      old.faint != faint ||
      old.tablet != tablet;
}
