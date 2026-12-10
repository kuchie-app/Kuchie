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

/// Letters for brushed titles (Apache 2.0,
/// `assets/licenses/permanent-marker-Apache-2.0.txt`).
const brushFontFamily = 'PermanentMarker';

/// A typeface as lettering measures it: [cap] is a capital's height as a
/// share of the font size, [stem] its upright stroke and [heaviest] the
/// most stroke added around it as shares of that height.
typedef _Font = ({
  String family,
  FontWeight weight,
  double cap,
  double stem,
  double heaviest,
});

const _Font _comic = (
  family: cleanFontFamily,
  weight: FontWeight.w700,
  cap: 0.69,
  stem: 0.156,
  heaviest: 0.12,
);

/// Already heavy: more stroke closes its letters' insides.
const _Font _brush = (
  family: brushFontFamily,
  weight: FontWeight.w400,
  cap: 0.754,
  stem: 0.24,
  heaviest: 0.04,
);

const _lineHeight = 1.12;

const _cleanStyle = TextStyle(height: _lineHeight, letterSpacing: 0);

const _smallest = 6.0;

/// The share of a box's width its widest word may take.
const _spare = 0.98;

/// The letters' width (space between them included) as a share of a
/// capital's height, about the same in both typefaces.
const _advance = 0.856;

/// How the original's letters were drawn, for the lettering to follow:
/// [squeeze] narrows them (1 as the font draws them), [bold] is the stroke
/// added around each, as a share of the font size, and [font] the typeface.
typedef _Face = ({double squeeze, double bold, _Font font});

