// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'page_translation_text.dart';

/// Looks at the page around each bubble's text: the colour behind the text
/// and how far that colour reaches (the inside of the speech bubble or
/// caption box). Bubbles whose insides turn out to be the same, such as
/// lines Vision read as separate paragraphs, become one.
///
/// [rgba] is the page as drawn, [width] × [height] pixels.
List<TextBubble> fitBubblesToPage(
  List<TextBubble> bubbles,
  Uint8List rgba,
  int width,
  int height,
) {
  if (bubbles.isEmpty || width <= 0 || height <= 0) return bubbles;
  if (rgba.length < width * height * 4) return bubbles;
  final page = _Pixels(rgba, width, height);
  // Letters of any bubble do not stop another from growing: lines of one
  // speech bubble are often read as separate paragraphs.
  final letters = [
    for (final bubble in bubbles)
      Rect.fromLTRB(
        bubble.rect.left * width,
        bubble.rect.top * height,
        bubble.rect.right * width,
        bubble.rect.bottom * height,
      ).inflate(2),
  ];
  final fitted = [
    for (final bubble in bubbles) _fit(bubble, page, letters) ?? bubble,
  ];
  return _mergeSameArea(fitted, width / height);
}

TextBubble? _fit(TextBubble bubble, _Pixels page, List<Rect> letters) {
  final w = page.width.toDouble(), h = page.height.toDouble();
  final text = Rect.fromLTRB(
    (bubble.rect.left * w).floorToDouble(),
    (bubble.rect.top * h).floorToDouble(),
    (bubble.rect.right * w).ceilToDouble(),
    (bubble.rect.bottom * h).ceilToDouble(),
  ).intersect(Rect.fromLTWH(0, 0, w, h));
  if (text.width < 2 || text.height < 2) return null;

  final step = math.max(2.0, math.min(w, h) * 0.006);
  final pageRect = Rect.fromLTWH(0, 0, w, h);
  // Vision's box can sit tight on the letters: start a little outside it,
  // where there is more paper than ink.
  final start = text.inflate(step * 1.5).intersect(pageRect);
  // The paper's colour shows best just around the letters.
  final ring = math.max(3.0, math.min(text.width, text.height) * 0.35);
  final background = page.dominantColor(
    text.inflate(ring).intersect(pageRect),
    skip: text,
  );
  if (background == null) return null;

  // Grow one step per side in turn while the new strip is all background:
  // stops at the bubble's outline, or at once on art and screentone.
  final reach = math.max(text.width, text.height) * 1.2;
  var area = start;
  final open = [true, true, true, true]; // left, top, right, bottom
  while (open.contains(true)) {
    for (var side = 0; side < 4; side++) {
      if (!open[side]) continue;
      final strip = switch (side) {
        0 => Rect.fromLTRB(area.left - step, area.top, area.left, area.bottom),
        1 => Rect.fromLTRB(area.left, area.top - step, area.right, area.top),
        2 => Rect.fromLTRB(
          area.right,
          area.top,
          area.right + step,
          area.bottom,
        ),
        _ => Rect.fromLTRB(
          area.left,
          area.bottom,
          area.right,
          area.bottom + step,
        ),
      };
      final grown = area.expandToInclude(strip);
      final tooFar =
          strip.left < 0 ||
          strip.top < 0 ||
          strip.right > w ||
          strip.bottom > h ||
          grown.width - text.width > reach * 2 ||
          grown.height - text.height > reach * 2;
      if (tooFar || !page.isAll(strip, background, skip: letters)) {
        open[side] = false;
      } else {
        area = grown;
      }
    }
  }
  // Keep clear of the outline's anti-aliasing.
  final inset = math.min(step, math.min(area.width, area.height) * 0.04);
  final inside = area.deflate(inset);
  final usable = inside.width >= text.width && inside.height >= text.height
      ? inside
      : text;
  return bubble.copyWith(
    area: Rect.fromLTRB(
      usable.left / w,
      usable.top / h,
      usable.right / w,
      usable.bottom / h,
    ),
    fill: background,
  );
}

