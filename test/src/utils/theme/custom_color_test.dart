import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/app_theme.dart';
import 'package:kuchie/src/utils/theme/app_theme_builder.dart';
import 'package:kuchie/src/utils/theme/brand.dart';
import 'package:kuchie/src/utils/theme/custom_color.dart';
import 'package:kuchie/src/utils/theme/oklch_contrast.dart';
import 'package:material_ui/material_ui.dart';

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

ThemeData _theme(Color color, Brightness brightness, {bool amoled = false}) =>
    buildAppTheme(
      theme: AppTheme.custom,
      brightness: brightness,
      customSeed: color,
      amoled: amoled,
    );

/// How far a colour is from grey.
double _tint(Color color) {
  final parts = [color.r, color.g, color.b]..sort();
  return parts.last - parts.first;
}

void main() {
  test('filled buttons have exactly the picked colour', () {
    for (final color in [...kReadyColors, const Color(0xFF123456)]) {
      for (final brightness in Brightness.values) {
        final theme = _theme(color, brightness);
        final what = '${hexOf(color)} ${brightness.name}';
        expect(theme.accent, color, reason: what);
        expect(
          theme.filledButtonTheme.style!.backgroundColor!.resolve({}),
          color,
          reason: what,
        );
        expect(
          contrastRatio(theme.onAccent, color),
          greaterThanOrEqualTo(4.5),
          reason: what,
        );
        // A button as white as the page gets an edge.
        expect(
          theme.accentEdge.style == BorderStyle.solid,
          contrastRatio(color, theme.colorScheme.surface) < 1.5,
          reason: what,
        );
      }
    }
  });

  test('texts take another shade only where the colour cannot be read', () {
    for (final color in [...kReadyColors, const Color(0xFF123456)]) {
      for (final brightness in Brightness.values) {
        final scheme = _theme(color, brightness).colorScheme;
        final what = '${hexOf(color)} ${brightness.name}';
        final ratio = contrastRatio(color, scheme.surface);
        if (ratio >= 3) {
          expect(scheme.primary, color, reason: what);
        } else {
          expect(
            contrastRatio(scheme.primary, scheme.surface),
            greaterThanOrEqualTo(4.5),
            reason: what,
          );
        }
        expect(
          contrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
          reason: what,
        );
      }
    }
  });

  test('white, black and greys bring no blue', () {
    for (final color in [_white, _black, const Color(0xFF808080)]) {
      for (final brightness in Brightness.values) {
        final scheme = _theme(color, brightness).colorScheme;
        for (final part in [
          scheme.primary,
          scheme.primaryContainer,
          scheme.secondary,
          scheme.secondaryContainer,
          scheme.tertiary,
          scheme.surface,
          scheme.surfaceContainer,
          scheme.surfaceContainerHighest,
          scheme.onSurface,
          scheme.onSurfaceVariant,
          scheme.outline,
          scheme.outlineVariant,
        ]) {
          expect(
            _tint(part),
            lessThan(.01),
            reason: '${hexOf(color)} ${brightness.name} ${hexOf(part)}',
          );
        }
      }
    }
  });

  test('white stays readable on a white page, black on a black one', () {
    final light = _theme(_white, Brightness.light).colorScheme;
    expect(light.primary, light.onSurface);
    final dark = _theme(_black, Brightness.dark, amoled: true).colorScheme;
    expect(dark.surface, _black);
    expect(dark.primary, dark.onSurface);
    for (final scheme in [light, dark]) {
      expect(
        contrastRatio(scheme.primary, scheme.primaryContainer),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('Kuchie\'s own themes keep their accent', () {
    for (final theme in AppTheme.values.where((t) => t.hasTokens)) {
      for (final brightness in Brightness.values) {
        final built = buildAppTheme(
          theme: theme,
          brightness: brightness,
          customSeed: _white,
          amoled: false,
        );
        expect(built.accent, built.colorScheme.primary);
        expect(built.onAccent, built.colorScheme.onPrimary);
        expect(built.accentEdge, BorderSide.none);
      }
    }
  });

  test('a code is read as web pages write it', () {
    for (final code in ['fff', 'FFFF', '#ffffff', ' FFFFFF ', 'ffffffff']) {
      expect(colorOfHex(code), _white, reason: code);
    }
    expect(colorOfHex('1a2'), const Color(0xFF11AA22));
    expect(colorOfHex('12345680'), const Color(0xFF123456));
    for (final code in ['', '#', 'f', 'ff', 'fffff', 'fffffff', 'white']) {
      expect(colorOfHex(code), isNull, reason: code);
    }
    expect(hexOf(const Color(0xFF00000A)), '00000A');
  });
}
