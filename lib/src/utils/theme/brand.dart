import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/custom_circular_progress_indicator.dart';
import '../../widgets/hover_tap_target.dart';
import '../motion/reduce_motion.dart';
import '../platform/platform_runtime.dart';
import 'oklch_contrast.dart';

/// Shared brand gradients and glow; use these components instead of inlining colors.

List<BoxShadow> brandGlow(Color accent) => [
  BoxShadow(
    color: accent.withValues(alpha: 0.35),
    blurRadius: 22,
    spreadRadius: -2,
    offset: const Offset(0, 5),
  ),
];

/// Theme colors Material's scheme has no slot for. Texts and icons take the
/// scheme's primary; filled buttons and badges [ThemeAccent.accent].
class BrandColors extends ThemeExtension<BrandColors> {
  const BrandColors({
    required this.success,
    this.neutral = false,
    this.navSelectedFill,
    this.accent,
  });

  final Color success;

  /// Monochrome light removes hues from genre chips and cover backdrops.
  final bool neutral;

  final Color? navSelectedFill;

  /// The Custom theme's colour exactly as picked. The scheme's primary is
  /// another shade of it where the picked one can't be read on the page.
  final Color? accent;

  Color accentOn(ColorScheme cs) => accent ?? cs.primary;

  Color onAccentOn(ColorScheme cs) => switch (accent) {
    final accent? => contrastingMonochromeForeground(accent),
    null => cs.onPrimary,
  };

  /// Draws the shape of a button that has the page's own colour.
  BorderSide accentEdgeOn(ColorScheme cs) => switch (accent) {
    final accent? when contrastRatio(accent, cs.surface) < 1.5 => BorderSide(
      color: cs.outline,
    ),
    _ => BorderSide.none,
  };

  /// Brighter in dark mode for text actions, except a colour the reader
  /// picked.
  Color brightAccentOn(ColorScheme cs) =>
      accent != null || cs.brightness == Brightness.light
      ? cs.primary
      : Color.lerp(cs.primary, Colors.white, 0.22)!;

  @override
  BrandColors copyWith({
    Color? success,
    bool? neutral,
    Color? navSelectedFill,
    Color? accent,
  }) => BrandColors(
    success: success ?? this.success,
    neutral: neutral ?? this.neutral,
    navSelectedFill: navSelectedFill ?? this.navSelectedFill,
    accent: accent ?? this.accent,
  );

  @override
  BrandColors lerp(ThemeExtension<BrandColors>? other, double t) {
    if (other is! BrandColors) return this;
    return BrandColors(
      success: Color.lerp(success, other.success, t)!,
      neutral: t < 0.5 ? neutral : other.neutral,
      navSelectedFill: Color.lerp(navSelectedFill, other.navSelectedFill, t),
      accent: accent == null || other.accent == null
          ? (t < 0.5 ? accent : other.accent)
          : Color.lerp(accent, other.accent, t),
    );
  }

  static BrandColors of(BuildContext context) => Theme.of(context)._brand;
}

extension ThemeAccent on ThemeData {
  BrandColors get _brand =>
      extension<BrandColors>() ??
      BrandColors(success: brandSuccessColor(colorScheme.brightness));

  /// For filled buttons and badges, with [onAccent] on it.
  Color get accent => _brand.accentOn(colorScheme);
  Color get onAccent => _brand.onAccentOn(colorScheme);
  BorderSide get accentEdge => _brand.accentEdgeOn(colorScheme);

  /// For text actions.
  Color get brightAccent => _brand.brightAccentOn(colorScheme);
}

/// Success green meets 4.5:1 contrast against the surface at each brightness.
Color brandSuccessColor(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xFF34E0A1)
    : const Color(0xFF00754A);

/// Star amber darkens in light mode to meet 3:1 contrast.
Color brandStarColor(Brightness brightness) =>
    brightness == Brightness.dark ? Colors.amber : const Color(0xFFB7791F);

/// Colors over cover art remain independent of the app theme.
abstract final class OnImage {
  static const text = Colors.white;
  static const shadow = Colors.black;
  static const scrim = Color(0xAA000000);
  static const lightThemeCoverHeroTopScrim = Color(0xA6000000);
  static const lightThemeCoverHeroMiddleScrim = Color(0xD9000000);
}

/// Shared reader chrome surface; high opacity preserves contrast over white pages.
Color readerNavSurface(ColorScheme cs) => cs.surface.withValues(
  alpha: isAndroidRuntime
      ? 1
      : cs.brightness == Brightness.dark
      ? 0.9
      : 0.95,
);

/// Stable label hue in 0–360 degrees.
double brandHueFor(String label) {
  var h = 0;
  for (final c in label.codeUnits) {
    h = (h * 31 + c) % 360;
  }
  return h.toDouble();
}

Widget _brandRow({
  required BuildContext context,
  required Widget label,
  Widget? icon,
  required bool expand,
  Color? content,
}) {
  final color = content ?? Theme.of(context).onAccent;
  return Row(
    mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (icon != null) ...[
        IconTheme.merge(
          data: IconThemeData(color: color, size: 20),
          child: icon,
        ),
        const SizedBox(width: 8),
      ],
      // Flexible allows long button labels to ellipsize.
      Flexible(
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          child: label,
        ),
      ),
    ],
  );
}

