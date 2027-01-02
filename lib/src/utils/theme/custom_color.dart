// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import 'oklch_contrast.dart';

/// White, black and the greys between them, which Material's palettes would
/// otherwise turn blue: a grey has no hue to build one from.
bool _isGrey(Color color) => Hct.fromInt(color.toARGB32()).chroma < 5;

/// The Custom theme: [picked] itself is the accent. Only where it can't be
/// read on the page, such as white on white, do texts and icons take the
/// nearest shade that can; filled buttons keep it (`ThemeData.accent`).
ColorScheme customScheme(Color picked, Brightness brightness) {
  final grey = _isGrey(picked);
  final seeded = ColorScheme.fromSeed(
    seedColor: picked,
    brightness: brightness,
    dynamicSchemeVariant: grey
        ? DynamicSchemeVariant.monochrome
        : DynamicSchemeVariant.tonalSpot,
  );
  final Color primary;
  if (contrastRatio(picked, seeded.surface) >= 3) {
    primary = picked;
  } else if (grey) {
    primary = seeded.onSurface;
  } else {
    primary = solveContrast(
      picked,
      seeded.surface,
      4.5,
      lighten: brightness == Brightness.dark,
    );
  }
  final scheme = seeded.copyWith(
    primary: primary,
    onPrimary: contrastingMonochromeForeground(primary),
  );
  if (!grey) return scheme;
  // Without a hue Material inverts this one: near black on a white page.
  return scheme.copyWith(
    primaryContainer: seeded.secondaryContainer,
    onPrimaryContainer: seeded.onSecondaryContainer,
  );
}

/// [color] as it is typed: FFFFFF.
String hexOf(Color color) => (color.toARGB32() & 0xFFFFFF)
    .toRadixString(16)
    .padLeft(6, '0')
    .toUpperCase();

/// The colour of a code as web pages and design apps write it: FFF, FFFFFF,
/// with a # or without. A see-through part (FFFF, FFFFFFFF) is left out.
/// Null while the code is not complete.
Color? colorOfHex(String code) {
  var digits = code.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(digits)) return null;
  if (digits.length == 3 || digits.length == 4) {
    digits = [for (final digit in digits.split('')) digit * 2].join();
  }
  if (digits.length != 6 && digits.length != 8) return null;
  return Color(0xFF000000 | int.parse(digits.substring(0, 6), radix: 16));
}
