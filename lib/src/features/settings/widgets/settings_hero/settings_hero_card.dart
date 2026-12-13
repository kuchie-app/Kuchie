// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/motion/motion_tier.dart';

/// The card at the top of a settings page that explains it, with a small
/// drawing beside the text, as iOS Settings opens its own feature pages.
class SettingsHeroCard extends StatelessWidget {
  const SettingsHeroCard({
    super.key,
    required this.title,
    required this.description,
    this.art,
    this.below,
  });

  final String title;
  final String description;

  /// Beside the text, about 90 × 104.
  final Widget? art;

  /// Under the text, full width: a preview.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.theme.cardTheme.color ?? colors.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          description,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.35,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (art case final art?) ...[
                    const SizedBox(width: 16),
                    ExcludeSemantics(child: RepaintBoundary(child: art)),
                  ],
                ],
              ),
              if (below case final below?) ...[
                const SizedBox(height: 16),
                RepaintBoundary(child: below),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A controller for a settings drawing that loops at full motion and holds
/// [still] otherwise; its ticker stops while the page is covered.
AnimationController useSettingsLoop(
  BuildContext context, {
  required Duration period,
  double still = 1,
}) {
  final controller = useAnimationController(duration: period);
  final loops = context.motionLoops;
  useEffect(() {
    if (loops) {
      controller.repeat();
    } else {
      controller.value = still;
    }
    return null;
  }, [loops]);
  return controller;
}

/// A document dropping into a box, for Backup & Restore.
class BackupArt extends HookWidget {
  const BackupArt({super.key});

  @override
  Widget build(BuildContext context) {
    final loop = useSettingsLoop(
      context,
      period: const Duration(seconds: 4),
      still: .55,
    );
    final colors = context.theme.colorScheme;
    return SizedBox(
      width: 86,
      height: 104,
      child: CustomPaint(
        painter: _BackupPainter(
          loop,
          accent: colors.primary,
          box: colors.surfaceContainerHighest,
          lid: colors.outlineVariant,
          ink: colors.onPrimary.withValues(alpha: .55),
        ),
      ),
    );
  }
}

class _BackupPainter extends CustomPainter {
  _BackupPainter(
    this.t, {
    required this.accent,
    required this.box,
    required this.lid,
    required this.ink,
  }) : super(repaint: t);

  final Animation<double> t;
  final Color accent;
  final Color box;
  final Color lid;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    // 0–.55 falls in, .55–.8 rests, .8–1 fades for the next one.
    final fall = Curves.easeInCubic.transform((v / .55).clamp(0, 1));
    final fade = v < .8 ? 1.0 : 1 - (v - .8) / .2;
    final boxRect = RRect.fromLTRBR(
      13,
      size.height - 52,
      73,
      size.height - 6,
      const Radius.circular(10),
    );
    // The page, behind the box's front.
    final top = 4 + fall * 40;
    final page = RRect.fromLTRBR(
      27,
      top,
      59,
      top + 40,
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, size.width, size.height - 30));
    canvas.drawRRect(page, Paint()..color = accent.withValues(alpha: fade));
    final line = Paint()
      ..color = ink.withValues(alpha: ink.a * fade)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = top + 10 + i * 7;
      canvas.drawLine(Offset(34, y), Offset(i == 1 ? 46 : 52, y), line);
    }
    canvas.restore();
    canvas.drawRRect(boxRect, Paint()..color = box);
    canvas.drawRRect(
      RRect.fromLTRBR(
        13,
        size.height - 60,
        73,
        size.height - 52,
        const Radius.circular(4),
      ),
      Paint()..color = lid,
    );
  }

  @override
  bool shouldRepaint(_BackupPainter old) =>
      old.accent != accent || old.box != box || old.lid != lid;
}
