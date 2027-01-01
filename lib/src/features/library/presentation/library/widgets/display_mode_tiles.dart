// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/panel/panel_theme.dart';

/// The ways to show the library side by side, each as a small drawing.
class DisplayModeTiles extends StatelessWidget {
  const DisplayModeTiles({
    super.key,
    required this.modes,
    required this.labelOf,
    required this.value,
    required this.onChanged,
  });

  final List<DisplayMode> modes;
  final String Function(DisplayMode mode) labelOf;
  final DisplayMode value;
  final ValueChanged<DisplayMode> onChanged;

  /// The least a label shrinks to before the tiles scroll sideways instead.
  static const _least = .9;
  static const _gap = 6.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
    // Five labels share the width: very large text would leave a letter a
    // line.
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final style = context.theme.textTheme.labelSmall?.copyWith(
            letterSpacing: 0,
            height: 1.2,
          );
          final word = _longestWord(context, style) + _gap + 1;
          final width = math.max(
            (constraints.maxWidth - 16) / modes.length,
            word * _least,
          );
          final tiles = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final mode in modes)
                SizedBox(
                  width: width,
                  child: _tile(
                    context,
                    mode,
                    style?.copyWith(
                      fontSize:
                          (style.fontSize ?? 11) * math.min(1, width / word),
                    ),
                  ),
                ),
            ],
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: tiles,
          );
        },
      ),
    ),
  );

  /// No label is ever broken inside a word.
  double _longestWord(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var longest = 0.0;
    for (final mode in modes) {
      painter
        ..text = TextSpan(
          text: labelOf(mode),
          style: style?.copyWith(fontWeight: FontWeight.w700),
        )
        ..layout();
      longest = math.max(longest, painter.minIntrinsicWidth);
    }
    painter.dispose();
    return longest;
  }

  Widget _tile(BuildContext context, DisplayMode mode, TextStyle? style) {
    final theme = context.theme;
    final ink = theme.colorScheme.onSurfaceVariant;
    final chosen = mode == value;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      label: labelOf(mode),
      onTap: () => onChanged(mode),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(mode),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _gap / 2),
          child: Column(
            children: [
              Container(
                constraints: const BoxConstraints(maxWidth: 76),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    width: 2,
                    color: theme.brightAccent.withValues(alpha: chosen ? 1 : 0),
                  ),
                ),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: PanelColors.of(context).track,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: CustomPaint(
                      painter: _ModePainter(
                        mode,
                        cover: ink.withValues(alpha: .62),
                        text: ink.withValues(alpha: .34),
                        mirrored:
                            Directionality.of(context) == TextDirection.rtl,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                labelOf(mode),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: style?.copyWith(
                  color: chosen ? theme.colorScheme.onSurface : ink,
                  fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A page of covers and lines of text, laid out as [mode] lays out a library.
class _ModePainter extends CustomPainter {
  const _ModePainter(
    this.mode, {
    required this.cover,
    required this.text,
    required this.mirrored,
  });

  final DisplayMode mode;
  final Color cover;
  final Color text;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    if (mirrored) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    // Drawn on a 60 by 60 sheet.
    canvas.scale(size.width / 60, size.height / 60);
    final covers = Paint()..color = cover;
    final lines = Paint()..color = text;
    void box(double x, double y, double w, double h, Paint paint) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            const Radius.circular(2),
          ),
          paint,
        );
    switch (mode) {
      case DisplayMode.list:
        for (var i = 0; i < 4; i++) {
          box(8, 9 + i * 11.4, 44, 7.6, covers);
        }
      case DisplayMode.descriptiveList:
        for (var i = 0; i < 3; i++) {
          final y = 8.5 + i * 15.2;
          box(8, y, 11, 12.6, covers);
          box(23, y + 1, 29, 4.2, covers);
          box(23, y + 7.4, 21, 3.4, lines);
        }
      case DisplayMode.grid:
        for (var i = 0; i < 4; i++) {
          final x = 8 + (i % 2) * 23.0;
          final y = 8 + (i ~/ 2) * 23.0;
          box(x, y, 21, 21, covers);
          box(x + 3, y + 15, 13, 3, lines);
        }
      case DisplayMode.comfortableGrid:
        for (var i = 0; i < 4; i++) {
          final x = 8 + (i % 2) * 23.0;
          final y = 8 + (i ~/ 2) * 23.0;
          box(x, y, 21, 14, covers);
          box(x, y + 16, 15, 3, lines);
        }
      case DisplayMode.coverOnly:
        for (var i = 0; i < 6; i++) {
          box(8 + (i % 3) * 15.2, 8 + (i ~/ 3) * 23.0, 13.6, 21, covers);
        }
    }
  }

  @override
  bool shouldRepaint(_ModePainter old) =>
      mode != old.mode ||
      cover != old.cover ||
      text != old.text ||
      mirrored != old.mirrored;
}
