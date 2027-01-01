import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/device_name.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../../utils/theme/brand.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import 'diagram/fitted_label.dart';
import 'sync_step_list.dart';

/// What the stage shows while connecting to a server.
enum ConnectStageKind {
  /// Looking for the server: rings go out from this device, the link draws
  /// in and the server appears.
  find,

  /// Comparing the two libraries: a line scans across both.
  compare,

  /// Copying: pages travel to the server, changes come back.
  copy,

  /// Done: the link is solid and both ends get a check.
  done,
}

/// Seconds in one turn of the stage's clock. Every loop on the stage (1.2,
/// 1.6, 2.4, 4 and 5 seconds) fits a whole number of times.
const _clock = 240.0;

/// A small dark stage with this device on the left and the server on the
/// right, for the steps of connecting (design: SyncFlow). Light motion holds
/// the loops still and leaves out what travels; Off holds everything still.
class ConnectStage extends HookWidget {
  const ConnectStage({super.key, required this.kind, this.count, this.copied});

  final ConnectStageKind kind;

  /// Series on this device, on its screen.
  final int? count;

  /// While copying: series on this device so far, of how many.
  final ({int done, int total})? copied;

  @override
  Widget build(BuildContext context) {
    final tier = context.motionTier;
    final clock = useAnimationController(
      duration: const Duration(seconds: _clock ~/ 1),
    );
    final pop = useAnimationController(
      duration: const Duration(milliseconds: 1100),
    );
    useEffect(() {
      if (tier == MotionTier.full) {
        clock.repeat();
      } else {
        clock
          ..stop()
          ..value = 0;
      }
      return null;
    }, [tier]);
    useEffect(() {
      if (kind != ConnectStageKind.done) {
        pop.value = 0;
      } else if (tier == MotionTier.off) {
        pop.value = 1;
      } else {
        pop.forward(from: 0);
      }
      return null;
    }, [kind, tier]);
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
                  clock: clock,
                  pop: pop,
                  tier: tier,
                  count: count,
                  copied: copied,
                  colors: _StageColors.of(context),
                  tablet: kuchieOnTablet,
                  textScaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The stage's colours, from the theme. The design's dark stage maps onto
/// the darkest surface, so light mode gets a light one.
class _StageColors {
  const _StageColors({
    required this.accent,
    required this.success,
    required this.cyan,
    required this.frame,
    required this.body,
    required this.rim,
    required this.glyph,
    required this.ink,
    required this.onSuccess,
    required this.muted,
  });

  factory _StageColors.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _StageColors(
      accent: scheme.primary,
      success: BrandColors.of(context).success,
      cyan: SettingsTint.cyan,
      frame: scheme.onSurface.withValues(alpha: .88),
      body: scheme.surfaceContainerHigh,
      rim: scheme.outlineVariant,
      glyph: scheme.onSurfaceVariant,
      ink: scheme.onSurface,
      onSuccess: scheme.surfaceContainerLowest,
      muted: scheme.onSurfaceVariant,
    );
  }

  final Color accent;
  final Color success;
  final Color cyan;

  /// The device's outline, and its screen.
  final Color frame;
  final Color body;

  /// The server's ring, the return line and empty tracks.
  final Color rim;
  final Color glyph;
  final Color ink;
  final Color onSuccess;
  final Color muted;

  @override
  bool operator ==(Object other) =>
      other is _StageColors &&
      other.accent == accent &&
      other.success == success &&
      other.frame == frame &&
      other.body == body &&
      other.rim == rim &&
      other.glyph == glyph &&
      other.ink == ink &&
      other.onSuccess == onSuccess &&
      other.muted == muted;

  @override
  int get hashCode => Object.hash(
    accent,
    success,
    frame,
    body,
    rim,
    glyph,
    ink,
    onSuccess,
    muted,
  );
}

/// How the two libraries differ, on the same dark stage: one bar split into
/// only on this device, on both, and only on the server, with a key under
/// it. The parts grow in once.
class ConnectBars extends HookWidget {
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
    final success = BrandColors.of(context).success;
    final duration = context.motionDuration(const Duration(milliseconds: 1000));
    final grow = useAnimationController(duration: duration);
    useEffect(() {
      if (duration == Duration.zero) {
        grow.value = 1;
      } else {
        grow.forward(from: 0);
      }
      return null;
    }, const []);
    final parts = [
      (kuchieDeviceName, onlyHere, scheme.primary),
      (localText(context, 'Both', 'Keduanya'), both, success),
      ('Server', onlyServer, SettingsTint.cyan),
    ].where((part) => part.$2 > 0).toList();
    final total = parts.fold(0, (sum, part) => sum + part.$2);
    const curve = Cubic(.2, .8, .2, 1);
    return MergeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: scheme.surfaceContainerLowest,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 74),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: SizedBox(
                        height: 14,
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final room = box.maxWidth - 2 * (parts.length - 1);
                            return AnimatedBuilder(
                              animation: grow,
                              builder: (context, _) => Row(
                                children: [
                                  for (final (i, part) in parts.indexed) ...[
                                    if (i > 0) const SizedBox(width: 2),
                                    SizedBox(
                                      height: 14,
                                      width:
                                          room *
                                          part.$2 /
                                          total *
                                          curve.transform(
                                            Interval(
                                              i * .1,
                                              .8 + i * .1,
                                            ).transform(grow.value),
                                          ),
                                      child: ColoredBox(color: part.$3),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Wraps rather than overflows with large text.
                  Wrap(
                    alignment: parts.length == 1
                        ? WrapAlignment.start
                        : WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final part in parts)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: part.$3,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${part.$1} ${part.$2}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurface.withValues(
                                    alpha: .82,
                                  ),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grows from nothing past full size and settles, as a check pops in.
double _popScale(double t) {
  if (t <= 0) return 0;
  if (t >= 1) return 1;
  return t < .6 ? 1.18 * t / .6 : 1.18 - .18 * (t - .6) / .4;
}

class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.kind,
    required this.clock,
    required this.pop,
    required this.tier,
    required this.count,
    required this.copied,
    required this.colors,
    required this.tablet,
    required this.textScaler,
  }) : super(repaint: Listenable.merge([clock, pop]));

  final ConnectStageKind kind;
  final Animation<double> clock;
  final Animation<double> pop;
  final MotionTier tier;
  final int? count;
  final ({int done, int total})? copied;
  final _StageColors colors;
  final bool tablet;
  final TextScaler textScaler;

  /// Loops run, and what travels is drawn, only at full motion.
  bool get _full => tier == MotionTier.full;

  /// Seconds on the stage's clock.
  double get _t => clock.value * _clock;

  /// Where a loop of [period] seconds is, 0–1, started [delay] seconds late.
  double _loop(double period, [double delay = 0]) =>
      ((_t - delay) % period) / period;

  @override
  void paint(Canvas canvas, Size size) {
    // The design's stage is 334 wide; across, everything keeps its share.
    final sx = size.width / 334;
    switch (kind) {
      case ConnectStageKind.find:
        _find(canvas, sx);
      case ConnectStageKind.compare:
        _compare(canvas, size, sx);
      case ConnectStageKind.copy:
        _copy(canvas, sx);
      case ConnectStageKind.done:
        _done(canvas, sx);
    }
  }

  void _find(Canvas canvas, double sx) {
    final phone = Offset(90 * sx, 65);
    final server = Offset(249 * sx, 65);
    // Rings going out from this device.
    if (_full) {
      for (final delay in [0.0, 1.2]) {
        final p = Curves.easeOut.transform(_loop(2.4, delay));
        canvas.drawCircle(
          phone,
          24 * (.4 + 2.2 * p),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colors.accent.withValues(alpha: .7 * (1 - p)),
        );
      }
    }
    // The link draws in, then the server shows, every five seconds.
    final cycle = _full ? _loop(5) : 1.0;
    final drawn = Curves.easeInOut.transform(
      ((cycle - .55) / .2).clamp(0.0, 1.0),
    );
    final found = _full
        ? .25 +
              .75 *
                  Curves.easeInOut.transform(
                    ((cycle - .45) / .15).clamp(0.0, 1.0),
                  )
        : 1.0;
    final from = Offset(116 * sx, 65);
    final to = Offset(222 * sx, 65);
    if (drawn > 0) {
      canvas.drawLine(
        from,
        Offset.lerp(from, to, drawn)!,
        _stroke(colors.accent, 2),
      );
    }
    _phone(canvas, phone, label: count == null ? null : '${count!}');
    _server(canvas, server, opacity: found);
  }

  void _compare(Canvas canvas, Size size, double sx) {
    const top = 32.0;
    const tile = 18.0;
    const gap = 4.0;
    const columns = 4;
    const gridWidth = columns * tile + (columns - 1) * gap;
    void grid(double centerX, Color color, List<double> shades) {
      final left = centerX - gridWidth / 2;
      for (final (i, shade) in shades.indexed) {
        final x = left + (i % columns) * (tile + gap);
        final y = top + (i ~/ columns) * (tile + gap);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, tile, tile),
            const Radius.circular(3),
          ),
          Paint()..color = color.withValues(alpha: shade),
        );
      }
    }

    grid(100 * sx, colors.accent, const [
      1,
      1,
      1,
      .35,
      1,
      1,
      .35,
      1,
      1,
      .35,
      1,
      1,
    ]);
    grid(234 * sx, colors.cyan, const [1, .35, 1, 1, 1, 1, 1, .35, 1, 1, 1, 1]);

    // Two arrows between them.
    final mid = Offset(167 * sx, 65);
    canvas
      ..save()
      ..translate(mid.dx - 11, mid.dy - 11);
    canvas.drawPath(
      Path()
        ..moveTo(4, 8)
        ..lineTo(16, 8)
        ..lineTo(13, 5)
        ..moveTo(18, 14)
        ..lineTo(6, 14)
        ..lineTo(9, 17),
      _stroke(colors.muted, 1.8),
    );
    canvas.restore();

    // The scan line, down and up over both.
    final swing = _full ? _loop(2.4) : 0.0;
    final along = Curves.easeInOut.transform(
      swing < .5 ? swing * 2 : 2 - swing * 2,
    );
    final y = 30 + 46 * along;
    final from = Offset(48 * sx, y);
    final to = Offset(size.width - 48 * sx, y);
    canvas
      ..drawLine(
        from,
        to,
        _stroke(colors.ink.withValues(alpha: .35), 6)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawLine(from, to, _stroke(colors.ink.withValues(alpha: .8), 2));
  }

  void _copy(Canvas canvas, double sx) {
    final phone = Offset(78 * sx, 65);
    final server = Offset(243 * sx, 65);
    final left = 98 * sx;
    final right = 216 * sx;
    canvas
      ..drawLine(Offset(left, 60), Offset(right, 60), _stroke(colors.accent, 2))
      ..drawLine(Offset(right, 70), Offset(left, 70), _stroke(colors.rim, 2));
    if (_full) {
      double fade(double p) => p < .12
          ? p / .12
          : p > .88
          ? (1 - p) / .12
          : 1;
      // Pages on their way to the server.
      for (final delay in [0.0, .55, 1.1]) {
        final p = _loop(1.6, delay);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(left + (right - left) * p, 60),
              width: 9,
              height: 11,
            ),
            const Radius.circular(2),
          ),
          Paint()..color = colors.accent.withValues(alpha: fade(p)),
        );
      }
      // Changes coming back.
      for (final delay in [.3, 1.1]) {
        final p = _loop(1.6, delay);
        canvas.drawCircle(
          Offset(right - (right - left) * p, 70),
          3.5,
          Paint()..color = colors.success.withValues(alpha: fade(p)),
        );
      }
      _ripple(canvas, server, colors.accent, _loop(2.4));
    }
    final copied = this.copied;
    _phone(
      canvas,
      phone,
      label: copied == null
          ? (count == null ? null : '${count!}')
          : '${copied.done}/${copied.total}',
      bar: copied == null || copied.total == 0
          ? null
          : (copied.done / copied.total).clamp(0.0, 1.0),
    );
    _server(canvas, server);
  }

  void _done(Canvas canvas, double sx) {
    final phone = Offset(78 * sx, 65);
    final server = Offset(243 * sx, 65);
    canvas.drawLine(
      Offset(98 * sx, 65),
      Offset(216 * sx, 65),
      _stroke(colors.accent, 2),
    );
    if (_full) _ripple(canvas, server, colors.success, _loop(4));
    final phoneSize = _phoneSize;
    _phone(canvas, phone, label: count == null ? null : '${count!}');
    _server(canvas, server);
    // The phone's check comes a little after the server's.
    final seconds = pop.value * 1.1;
    _check(
      canvas,
      phone + Offset(phoneSize.width / 2, -phoneSize.height / 2),
      9,
      _popScale((seconds - .35) / .5),
    );
    _check(canvas, server + const Offset(21, 21), 10, _popScale(seconds / .5));
  }

  Size get _phoneSize => tablet ? const Size(56, 68) : const Size(40, 68);

  void _phone(Canvas canvas, Offset center, {String? label, double? bar}) {
    final size = _phoneSize;
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: size.width, height: size.height),
      Radius.circular(tablet ? 8 : 10),
    );
    canvas
      ..drawRRect(body, Paint()..color = colors.body)
      ..drawRRect(body.deflate(1.5), _stroke(colors.frame, 3));
    final text = label == null
        ? null
        : fittedLabel(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: colors.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            width: size.width - 10,
            textScaler: textScaler.clamp(maxScaleFactor: 1.2),
          );
    const barHeight = 3.0;
    const between = 3.0;
    final height =
        (text?.height ?? 0) + (bar == null ? 0 : barHeight + between);
    var y = center.dy - height / 2;
    if (text != null) {
      text.paint(canvas, Offset(center.dx - text.width / 2, y));
      y += text.height + between;
    }
    if (bar != null) {
      final track = Rect.fromLTWH(center.dx - 12, y, 24, barHeight);
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(track, const Radius.circular(2)),
          Paint()..color = colors.rim,
        )
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(track.left, y, track.width * bar, barHeight),
            const Radius.circular(2),
          ),
          Paint()..color = colors.accent,
        );
    }
  }

  void _server(Canvas canvas, Offset center, {double opacity = 1}) {
    if (opacity < 1) {
      canvas.saveLayer(
        Rect.fromCircle(center: center, radius: 30),
        Paint()..color = colors.ink.withValues(alpha: opacity),
      );
    }
    canvas
      ..drawCircle(center, 27, Paint()..color = colors.body)
      ..drawCircle(center, 26, _stroke(colors.rim, 2));
    // Two drives with a green light each.
    const scale = 22 / 26;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale)
      ..translate(-13, -12);
    final glyph = _stroke(colors.glyph, 1.6);
    final light = Paint()..color = colors.success;
    for (final top in [2.0, 14.0]) {
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(2, top, 22, 8),
            const Radius.circular(2.5),
          ),
          glyph,
        )
        ..drawCircle(Offset(7, top + 4), 1.6, light);
    }
    canvas.restore();
    if (opacity < 1) canvas.restore();
  }

  void _ripple(Canvas canvas, Offset center, Color color, double p) {
    final eased = Curves.easeOut.transform(p);
    canvas.drawCircle(
      center,
      27 * (1 + .8 * eased),
      _stroke(color.withValues(alpha: .5 * (1 - eased)), 2),
    );
  }

  void _check(Canvas canvas, Offset center, double radius, double scale) {
    if (scale <= 0) return;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale)
      ..drawCircle(Offset.zero, radius, Paint()..color = colors.success);
    final k = radius / 9;
    canvas
      ..drawPath(
        Path()
          ..moveTo(-4 * k, 0)
          ..lineTo(-1 * k, 3 * k)
          ..lineTo(4 * k, -3 * k),
        _stroke(colors.onSuccess, 1.8)..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..color = color;

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.kind != kind ||
      old.tier != tier ||
      old.count != count ||
      old.copied != copied ||
      old.colors != colors ||
      old.tablet != tablet ||
      old.textScaler != textScaler;
}

