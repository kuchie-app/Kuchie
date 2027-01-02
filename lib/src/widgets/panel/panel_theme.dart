// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// The colours of a panel that slides over a page: solid, a step off the
/// page's own, with its cards a step further.
@immutable
class PanelColors extends ThemeExtension<PanelColors> {
  const PanelColors({
    required this.surface,
    required this.card,
    required this.track,
    required this.thumb,
    required this.hairline,
  });

  factory PanelColors.from(ColorScheme scheme) {
    Color step(Color from, double amount) =>
        Color.lerp(from, scheme.onSurface, amount)!;
    if (scheme.brightness == Brightness.light) {
      const card = Colors.white;
      return PanelColors(
        // A white page would leave white cards without an edge.
        surface: scheme.surface.computeLuminance() > .93
            ? step(scheme.surface, .05)
            : scheme.surface,
        card: card,
        track: step(card, .08),
        thumb: Colors.white,
        hairline: scheme.onSurface.withValues(alpha: .12),
      );
    }
    // A black page would give a black panel: start from a dark grey there.
    final surface = scheme.surface.computeLuminance() < .002
        ? black
        : step(scheme.surface, .05);
    final card = step(surface, .06);
    return PanelColors(
      surface: surface,
      card: card,
      track: step(card, .07),
      thumb: step(card, .2),
      hairline: scheme.onSurface.withValues(alpha: .13),
    );
  }

  /// The panel over a pure black page.
  static const black = Color(0xFF161618);

  /// What a slider is held by: white in both themes, as iOS draws it.
  static const knob = Colors.white;

  final Color surface;
  final Color card;

  /// Behind the choices of a segmented row, and the one chosen there.
  final Color track;
  final Color thumb;
  final Color hairline;

  static PanelColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<PanelColors>() ??
        PanelColors.from(theme.colorScheme);
  }

  @override
  PanelColors copyWith() => this;

  @override
  PanelColors lerp(PanelColors? other, double t) => other == null
      ? this
      : PanelColors(
          surface: Color.lerp(surface, other.surface, t)!,
          card: Color.lerp(card, other.card, t)!,
          track: Color.lerp(track, other.track, t)!,
          thumb: Color.lerp(thumb, other.thumb, t)!,
          hairline: Color.lerp(hairline, other.hairline, t)!,
        );
}

/// [theme] for what lies on a panel. A panel opened from a panel keeps the
/// first one's colours.
ThemeData panelTheme(ThemeData theme) {
  if (theme.extension<PanelColors>() != null) return theme;
  final scheme = theme.colorScheme;
  final colors = PanelColors.from(scheme);
  final ios = !kIsWeb && theme.platform == TargetPlatform.iOS;
  return theme.copyWith(
    colorScheme: scheme.copyWith(
      surface: colors.surface,
      surfaceContainerLow: colors.surface,
      surfaceContainer: colors.card,
      surfaceContainerHigh: colors.track,
      surfaceContainerHighest: colors.track,
      outlineVariant: colors.hairline,
    ),
    cardTheme: theme.cardTheme.copyWith(color: colors.card),
    dividerTheme: theme.dividerTheme.copyWith(color: colors.hairline),
    // Quiet icons: the accent is for what is chosen or switched on.
    listTileTheme: theme.listTileTheme.copyWith(
      iconColor: scheme.onSurfaceVariant,
      minTileHeight: ios ? 46 : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    ),
    extensions: [...theme.extensions.values, colors],
  );
}
