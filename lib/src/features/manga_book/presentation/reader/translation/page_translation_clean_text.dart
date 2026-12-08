// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'page_clean.dart';
import 'page_translation_text.dart';

/// Letters for clean translation: bundled, so pages look the same on every
/// device (SIL OFL, `assets/licenses/comic-neue-OFL.txt`).
const cleanFontFamily = 'ComicNeue';

/// A capital's height as a share of Comic Neue Bold's font size.
const _capHeight = 0.69;

const _lineHeight = 1.12;

const _cleanStyle = TextStyle(
  fontFamily: cleanFontFamily,
  fontWeight: FontWeight.w700,
  height: _lineHeight,
  letterSpacing: 0,
);

const _smallest = 6.0;

/// Where and how one translation is lettered on a cleaned page.
class CleanTextLayout {
  const CleanTextLayout({
    required this.text,
    required this.rect,
    required this.fontSize,
    required this.ink,
    this.outline,
    this.outlineWidth = 0,
    this.shadow = false,
  });

  final String text;
  final Rect rect;
  final double fontSize;
  final Color ink;

  /// Text over art keeps an outline in the original's rim colour, so it
  /// reads on any background.
  final Color? outline;
  final double outlineWidth;

  /// Titles in columns: a soft shadow lifts them off the art.
  final bool shadow;
}

/// Lays out the translations of [bubbles] whose original was erased
/// ([styles], same order) on the page drawn at [image]. Others are left out.
List<(int, CleanTextLayout)> layoutCleanText(
  List<TextBubble> bubbles,
  List<BubbleStyle?> styles,
  Rect image,
) {
  Rect onImage(Rect r) => Rect.fromLTWH(
    image.left + r.left * image.width,
    image.top + r.top * image.height,
    r.width * image.width,
    r.height * image.height,
  );
  final texts = [for (final bubble in bubbles) onImage(bubble.rect)];
  double letterOf(int i) => switch (bubbles[i].letterSize) {
    final size? => size * image.height,
    null => math.min(texts[i].width, texts[i].height) * 0.6,
  };
  BubbleStyle? styleOf(int i) => i < styles.length ? styles[i] : null;
  // One letter size for the page's dialogue, as a letterer would: a bubble
  // measured small (ruby beside its text, a whisper) is not lettered at
  // half the size of the next; one with little room still shrinks to fit.
  final dialogue = [
    for (var i = 0; i < bubbles.length; i++)
      if (styleOf(i) case BubbleStyle(flat: true, erased: true)) letterOf(i),
  ]..sort();
  final pageLetter = dialogue.isEmpty ? 0.0 : dialogue[dialogue.length ~/ 2];
  final out = <(int, CleanTextLayout)>[];
  for (var i = 0; i < bubbles.length; i++) {
    final style = styleOf(i);
    if (style == null || !style.erased) continue;
    final bubble = bubbles[i];
    final textRect = texts[i];
    final own = letterOf(i);
    final letter = style.flat ? math.max(own, pageLetter * 0.85) : own;
    final text = bubble.caps ? bubble.text.toUpperCase() : bubble.text;
    final title = bubble.vertical;
    // The original's letter height: a capital is [_capHeight] of the size.
    final start = math.max(
      _smallest,
      letter * (style.flat ? 0.95 : 0.8) / _capHeight,
    );
    Rect area;
    if (style.flat) {
      final inside = switch (style.inside) {
        final r? => onImage(r),
        null => null,
      };
      // An inside with less room than the text had was measured wrong.
      if (inside != null &&
          inside.width * inside.height >= textRect.width * textRect.height) {
        // The bubble's empty inside, as measured on the cleaned page, a
        // little off its outline.
        area = Rect.fromCenter(
          center: inside.center,
          width: inside.width - letter * 0.2,
          height: inside.height - letter * 0.2,
        );
      } else {
        // Around the text, kept off a curved edge.
        area = switch (bubble.area) {
          final a? => onImage(a).expandToInclude(textRect),
          null => textRect.inflate(letter * 0.3),
        };
        area = Rect.fromCenter(
          center: area.center,
          width: area.width * 0.92,
          height: area.height * 0.94,
        );
      }
    } else if (title) {
      final width = math.max(textRect.width, textRect.height * 0.8);
      area = Rect.fromCenter(
        center: textRect.center,
        width: width,
        height: textRect.height,
      );
      final margin = letter * 0.25;
      area = Rect.fromLTRB(
        math.max(area.left, image.left + margin),
        area.top,
        math.min(area.right, image.right - margin),
        area.bottom,
      );
    } else {
      // Over art: where the text was; a single line may run a little
      // wider when its translation is longer.
      final single = textRect.height < letter * 1.6;
      var extra = letter * 0.1;
      if (single) {
        final need = _width(text, start);
        extra += math.min(
          math.max(0, need - textRect.width) / 2,
          textRect.width * 0.35,
        );
      }
      area = Rect.fromLTRB(
        textRect.left - extra,
        textRect.top - letter * 0.1,
        textRect.right + extra,
        textRect.bottom + letter * 0.1,
      );
    }
    area = _keepClear(area, textRect, [
      for (var j = 0; j < texts.length; j++)
        if (j != i) texts[j],
    ]).intersect(image);
    if (area.width < 4 || area.height < 4) continue;
    final size = _fit(text, area.size, start);
    final ink = Color(style.ink);
    Color? outline;
    var outlineWidth = 0.0;
    if (!style.flat && !title) {
      final rim = Color(style.rim);
      outline = _distance(rim, ink) > 120
          ? rim
          : (ink.computeLuminance() < 0.4
                ? const Color(0xFFFFFFFF)
                : const Color(0xFF0F0F0F));
      outlineWidth = math.max(2, size * 0.09);
    }
    out.add((
      i,
      CleanTextLayout(
        text: text,
        rect: area,
        fontSize: size,
        ink: ink,
        outline: outline,
        outlineWidth: outlineWidth,
        shadow: title && !style.flat,
      ),
    ));
  }
  // Nor is a roomy bubble lettered far larger than the rest: past the
  // page's usual size it stays at it, as the shrunk ones cannot grow.
  final fitted = [
    for (final (i, l) in out)
      if (styleOf(i)!.flat) l.fontSize,
  ]..sort();
  if (fitted.length < 2) return out;
  final most = fitted[(fitted.length - 1) ~/ 2] * 1.3;
  return [
    for (final (i, l) in out)
      if (styleOf(i)!.flat && l.fontSize > most)
        (
          i,
          CleanTextLayout(
            text: l.text,
            rect: l.rect,
            fontSize: most,
            ink: l.ink,
            outline: l.outline,
            outlineWidth: l.outlineWidth,
            shadow: l.shadow,
          ),
        )
      else
        (i, l),
  ];
}

