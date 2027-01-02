// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/app_theme.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/utils/theme/app_theme_builder.dart';
import 'package:kuchie/src/utils/theme/material_you.dart';
import 'package:material_ui/material_ui.dart';

/// Shades as Android makes them: each has one lightness (the L of Lab), the
/// colour changes with the wallpaper. Greys stand in for every palette.
const _lightness = [
  100.0,
  99.0,
  95.0,
  90.0,
  80.0,
  70.0,
  60.0,
  49.6,
  40.0,
  30.0,
  20.0,
  10.0,
  0.0, //
];

int _grey(double lightness) {
  final y = lightness > 8
      ? pow((lightness + 16) / 116, 3).toDouble()
      : lightness / 903.3;
  final v = y <= .0031308 ? y * 12.92 : 1.055 * pow(y, 1 / 2.4) - .055;
  final c = (v * 255).round();
  return 0xFF000000 | c << 16 | c << 8 | c;
}

Map<String, Object?> _wallpaper() => {
  for (final name in WallpaperPalettes.names)
    name: [for (final l in _lightness) _grey(l)],
};

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + .05) / (min(x, y) + .05);
}

const _device = MethodChannel('kuchie/device');

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() {
    debugAndroidOverride = null;
    wallpaperPalettes.value = null;
    messenger.setMockMethodCallHandler(_device, null);
  });

  test('schemes from the wallpaper are readable in light and dark', () {
    final palettes = WallpaperPalettes.fromPlatform(_wallpaper())!;
    for (final brightness in Brightness.values) {
      final s = palettes.scheme(brightness);
      for (final (name, text, ground, least) in [
        ('onSurface', s.onSurface, s.surface, 7.0),
        ('onSurfaceVariant', s.onSurfaceVariant, s.surface, 4.5),
        (
          'onSurfaceVariant, high',
          s.onSurfaceVariant,
          s.surfaceContainerHighest,
          4.5,
        ),
        ('primary', s.primary, s.surface, 4.5),
        ('onPrimary', s.onPrimary, s.primary, 4.5),
        ('container', s.onSecondaryContainer, s.secondaryContainer, 4.5),
        ('error', s.error, s.surface, 4.5),
        ('outline', s.outline, s.surface, 3.0),
      ]) {
        expect(
          _contrast(text, ground),
          greaterThanOrEqualTo(least),
          reason: '${brightness.name}: $name',
        );
      }
      // Raised surfaces step away from the page, never back towards it.
      final steps = [
        s.surface,
        s.surfaceContainerLow,
        s.surfaceContainer,
        s.surfaceContainerHigh,
        s.surfaceContainerHighest,
      ].map((c) => c.computeLuminance()).toList();
      final sorted = [...steps]..sort();
      expect(
        steps,
        brightness == Brightness.dark ? sorted : sorted.reversed.toList(),
        reason: brightness.name,
      );
    }
  });

  test('a palette Android does not send whole is no palette', () {
    expect(WallpaperPalettes.fromPlatform(null), isNull);
    expect(
      WallpaperPalettes.fromPlatform(_wallpaper()..remove('accent3')),
      isNull,
    );
    expect(
      WallpaperPalettes.fromPlatform(_wallpaper()..['accent1'] = [0xFFFFFFFF]),
      isNull,
    );
  });

  test('without a wallpaper palette, Material You is Kuchie\'s own look', () {
    for (final brightness in Brightness.values) {
      expect(
        schemeFor(AppTheme.materialYou, brightness, Colors.red),
        schemeFor(AppTheme.indigoNight, brightness, Colors.red),
      );
    }
  });

  test(
    'only Android asks for the wallpaper, and only a new one repaints',
    () async {
      var asked = 0;
      var painted = 0;
      var data = _wallpaper();
      messenger.setMockMethodCallHandler(_device, (call) async {
        if (call.method == 'wallpaperPalettes') asked++;
        return data;
      });
      void count() => painted++;
      wallpaperPalettes.addListener(count);
      addTearDown(() => wallpaperPalettes.removeListener(count));

      debugAndroidOverride = false;
      await readWallpaperPalettes();
      expect(asked, 0);

      debugAndroidOverride = true;
      await readWallpaperPalettes();
      await readWallpaperPalettes();
      expect((asked, painted), (2, 1));

      data = _wallpaper()..['accent1'] = List.filled(13, 0xFF336699);
      await readWallpaperPalettes();
      expect((asked, painted), (3, 2));

      messenger.setMockMethodCallHandler(
        _device,
        (_) async => throw PlatformException(code: 'gone'),
      );
      await readWallpaperPalettes();
      expect(wallpaperPalettes.value, isNotNull);
    },
  );
}