const _Face _plain = (squeeze: 1, bold: 0, font: _comic);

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
    this.squeeze = 1,
    this.bold = 0,
    this.brush = false,
  });

  final String text;
  final Rect rect;
  final double fontSize;
  final Color ink;

  /// Text over art keeps an outline in the original's rim colour, so it
  /// reads on any background; not on a patch of one colour, where the
  /// original had none.
  final Color? outline;
  final double outlineWidth;

  /// Titles in columns: a soft shadow lifts them off the art.
  final bool shadow;

  /// The letters narrowed to this share of their width, as the original's.
  final double squeeze;

  /// A stroke of the ink around the letters, as a share of [fontSize]: as
  /// heavy as the original's.
  final double bold;

  /// Lettered with [brushFontFamily], as the original was brushed.
  final bool brush;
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
    var face = _faceOf(bubble, style, own, image);
    // The original's letter height: a capital is [_Font.cap] of the size.
    final start = math.max(
      _smallest,
      letter * (style.flat ? 0.95 : 0.8) / face.font.cap,
    );
    Rect area;
    // Other places the translation may go: the one lettered largest wins.
    final others = <Rect>[];
    if (style.flat) {
      // An inside with less room than the text had, or away from the text
      // (the next bubble's, where two bubbles touch), was measured wrong;
      // so was one that runs into another bubble (its text, or the space
      // its colour reaches, away from this text): where two bubbles touch,
      // their insides run into each other through the neck.
      // The one grown in the text's shape from its middle may be a little
      // smaller: it is where the text was, inside the outline.
      bool reachesOther(Rect inside) {
        for (var j = 0; j < texts.length; j++) {
          if (j == i) continue;
          final onText = inside.intersect(texts[j]);
          if (onText.width > 1 && onText.height > 1) return true;
          final area = bubbles[j].area;
          if (area == null) continue;
          final other = onImage(area);
          // A box both texts share (a caption box of a few items) is fine.
          if (other.overlaps(textRect)) continue;
          final onArea = inside.intersect(other);
          if (onArea.width > letter && onArea.height > letter) return true;
        }
        return false;
      }

      final insides = [
        for (final (r, share) in [(style.inside, 1.0), (style.wide, 0.85)])
          if (r != null)
            if (onImage(r) case final inside
                when inside.contains(textRect.center) &&
                    inside.width * inside.height >=
                        textRect.width * textRect.height * share &&
                    !reachesOther(inside))
              (inside, identical(r, style.wide)),
      ];
      if (insides.isNotEmpty) {
        // The bubble's empty inside, as measured on the cleaned page, a
        // little off its outline: the room the translation may take. It
        // stays where the original was and takes only as much as it needs,
        // so in a large box or panel it does not wander off to the middle.
        // Not stretched to the original's box: around lens-shaped text in a
        // round bubble its corners lie past the outline. The box of the
        // bubble's shape and the one of the text's shape (wider, in a
        // tall oval) are both tried.
        // Lines keep a little off the outline at the sides, where a long
        // line of narrow letters would touch it; the text's box reaches the
        // outline there, so it keeps half a letter off.
        Rect placed(Rect inside, {required double side}) {
          final room = Rect.fromCenter(
            center: inside.center,
            width: inside.width - letter * side,
            height: inside.height - letter * 0.2,
          );
          final own = textRect.intersect(room);
          return _placeIn(
            text,
            start,
            own.width > 0 && own.height > 0 ? own : room,
            room,
            face,
          );
        }

        Rect place((Rect, bool) inside) =>
            placed(inside.$1, side: inside.$2 ? 1.0 : 0.5);
        area = place(insides.first);
        others.addAll(insides.skip(1).map(place));
      } else {
        // The space the bubble's colour reaches, kept off a curved edge;
        // the translation stays at the original's place inside it.
        final reach = switch (bubble.area) {
          final a? => onImage(a).expandToInclude(textRect),
          null => textRect.inflate(letter * 0.3),
        };
        final room = Rect.fromCenter(
          center: reach.center,
          width: reach.width * 0.92,
          height: reach.height * 0.94,
        ).expandToInclude(textRect);
        area = _placeIn(text, start, textRect, room, face);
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
        final need = _width(text, start, face);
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
      // A translation far longer than its original (Korean and Japanese
      // say a phrase in a few letters) takes some of the art around it,
      // clear of other text, instead of spilling over the next text.
      if (!_fits(text, area.size, start * 0.8, face)) {
        final room = _keepClear(
          Rect.fromCenter(
            center: textRect.center,
            width: textRect.width * 2.5,
            height: textRect.height * 1.8,
          ),
          textRect,
          [
            for (var j = 0; j < texts.length; j++)
              if (j != i) texts[j],
          ],
        ).intersect(image).expandToInclude(area);
        area = _placeIn(text, start, textRect, room, face);
      }
    }
    final clear = [
      for (final a in [area, ...others])
        _keepClear(a, textRect, [
          for (var j = 0; j < texts.length; j++)
            if (j != i) texts[j],
        ]).intersect(image),
    ].where((a) => a.width >= 4 && a.height >= 4).toList();
    if (clear.isEmpty) continue;
    // Never smaller than [_smallest], unless the original was: a tiny
    // credit by a title may stay its own size rather than overflow.
    final floor = math.min(
      _smallest,
      math.max(3.0, letter * 0.8 / face.font.cap),
    );
    var size = 0.0;
    for (final a in clear) {
      final fitted = _fit(text, a.size, start, face, floor: floor);
      if (fitted > size + 0.01) {
        size = fitted;
        area = a;
      }
    }
    // A word wider than the box even at the smallest size is narrowed
    // further, then lettered smaller, but never broken across lines.
    final widest = _widestUnit(text, face);
    // A word as wide as the box to the last fraction may still break when
    // drawn: it keeps 2% to spare.
    if (widest * size > area.width * _spare) {
      face = (
        squeeze: math.max(0.55, face.squeeze * area.width / (widest * size)),
        bold: face.bold,
        font: face.font,
      );
      size = _fit(text, area.size, start, face, floor: floor);
      final narrowed = _widestUnit(text, face);
      if (narrowed * size > area.width * _spare) {
        size = math.max(3, area.width * _spare / narrowed);
      }
    }
    final ink = Color(style.ink);
    Color? outline;
    var outlineWidth = 0.0;
    // Letters on a patch of one colour (a title over a splash) had none.
    if (!style.flat && !title && !style.onTone) {
      final rim = Color(style.rim);
      outline = _distance(rim, ink) > 120
          ? rim
          : (ink.computeLuminance() < 0.4
                ? const Color(0xFFFFFFFF)
                : const Color(0xFF0F0F0F));
      outlineWidth = math.max(2, size * 0.09) + size * face.bold / 2;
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
        squeeze: face.squeeze,
        bold: face.bold,
        brush: identical(face.font, _brush),
      ),
    ));
  }
  // Nor is a roomy bubble lettered far larger than the rest: past the
  // page's usual size it stays at it, as the shrunk ones cannot grow. A
  // shout whose letters were measured far larger than the dialogue keeps
  // its size.
  bool shout(int i) =>
      bubbles[i].letterSize != null && letterOf(i) > pageLetter * 1.5;
  final fitted = [
    for (final (i, l) in out)
      if (styleOf(i)!.flat) l.fontSize,
  ]..sort();
  if (fitted.length < 2) return out;
  final most = fitted[(fitted.length - 1) ~/ 2] * 1.3;
  return [
    for (final (i, l) in out)
      if (styleOf(i)!.flat && l.fontSize > most && !shout(i))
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
            squeeze: l.squeeze,
            bold: l.bold,
            brush: l.brush,
          ),
        )
      else
        (i, l),
  ];
}