/// Joins bubbles that grew into the same space: one speech bubble whose
/// lines were read apart. Separate items in one box (rows of a credits
/// list, a title over its byline, links in a box) stay apart. [aspect] is
/// the page's width / height.
List<TextBubble> _mergeSameArea(List<TextBubble> bubbles, double aspect) {
  // Again until nothing joins: lines of one bubble join whatever order
  // Vision listed them in.
  var current = bubbles;
  while (true) {
    final next = _mergeOnce(current, aspect);
    if (next.length == current.length) return next;
    current = next;
  }
}

List<TextBubble> _mergeOnce(List<TextBubble> bubbles, double aspect) {
  final result = <TextBubble>[];
  for (var n = 0; n < bubbles.length; n++) {
    final bubble = bubbles[n];
    final area = bubble.area;
    var index = -1;
    for (var k = 0; k < result.length; k++) {
      final other = result[k];
      if (other.vertical != bubble.vertical ||
          _separateItems(other, bubble, aspect)) {
        continue;
      }
      // One area, or lines stacked tight like one text (a see-through
      // bubble has no area to measure).
      if (!_sameArea(area, other.area) && !_stacked(other, bubble, aspect)) {
        continue;
      }
      // Lines of one bubble have no other text between them; items of a
      // list or a box of links do (a link beside the next one).
      final joined = other.rect.expandToInclude(bubble.rect);
      final between = [
        for (var j = 0; j < result.length; j++)
          if (j != k) result[j].rect,
        for (var j = n + 1; j < bubbles.length; j++) bubbles[j].rect,
      ].any((r) => _covers(joined, r));
      if (between) continue;
      index = k;
      break;
    }
    if (index < 0) {
      result.add(bubble);
      continue;
    }
    final other = result[index];
    final first = _readsFirst(other, bubble) ? other : bubble;
    final second = identical(first, other) ? bubble : other;
    final cjk = isCjk(first.text) && !_hasLatin(first.text);
    result[index] = TextBubble(
      text: '${first.text}${cjk ? '' : ' '}${second.text}',
      rect: first.rect.expandToInclude(second.rect),
      vertical: bubble.vertical,
      area: _joinArea(other, bubble),
      fill: other.fill ?? bubble.fill,
      letters: [...first.letters, ...second.letters],
      letterSize: first.letterSize ?? second.letterSize,
    );
  }
  return result;
}

/// Whether [a] and [b] are separate items, not lines of one text: letters
/// of quite another size, more than a line and a half between them, or
/// far apart side by side. Measured in the page's height.
bool _separateItems(TextBubble a, TextBubble b, double aspect) {
  final sa = a.letterSize, sb = b.letterSize;
  if (sa == null || sb == null || sa <= 0 || sb <= 0) return false;
  final big = math.max(sa, sb);
  if (big > math.min(sa, sb) * 1.8) return true;
  final ra = a.rect, rb = b.rect;
  final gapX =
      (math.max(ra.left, rb.left) - math.min(ra.right, rb.right)) * aspect;
  final gapY = math.max(ra.top, rb.top) - math.min(ra.bottom, rb.bottom);
  final (across, along) = a.vertical ? (gapY, gapX) : (gapX, gapY);
  return along > big * 1.5 || across > big * 2;
}

/// Whether [a] and [b] are one area: they overlap by half the smaller.
bool _sameArea(Rect? a, Rect? b) {
  if (a == null || b == null) return false;
  final overlap = a.intersect(b);
  if (overlap.width <= 0 || overlap.height <= 0) return false;
  final smaller = math.min(a.width * a.height, b.width * b.height);
  return overlap.width * overlap.height >= smaller * 0.5;
}

/// Whether [a] and [b] are lines of one text set one under the other:
/// letters of about one size, less than a line between them, and lined up
/// on the centre or the left. Measured in the page's height.
bool _stacked(TextBubble a, TextBubble b, double aspect) {
  if (a.vertical || b.vertical) return false;
  final sa = a.letterSize, sb = b.letterSize;
  if (sa == null || sb == null || sa <= 0 || sb <= 0) return false;
  final big = math.max(sa, sb);
  if (big > math.min(sa, sb) * 1.5) return false;
  final ra = a.rect, rb = b.rect;
  final gap = math.max(ra.top, rb.top) - math.min(ra.bottom, rb.bottom);
  if (gap < -big * 0.5 || gap > big * 0.8) return false;
  final narrow = math.min(ra.width, rb.width);
  final wide = math.max(ra.width, rb.width);
  final shared = math.min(ra.right, rb.right) - math.max(ra.left, rb.left);
  if (narrow <= 0 || shared < narrow * 0.6) return false;
  final centred = (ra.center.dx - rb.center.dx).abs() <= wide * 0.25;
  final leftAligned = (ra.left - rb.left).abs() <= big / aspect;
  return centred || leftAligned;
}

