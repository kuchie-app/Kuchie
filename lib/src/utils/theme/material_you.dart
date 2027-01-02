// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/device_channel.dart';
import '../platform/platform_runtime.dart';

/// The colours Android 12 and later take from the wallpaper: five palettes
/// from light to dark (`android.R.color.system_accent1_0` and on).
class WallpaperPalettes {
  const WallpaperPalettes(this._tones);

  /// Android's thirteen shades, 0 (white) to 1000 (black).
  static const shades = [
    0, 10, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, //
  ];
  static const names = [
    'accent1',
    'accent2',
    'accent3',
    'neutral1',
    'neutral2',
  ];

  static WallpaperPalettes? fromPlatform(Map<String, Object?>? data) {
    if (data == null) return null;
    final tones = <String, List<Color>>{};
    for (final name in names) {
      final colors = data[name];
      if (colors is! List || colors.length != shades.length) return null;
      tones[name] = [for (final color in colors) Color((color as num).toInt())];
    }
    return WallpaperPalettes(tones);
  }

  final Map<String, List<Color>> _tones;

  Color _at(String palette, int shade) =>
      _tones[palette]![shades.indexOf(shade)];

  /// Between two shades Android names, for surfaces that sit in the gaps.
  Color _between(String palette, int from, int to, double t) =>
      Color.lerp(_at(palette, from), _at(palette, to), t)!;

  /// Material's roles by the tones Android's own apps give them.
  ColorScheme scheme(Brightness brightness) {
    if (brightness == Brightness.light) {
      return ColorScheme(
        brightness: brightness,
        primary: _at('accent1', 600),
        onPrimary: _at('accent1', 0),
        primaryContainer: _at('accent1', 100),
        onPrimaryContainer: _at('accent1', 900),
        secondary: _at('accent2', 600),
        onSecondary: _at('accent2', 0),
        secondaryContainer: _at('accent2', 100),
        onSecondaryContainer: _at('accent2', 900),
        tertiary: _at('accent3', 600),
        onTertiary: _at('accent3', 0),
        tertiaryContainer: _at('accent3', 100),
        onTertiaryContainer: _at('accent3', 900),
        error: const Color(0xFFB3261E),
        onError: Colors.white,
        errorContainer: const Color(0xFFF9DEDC),
        onErrorContainer: const Color(0xFF410E0B),
        surface: _between('neutral1', 10, 50, .25),
        onSurface: _at('neutral1', 900),
        onSurfaceVariant: _at('neutral2', 700),
        surfaceDim: _between('neutral1', 50, 100, .6),
        surfaceBright: _at('neutral1', 10),
        surfaceContainerLowest: _at('neutral1', 0),
        surfaceContainerLow: _between('neutral1', 10, 50, .7),
        surfaceContainer: _at('neutral1', 50),
        surfaceContainerHigh: _between('neutral1', 50, 100, .4),
        surfaceContainerHighest: _between('neutral1', 50, 100, .8),
        outline: _at('neutral2', 500),
        outlineVariant: _at('neutral2', 200),
        inverseSurface: _at('neutral1', 800),
        onInverseSurface: _at('neutral1', 50),
        inversePrimary: _at('accent1', 200),
        surfaceTint: Colors.transparent,
      );
    }
    return ColorScheme(
      brightness: brightness,
      primary: _at('accent1', 200),
      onPrimary: _at('accent1', 800),
      primaryContainer: _at('accent1', 700),
      onPrimaryContainer: _at('accent1', 100),
      secondary: _at('accent2', 200),
      onSecondary: _at('accent2', 800),
      secondaryContainer: _at('accent2', 700),
      onSecondaryContainer: _at('accent2', 100),
      tertiary: _at('accent3', 200),
      onTertiary: _at('accent3', 800),
      tertiaryContainer: _at('accent3', 700),
      onTertiaryContainer: _at('accent3', 100),
      error: const Color(0xFFF2B8B5),
      onError: const Color(0xFF601410),
      errorContainer: const Color(0xFF8C1D18),
      onErrorContainer: const Color(0xFFF9DEDC),
      surface: _between('neutral1', 900, 1000, .4),
      onSurface: _at('neutral1', 100),
      onSurfaceVariant: _at('neutral2', 200),
      surfaceDim: _between('neutral1', 900, 1000, .4),
      surfaceBright: _between('neutral1', 800, 700, .35),
      surfaceContainerLowest: _between('neutral1', 900, 1000, .6),
      surfaceContainerLow: _at('neutral1', 900),
      surfaceContainer: _between('neutral1', 900, 800, .2),
      surfaceContainerHigh: _between('neutral1', 900, 800, .6),
      surfaceContainerHighest: _between('neutral1', 800, 700, .15),
      outline: _at('neutral2', 400),
      outlineVariant: _at('neutral2', 700),
      inverseSurface: _at('neutral1', 100),
      onInverseSurface: _at('neutral1', 800),
      inversePrimary: _at('accent1', 600),
      surfaceTint: Colors.transparent,
    );
  }
}

/// The phone's palettes, read before the first frame and again whenever
/// Kuchie comes back, as the wallpaper may have changed. Null before
/// Android 12 and on other platforms.
final wallpaperPalettes = ValueNotifier<WallpaperPalettes?>(null);

String? _read;

Future<void> readWallpaperPalettes() async {
  if (!isAndroidRuntime) return;
  try {
    final data = await deviceChannel.invokeMapMethod<String, Object?>(
      'wallpaperPalettes',
    );
    final palettes = WallpaperPalettes.fromPlatform(data);
    if ('$data' == _read) return;
    _read = '$data';
    wallpaperPalettes.value = palettes;
  } on MissingPluginException {
    // An engine without the bridge, such as a background one.
  } on PlatformException {
    // Kuchie's colours stay.
  }
}