/// The original's letters as the lettering can follow them: brushed or not,
/// as narrow, from its words' width over [letter] (its height, on screen),
/// and as heavy, from [style]'s stroke. Narrowed only for capitals (small
/// letters have no one height to measure the width by) and never in
/// Japanese or Chinese.
_Face _faceOf(TextBubble bubble, BubbleStyle style, double letter, Rect image) {
  final cjk = isCjk(bubble.text);
  final font = style.rough && _brushHas(bubble.text) ? _brush : _comic;
  var squeeze = 1.0;
  final width = bubble.letterWidth;
  if (width != null &&
      bubble.letterSize != null &&
      bubble.caps &&
      letter > 0 &&
      !cjk) {
    squeeze = (width * image.width / letter / _advance).clamp(0.7, 1.0);
  }
  var bold = 0.0;
  if (style.weight case final weight?) {
    // Narrowed letters have narrower upright strokes, so more is added.
    final stem = math.min(weight, 0.3) / squeeze - font.stem;
    bold = (stem * font.cap).clamp(0.0, font.heaviest * font.cap);
  }
  return (squeeze: squeeze, bold: bold, font: font);
}

/// Whether [brushFontFamily] has every letter of [text]: it has the Latin
/// letters of Western Europe and common punctuation, so other text keeps
/// Comic Neue rather than mixing in the system's letters.
bool _brushHas(String text) => text.runes.every(
  (c) =>
      c == 0x0A ||
      (c >= 0x20 && c <= 0x7E) ||
      (c >= 0xA0 && c <= 0xFF) ||
      _brushExtra.contains(c),
);

const _brushExtra = {
  0x131, 0x141, 0x142, 0x152, 0x153, 0x160, 0x161, 0x178, 0x17D, 0x17E, //
  0x2010, 0x2011, 0x2013, 0x2014, 0x2018, 0x2019, 0x201A, 0x201C, 0x201D,
  0x201E, 0x2022, 0x2026, 0x2039, 0x203A, 0x20AC,
};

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

/// The style [face] letters at [size] with: heavier letters a little
/// apart, so they do not run into each other.
TextStyle _faceStyle(double size, _Face face) => _cleanStyle.copyWith(
  fontFamily: face.font.family,
  fontWeight: face.font.weight,
  fontSize: size,
  letterSpacing: size * face.bold / 2,
);

/// [text] at [size] laid out for [face]: widths in its own units, before
/// [_Face.squeeze] narrows them.
TextPainter _painter(String text, double size, _Face face) => TextPainter(
  text: TextSpan(text: text, style: _faceStyle(size, face)),
  textAlign: TextAlign.center,
  textDirection: TextDirection.ltr,
);