/// The area of two joined lines: both areas, or the one there is grown
/// over the other line.
Rect? _joinArea(TextBubble a, TextBubble b) {
  final aa = a.area, ab = b.area;
  if (aa != null && ab != null) return aa.expandToInclude(ab);
  if (aa != null) return aa.expandToInclude(b.rect);
  if (ab != null) return ab.expandToInclude(a.rect);
  return null;
}

/// Whether [joined] covers a fair part of [other] (a sliver of a loose
/// box does not count).
bool _covers(Rect joined, Rect other) {
  final overlap = joined.intersect(other);
  if (overlap.width <= 0 || overlap.height <= 0) return false;
  return overlap.width * overlap.height >= other.width * other.height * 0.3;
}

bool _readsFirst(TextBubble a, TextBubble b) => a.vertical
    ? a.rect.center.dx >= b.rect.center.dx
    : a.rect.center.dy <= b.rect.center.dy;

final _latin = RegExp('[A-Za-z]');
bool _hasLatin(String text) => _latin.hasMatch(text);

class _Pixels {
  _Pixels(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;

  /// Pixels further apart than this (per channel) are different colours.
  static const _tolerance = 40;

  int _at(int x, int y) => (y * width + x) * 4;

  /// The most common colour in [rect] (text strokes cover far less than
  /// the paper around them), or null when nothing stands out.
  int? dominantColor(Rect rect, {Rect? skip}) {
    final counts = <int, int>{};
    final sums = <int, List<int>>{};
    final stride = _stride(rect);
    for (var y = rect.top.toInt(); y < rect.bottom.toInt(); y += stride) {
      for (var x = rect.left.toInt(); x < rect.right.toInt(); x += stride) {
        if (skip != null && skip.contains(Offset(x + 0.5, y + 0.5))) continue;
        final i = _at(x, y);
        final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
        final bin = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5);
        counts[bin] = (counts[bin] ?? 0) + 1;
        final sum = sums[bin] ??= [0, 0, 0];
        sum[0] += r;
        sum[1] += g;
        sum[2] += b;
      }
    }
    if (counts.isEmpty) return null;
    final total = counts.values.reduce((a, b) => a + b);
    final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    if (best.value < total * 0.35) return null;
    final sum = sums[best.key]!;
    final n = best.value;
    return 0xFF000000 |
        (sum[0] ~/ n) << 16 |
        (sum[1] ~/ n) << 8 |
        (sum[2] ~/ n);
  }

  /// Whether nearly every pixel of [rect] is [color].
  bool isAll(Rect rect, int color, {List<Rect> skip = const []}) {
    final near = [
      for (final r in skip)
        if (r.overlaps(rect)) r,
    ];
    final r0 = (color >> 16) & 0xFF, g0 = (color >> 8) & 0xFF;
    final b0 = color & 0xFF;
    final stride = _stride(rect);
    var seen = 0, off = 0;
    final left = math.max(0, rect.left.floor());
    final top = math.max(0, rect.top.floor());
    final right = math.min(width, rect.right.ceil());
    final bottom = math.min(height, rect.bottom.ceil());
    for (var y = top; y < bottom; y += stride) {
      for (var x = left; x < right; x += stride) {
        if (near.isNotEmpty &&
            near.any((r) => r.contains(Offset(x + 0.5, y + 0.5)))) {
          continue;
        }
        final i = _at(x, y);
        seen++;
        if ((rgba[i] - r0).abs() > _tolerance ||
            (rgba[i + 1] - g0).abs() > _tolerance ||
            (rgba[i + 2] - b0).abs() > _tolerance) {
          off++;
        }
      }
    }
    return off <= seen * 0.02;
  }

  /// Every pixel for small areas, fewer for large ones.
  static int _stride(Rect rect) =>
      math.max(1, math.sqrt(rect.width * rect.height / 40000).floor());
}
