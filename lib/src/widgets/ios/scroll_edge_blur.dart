import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../utils/theme/brand.dart';

/// The blur behind a bar that content scrolls under: full strength at the top, thinning
/// out in steps over [fadeHeight] and gone at the bottom of [height], like
/// iOS's scroll edge instead of ending on a hard line.
///
/// The strips never overlap, so they share one backdrop read.
class ScrollEdgeBlur extends StatelessWidget {
  const ScrollEdgeBlur({
    super.key,
    required this.covered,
    required this.height,
    this.tint,
    this.tintStrength = _tint,
    this.fade = fadeHeight,
  });

  /// How tall the thinning-out part at the bottom is.
  final double fade;

  /// The shade laid over the blur; a dark scrim when null, for covers.
  /// Pages of text pass their own background, so rows fade into it.
  final Color? tint;

  /// The tint's opacity at full strength.
  final double tintStrength;

  static const fadeHeight = 56.0;
  static const bands = 16;
  static const _sigma = 6.0;
  static const _tint = .12;

  final double covered;
  final double height;

  Widget _band(double height, double strength, Color top, Color bottom) =>
      SizedBox(
        height: height,
        child: ClipRect(
          child: BackdropFilter.grouped(
            filter: ImageFilter.blur(
              sigmaX: _sigma * covered * strength,
              sigmaY: _sigma * covered * strength,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [top, bottom],
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final base = this.tint ?? OnImage.shadow;
    Color tint(double strength) =>
        base.withValues(alpha: tintStrength * covered * strength);
    final full = tint(1);
    final fade = math.min(this.fade, height);
    return BackdropGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (height > fade) _band(height - fade, 1, full, full),
          for (var i = 0; i < bands; i++)
            _band(
              fade / bands,
              1 - (i + .5) / bands,
              tint(1 - i / bands),
              tint(1 - (i + 1) / bands),
            ),
        ],
      ),
    );
  }
}