/// [area] shrunk so it covers none of [others] (other bubbles' text): from
/// the side the other text lies on, seen from [own]'s centre.
Rect _keepClear(Rect area, Rect own, List<Rect> others) {
  var a = area;
  final c = own.center;
  for (final o in others) {
    if (!a.overlaps(o) || own.overlaps(o)) continue;
    if (o.left >= c.dx) {
      a = Rect.fromLTRB(a.left, a.top, math.min(a.right, o.left - 2), a.bottom);
    } else if (o.right <= c.dx) {
      a = Rect.fromLTRB(
        math.max(a.left, o.right + 2),
        a.top,
        a.right,
        a.bottom,
      );
    } else if (o.top >= c.dy) {
      a = Rect.fromLTRB(a.left, a.top, a.right, math.min(a.bottom, o.top - 2));
    } else {
      a = Rect.fromLTRB(
        a.left,
        math.max(a.top, o.bottom + 2),
        a.right,
        a.bottom,
      );
    }
  }
  return a;
}

double _distance(Color a, Color b) {
  final dr = (a.r - b.r) * 255, dg = (a.g - b.g) * 255, db = (a.b - b.b) * 255;
  return math.sqrt(dr * dr + dg * dg + db * db);
}

TextPainter _painter(String text, double size) => TextPainter(
  text: TextSpan(
    text: text,
    style: _cleanStyle.copyWith(fontSize: size),
  ),
  textAlign: TextAlign.center,
  textDirection: TextDirection.ltr,
);

double _width(String text, double size) {
  final painter = _painter(text, size)..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The largest size up to [start] at which [text] fits [box] with no word
/// broken across lines.
double _fit(String text, Size box, double start) {
  var widest = 0.0;
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isNotEmpty) widest = math.max(widest, _width(word, 10) / 10);
  }
  var high = start;
  if (widest > 0) high = math.min(high, box.width / widest);
  high = math.max(_smallest, high);
  bool fits(double size) {
    final painter = _painter(text, size)..layout(maxWidth: box.width);
    final ok = painter.height <= box.height;
    painter.dispose();
    return ok;
  }

  if (fits(high)) return high;
  var low = _smallest;
  if (!fits(low)) return low;
  for (var i = 0; i < 8; i++) {
    final mid = (low + high) / 2;
    if (fits(mid)) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return low;
}

/// One translation lettered in place of the original: no box, the
/// original's ink, an outline over art.
class CleanText extends StatelessWidget {
  const CleanText({super.key, required this.layout});

  final CleanTextLayout layout;

  @override
  Widget build(BuildContext context) {
    final style = _cleanStyle.copyWith(
      fontSize: layout.fontSize,
      shadows: layout.shadow
          ? [
              Shadow(
                color: const Color(0xC80A050F),
                offset: Offset(layout.fontSize * 0.04, layout.fontSize * 0.05),
                blurRadius: layout.fontSize * 0.15,
              ),
            ]
          : null,
    );
    Widget text(TextStyle style) => Text(
      layout.text,
      textAlign: TextAlign.center,
      // The size was fitted without the person's text scale.
      textScaler: TextScaler.noScaling,
      softWrap: true,
      overflow: TextOverflow.visible,
      style: style,
    );
    final outline = layout.outline;
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (outline != null)
            text(
              style.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = layout.outlineWidth * 2
                  ..strokeJoin = StrokeJoin.round
                  ..color = outline,
                shadows: const [],
              ),
            ),
          text(style.copyWith(color: layout.ink)),
        ],
      ),
    );
  }
}
