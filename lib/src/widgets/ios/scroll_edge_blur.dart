import 'dart:math' as math;
import 'dart:ui'
    show FragmentProgram, ImageFilter, PictureRecorder, SceneBuilder;

import 'package:material_ui/material_ui.dart';

import '../../utils/theme/brand.dart';

/// The blur behind a bar that content scrolls under: full strength at the
/// top, thinning out smoothly over [fade] and gone at the bottom of
/// [height], like iOS's scroll edge instead of ending on a hard line.
///
/// One shader blur whose strength changes per pixel row, so it shows no
/// seams. Without shader filters (no Impeller) it falls back to strips of
/// falling strength that share one backdrop read.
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
  // Light, as Tachimanga: covers stay recognisable under the title.
  static const _sigma = 2.0;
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

  /// The progressive blur, loaded once where shader filters work.
  static FragmentProgram? _program;
  static final Future<void>? _loading = ImageFilter.isShaderFilterSupported
      ? FragmentProgram.fromAsset(
          'shaders/progressive_blur.frag',
        ).then<void>((program) => _program = program, onError: (Object _) {})
      : null;

  /// Loads the blur and draws it once, unseen. Without this the first list
  /// that scrolled stood still for it: strips while it loaded, then the wait
  /// for the graphics chip to take in the shader.
  static Future<void> warmUp() async {
    await _loading;
    final program = _program;
    if (program == null) return;
    final recorder = PictureRecorder();
    Canvas(recorder).drawColor(OnImage.shadow, BlendMode.src);
    final picture = recorder.endRecording();
    final builder = SceneBuilder()
      ..addPicture(Offset.zero, picture)
      ..pushBackdropFilter(_filter(program, full: 4, end: 16, sigma: _sigma))
      ..pop();
    final scene = builder.build();
    try {
      (await scene.toImage(16, 16)).dispose();
    } finally {
      scene.dispose();
      picture.dispose();
    }
  }

  /// Full strength down to pixel row [full], gone at row [end].
  static ImageFilter _filter(
    FragmentProgram program, {
    required double full,
    required double end,
    required double sigma,
  }) {
    ImageFilter pass(double dx, double dy) {
      final shader = program.fragmentShader()
        ..setFloat(2, full)
        ..setFloat(3, end)
        ..setFloat(4, sigma)
        ..setFloat(5, dx)
        ..setFloat(6, dy);
      return ImageFilter.shader(shader);
    }

    return ImageFilter.compose(outer: pass(0, 1), inner: pass(1, 0));
  }

  @override
  Widget build(BuildContext context) {
    _loading; // Starts the load on first use.
    final program = _program;
    if (program == null) return _strips();
    final fade = math.min(this.fade, height);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final base = tint ?? OnImage.shadow;
    final start = height <= 0 ? 0.0 : (height - fade) / height;
    return ClipRect(
      child: BackdropFilter(
        // Sits at the top of the screen: rows count from there.
        filter: _filter(
          program,
          full: (height - fade) * ratio,
          end: height * ratio,
          sigma: _sigma * covered * ratio,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            // The shade follows the blur's strength.
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                for (var i = 0; i <= _steps; i++)
                  base.withValues(
                    alpha:
                        tintStrength *
                        covered *
                        (i == 0
                            ? 1
                            : Curves.easeInOut.transform(
                                1 - (i - 1) / (_steps - 1),
                              )),
                  ),
              ],
              stops: [
                0,
                for (var i = 1; i <= _steps; i++)
                  start + (1 - start) * (i - 1) / (_steps - 1),
              ],
            ),
          ),
          child: SizedBox(height: height),
        ),
      ),
    );
  }

  /// Steps of the shade's gradient; smooth between them.
  static const _steps = 12;

  Widget _strips() {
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