/// The mark of one step in a list of them, as the design draws it: a
/// spinning ring while it runs, a green check when done.
class ConnectStepMark extends HookWidget {
  const ConnectStepMark({super.key, required this.state, this.popDelay});

  final SyncStepState state;

  /// Pops the check in this long after it shows; null shows it at once.
  final Duration? popDelay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final success = BrandColors.of(context).success;
    final loops = context.motionLoops;
    final spin = useAnimationController(
      duration: const Duration(milliseconds: 1000),
    );
    final popDuration = context.motionDuration(
      const Duration(milliseconds: 500),
    );
    final pop = useAnimationController(duration: popDuration);
    final running = state == SyncStepState.running;
    useEffect(() {
      if (running && loops) {
        spin.repeat();
      } else {
        spin.stop();
      }
      return null;
    }, [running, loops]);
    final delay = switch (popDelay) {
      final popDelay? => context.motionDuration(popDelay),
      null => null,
    };
    useEffect(() {
      if (state != SyncStepState.done ||
          delay == null ||
          popDuration == Duration.zero) {
        pop.value = 1;
        return null;
      }
      pop.value = 0;
      var cancelled = false;
      Future<void>.delayed(delay, () {
        if (!cancelled) pop.forward(from: 0);
      });
      return () => cancelled = true;
    }, [state]);
    const size = 22.0;
    return SizedBox.square(
      dimension: size,
      child: switch (state) {
        SyncStepState.done => AnimatedBuilder(
          animation: pop,
          builder: (context, child) =>
              Transform.scale(scale: _popScale(pop.value), child: child),
          child: CustomPaint(
            painter: _MarkPainter(
              fill: success,
              tick: scheme.surfaceContainerLowest,
            ),
          ),
        ),
        SyncStepState.running => RotationTransition(
          turns: spin,
          child: CustomPaint(
            painter: _MarkPainter(
              ring: scheme.outlineVariant,
              arc: scheme.primary,
            ),
          ),
        ),
        SyncStepState.failed => CustomPaint(
          painter: _MarkPainter(fill: scheme.error, bang: scheme.onError),
        ),
        SyncStepState.skipped => CustomPaint(
          painter: _MarkPainter(
            ring: scheme.outlineVariant,
            dash: scheme.onSurfaceVariant,
          ),
        ),
        SyncStepState.waiting => CustomPaint(
          painter: _MarkPainter(ring: scheme.outlineVariant),
        ),
      },
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    this.fill,
    this.tick,
    this.ring,
    this.arc,
    this.bang,
    this.dash,
  });

  final Color? fill;
  final Color? tick;
  final Color? ring;
  final Color? arc;
  final Color? bang;
  final Color? dash;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    if (fill case final fill?) canvas.drawCircle(c, 10, Paint()..color = fill);
    if (tick case final tick?) {
      canvas.drawPath(
        Path()
          ..moveTo(6.5, 11.2)
          ..lineTo(9.5, 14.2)
          ..lineTo(15.5, 7.7),
        stroke(tick, 2),
      );
    }
    if (ring case final ring?) canvas.drawCircle(c, 9, stroke(ring, 2.4));
    if (arc case final arc?) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 9),
        -math.pi / 2,
        math.pi / 2,
        false,
        stroke(arc, 2.4),
      );
    }
    if (bang case final bang?) {
      canvas
        ..drawLine(
          c + const Offset(0, -5),
          c + const Offset(0, 1),
          stroke(bang, 2),
        )
        ..drawCircle(c + const Offset(0, 5), 1.2, Paint()..color = bang);
    }
    if (dash case final dash?) {
      canvas.drawLine(
        c - const Offset(4, 0),
        c + const Offset(4, 0),
        stroke(dash, 2),
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.fill != fill ||
      old.tick != tick ||
      old.ring != ring ||
      old.arc != arc ||
      old.bang != bang ||
      old.dash != dash;
}