double _width(String text, double size, [_Face face = _plain]) {
  final painter = _painter(text, size, face)..layout();
  final width = painter.width * face.squeeze;
  painter.dispose();
  return width;
}

/// The widest piece of [text] that may not be broken across lines, at size
/// 1: a word (see [lineUnits]), or in Japanese and Chinese (no spaces) one
/// character.
double _widestUnit(String text, [_Face face = _plain]) {
  final spaceless = isCjk(text) && !text.trim().contains(RegExp(r'\s'));
  final units = spaceless ? text.characters : lineUnits(text);
  var widest = 0.0;
  for (final unit in units) {
    if (unit.trim().isEmpty) continue;
    widest = math.max(widest, _width(unit, 10, face) / 10);
  }
  return widest;
}

/// Where [text] goes in [room] (a bubble's or box's empty inside): around
/// [own], the original's place, as wide as it needs at size [size] and
/// moved only to stay in [room]; all of [room] when it needs that much.
Rect _placeIn(
  String text,
  double size,
  Rect own,
  Rect room, [
  _Face face = _plain,
]) {
  double heightAt(double width) {
    final painter = _painter(text, size, face)
      ..layout(maxWidth: width / face.squeeze);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  var width = math.min(
    room.width,
    math.max(own.width, _widestUnit(text, face) * size / _spare),
  );
  // Wider, a step at a time, until it is about as tall as the original.
  // One line as the font sets it, a hair over so rounding never counts.
  final tall = math.max(own.height * 1.25, heightAt(double.infinity) * 1.02);
  var height = heightAt(width);
  while (height > tall && width < room.width) {
    width = math.min(room.width, width + (room.width - own.width) / 8 + 1);
    height = heightAt(width);
  }
  height = math.min(room.height, math.max(height, own.height));
  double keep(double start, double length, double low, double high) =>
      start.clamp(low, math.max(low, high - length));
  return Rect.fromLTWH(
    keep(own.center.dx - width / 2, width, room.left, room.right),
    keep(own.center.dy - height / 2, height, room.top, room.bottom),
    width,
    height,
  );
}

/// Whether [text] at [size] fits [box] with no word broken across lines.
bool _fits(String text, Size box, double size, [_Face face = _plain]) {
  if (_widestUnit(text, face) * size > box.width) return false;
  final painter = _painter(text, size, face)
    ..layout(maxWidth: box.width / face.squeeze);
  final ok = painter.height <= box.height;
  painter.dispose();
  return ok;
}

/// The largest size up to [start] at which [text] fits [box] with no word
/// broken across lines, and not under [floor].
double _fit(
  String text,
  Size box,
  double start,
  _Face face, {
  double floor = _smallest,
}) {
  final widest = _widestUnit(text, face);
  var high = start;
  if (widest > 0) high = math.min(high, box.width * _spare / widest);
  high = math.max(floor, high);
  bool fits(double size) {
    final painter = _painter(text, size, face)
      ..layout(maxWidth: box.width / face.squeeze);
    final ok = painter.height <= box.height;
    painter.dispose();
    return ok;
  }

  if (fits(high)) return high;
  var low = floor;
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
    final face = (
      squeeze: layout.squeeze,
      bold: layout.bold,
      font: layout.brush ? _brush : _comic,
    );
    final bold = layout.fontSize * layout.bold;
    final style = _faceStyle(layout.fontSize, face).copyWith(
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
    final letters = Stack(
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
        if (bold > 0)
          text(
            style.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = bold
                ..strokeJoin = StrokeJoin.round
                ..color = layout.ink,
              shadows: const [],
            ),
          ),
      ],
    );
    if (layout.squeeze >= 1) return Center(child: letters);
    // Laid out as wide as the box before narrowing, so it wraps where the
    // layout measured it would.
    return LayoutBuilder(
      builder: (context, constraints) => OverflowBox(
        minWidth: 0,
        maxWidth: constraints.maxWidth / layout.squeeze,
        child: Transform.scale(
          scaleX: layout.squeeze,
          scaleY: 1,
          child: Center(child: letters),
        ),
      ),
    );
  }
}