class BrandButton extends StatelessWidget {
  const BrandButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.loading = false,
    this.height = 46,
    this.expand = true,
  });

  final VoidCallback? onPressed;
  final Widget label;
  final Widget? icon;
  final bool loading;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final disabled = onPressed == null && !loading;
    if (isAndroidRuntime) {
      return SizedBox(
        height: height,
        child: FilledButton(
          onPressed: loading ? () {} : onPressed,
          child: loading
              ? MiniCircularProgressIndicator(
                  size: 16,
                  padding: const EdgeInsets.all(8),
                  color: theme.onAccent,
                )
              : _brandRow(
                  context: context,
                  label: label,
                  icon: icon,
                  expand: expand,
                  content: disabled
                      ? cs.onSurface.withValues(alpha: 0.38)
                      : theme.onAccent,
                ),
        ),
      );
    }
    // The theme's accent, as every filled button in the app.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: disabled ? cs.onSurface.withValues(alpha: 0.12) : theme.accent,
        borderRadius: BorderRadius.circular(14),
        border: disabled ? null : Border.fromBorderSide(theme.accentEdge),
        boxShadow: disabled ? null : brandGlow(theme.accent),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: loading ? null : onPressed,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: loading
                    ? MiniCircularProgressIndicator(
                        size: 16,
                        padding: const EdgeInsets.all(8),
                        color: theme.onAccent,
                      )
                    : _brandRow(
                        context: context,
                        label: label,
                        icon: icon,
                        expand: expand,
                        content: disabled
                            ? cs.onSurface.withValues(alpha: 0.38)
                            : theme.onAccent,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BrandGlassButton extends StatelessWidget {
  const BrandGlassButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.height = 46,
    this.expand = true,
  });

  final VoidCallback? onPressed;
  final Widget label;
  final Widget? icon;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = theme.brightAccent;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: _brandRow(
                  context: context,
                  label: label,
                  icon: icon,
                  expand: expand,
                  content: onPressed == null
                      ? cs.onSurface.withValues(alpha: 0.38)
                      : accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BrandCircleButton extends StatelessWidget {
  const BrandCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 42,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: cs.onSurface.withValues(alpha: 0.06),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: size * 0.55,
              color: Theme.of(context).brightAccent,
            ),
          ),
        ),
      ),
    );
  }
}

/// Filled reader navigation button; quarterTurns rotates chapter-skip glyphs.
class BrandFilledCircleButton extends StatelessWidget {
  const BrandFilledCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.color,
    this.size = 44,
    this.quarterTurns = 0,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;
  final double size;
  final int quarterTurns;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    return DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: RotatedBox(
              quarterTurns: quarterTurns,
              child: Icon(
                icon,
                size: size * 0.5,
                color: enabled
                    ? cs.primary
                    : cs.onSurface.withValues(alpha: 0.3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef ChipColors = ({Color fill, Color border, Color text});

final _lightChipColors = <int, ChipColors>{};

/// Genre chip colors use HCT in light mode to maintain contrast across hues.
ChipColors brandChipColors(double hue, Brightness brightness) {
  if (brightness == Brightness.dark) {
    return (
      fill: HSLColor.fromAHSL(0.16, hue, 0.70, 0.55).toColor(),
      border: HSLColor.fromAHSL(0.45, hue, 0.70, 0.60).toColor(),
      text: HSLColor.fromAHSL(1, hue, 0.85, 0.78).toColor(),
    );
  }
  // Cache the HCT solver result; integer hues bound this to 360 entries.
  return _lightChipColors.putIfAbsent(hue.round(), () {
    // Retain the genre color family across light and dark modes.
    final hct = Hct.fromInt(
      HSLColor.fromAHSL(1, hue, 0.85, 0.55).toColor().toARGB32(),
    ).hue;
    return (
      // Opaque fill keeps contrast independent of the theme surface.
      fill: Color(Hct.from(hct, 40, 92).toInt()),
      border: Color(Hct.from(hct, 40, 80).toInt()),
      text: Color(Hct.from(hct, 50, 34).toInt()),
    );
  });
}

class BrandChip extends StatelessWidget {
  const BrandChip({super.key, required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colors = BrandColors.of(context).neutral
        ? (
            fill: cs.surfaceContainer,
            border: cs.outlineVariant,
            text: cs.onSurface,
          )
        : brandChipColors(brandHueFor(label), cs.brightness);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.text,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
    if (onTap == null) return chip;
    return HoverTapTarget(
      builder: (context, hovered) => GestureDetector(
        onTap: onTap,
        child: Stack(
          children: [
            chip,
            Positioned.fill(
              child: AnimatedContainer(
                duration: Duration(
                  milliseconds: context.reduceMotion ? 0 : 120,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: cs.onSurface.withValues(alpha: hovered ? 0.08 : 0),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BrandFab extends StatelessWidget {
  const BrandFab({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
  });

  final VoidCallback? onPressed;
  final Widget label;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    if (isAndroidRuntime) {
      return FloatingActionButton.extended(
        heroTag: null,
        onPressed: onPressed,
        icon: icon,
        label: label,
      );
    }
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.accent,
        borderRadius: BorderRadius.circular(18),
        border: Border.fromBorderSide(theme.accentEdge),
        boxShadow: brandGlow(theme.accent),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: _brandRow(
              context: context,
              label: label,
              icon: icon,
              expand: false,
            ),
          ),
        ),
      ),
    );
  }
}
