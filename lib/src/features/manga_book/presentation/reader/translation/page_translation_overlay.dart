// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'page_translation_service.dart';
import 'page_translation_settings.dart';
import 'page_translation_text.dart';

/// The language of the series being read, from its source, for the pages
/// below it. Pages whose own text is unclear go by it.
class PageTranslationScope extends InheritedWidget {
  const PageTranslationScope({
    super.key,
    required this.seriesLanguage,
    required super.child,
  });

  final String? seriesLanguage;

  static String? languageOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PageTranslationScope>()
      ?.seriesLanguage;

  @override
  bool updateShouldNotify(PageTranslationScope oldWidget) =>
      seriesLanguage != oldWidget.seriesLanguage;
}

/// Lays the translation of a reader page over [child], the page's image,
/// drawn with [fit] and [alignment]. Without translation it is [child].
class PageTranslationOverlay extends HookConsumerWidget {
  const PageTranslationOverlay({
    super.key,
    required this.imageUrl,
    this.imageProvider,
    this.filePath,
    required this.fit,
    this.alignment = Alignment.center,
    required this.child,
  });

  final String imageUrl;
  final ImageProvider? imageProvider;

  /// For a page drawn in strips: its image file, read in place of
  /// [imageProvider].
  final String? filePath;
  final BoxFit fit;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(pageTranslationActiveProvider);
    final target = ref.watch(pageTranslationTargetProvider);
    final source = ref.watch(pageTranslationSourceProvider);
    final series = seriesLanguage(PageTranslationScope.languageOf(context));
    final service = ref.watch(pageTranslationServiceProvider);
    // A rebuilt page may bring a new provider for the same image; the
    // address is what names the page.
    final latestImage = useRef(imageProvider)..value = imageProvider;
    final job = useMemoized(() {
      if (!active) return null;
      final request = PageTranslationRequest(
        key: imageUrl,
        image: latestImage.value,
        filePath: filePath,
        target: target,
        seriesLanguage: series,
        source: source,
      );
      return (request, service.translate(request));
    }, [active, imageUrl, target, source, series]);
    useEffect(() {
      return () => job?.$1.cancelled = true;
    }, [job]);
    final snapshot = useFuture(
      job?.$2,
      initialData: active
          ? service.cached(imageUrl, target, source: source)
          : null,
    );
    final showOriginal = ref.watch(pageTranslationShowOriginalProvider);
    if (!active) return child;

    final translation = snapshot.data;
    final pending =
        translation == null &&
        !snapshot.hasError &&
        snapshot.connectionState != ConnectionState.done;
    return Stack(
      // The page keeps the constraints it had without the overlay.
      fit: StackFit.passthrough,
      children: [
        child,
        if (translation != null &&
            translation.bubbles.isNotEmpty &&
            !showOriginal)
          Positioned.fill(
            child: IgnorePointer(
              child: _Bubbles(
                translation: translation,
                fit: fit,
                alignment: alignment,
              ),
            ),
          ),
        if (pending)
          const Positioned(top: 8, right: 8, child: _TranslatingBadge()),
      ],
    );
  }
}

class _Bubbles extends StatelessWidget {
  const _Bubbles({
    required this.translation,
    required this.fit,
    required this.alignment,
  });

  final PageTranslation translation;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
        final image = pageImageRect(translation.size, size, fit, alignment);
        final layouts = layoutBubbles(translation.bubbles, image);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final layout in layouts)
              Positioned.fromRect(
                rect: layout.rect,
                child: _Bubble(layout: layout),
              ),
          ],
        );
      },
    );
  }
}

/// Where and how one translation is drawn on screen.
class BubbleLayout {
  const BubbleLayout({
    required this.text,
    required this.rect,
    required this.padding,
    required this.fontSize,
    required this.fill,
  });

  final String text;
  final Rect rect;
  final double padding;
  final double fontSize;
  final Color fill;

  /// Dark text on light bubbles, light text on dark caption boxes.
  Color get ink => fill.computeLuminance() < 0.4
      ? const Color(0xFFF5F5F5)
      : const Color(0xFF111111);
}

/// Lays out every translation of a page drawn at [image]. Sizes are fitted
/// per bubble, then held near the page's usual size so one short line does
/// not shout; text that does not fit at the smallest size gets a taller box.
List<BubbleLayout> layoutBubbles(List<TextBubble> bubbles, Rect image) {
  // Each bubble's own space first; widening and growing then go only where
  // no other bubble is, so translations never cover each other.
  final own = [
    for (final bubble in bubbles) bubbleRect(bubble, image, widen: false),
  ];
  final boxes = [
    for (var i = 0; i < bubbles.length; i++)
      bubbles[i].vertical
          ? _widenClear(own[i], bubbleRect(bubbles[i], image), own, i)
          : own[i],
  ];
  double paddingOf(Rect box) =>
      math.min(6.0, math.min(box.width, box.height) * 0.08);
  Size inner(Rect box) {
    final padding = paddingOf(box);
    return Size(box.width - padding * 2, box.height - padding * 2);
  }

  final sizes = [
    for (var i = 0; i < bubbles.length; i++)
      fitFontSize(bubbles[i].text, inner(boxes[i])),
  ];
  if (sizes.length >= 3) {
    final sorted = [...sizes]..sort();
    final cap = sorted[sorted.length ~/ 2] * 1.3;
    for (var i = 0; i < sizes.length; i++) {
      sizes[i] = math.min(sizes[i], cap);
    }
  }
  final placed = [...boxes];
  final paddings = [for (final box in boxes) paddingOf(box)];
  for (var i = 0; i < bubbles.length; i++) {
    var box = placed[i];
    final padding = paddings[i];
    // A word longer than the box even in the smallest type: widen the box
    // rather than break the word.
    final word = widestWord(bubbles[i].text, sizes[i]) + padding * 2;
    if (word > box.width) {
      final width = math.min(word + 2, image.width);
      final double left = (box.center.dx - width / 2).clamp(
        image.left,
        image.right - width,
      );
      box = placed[i] = Rect.fromLTWH(left, box.top, width, box.height);
    }
    final needed = textHeight(
      bubbles[i].text,
      sizes[i],
      box.width - padding * 2,
    );
    if (needed <= box.height - padding * 2) continue;
    // Even the smallest type does not fit: grow into free space.
    placed[i] = _growClear(
      box,
      needed + padding * 2,
      image,
      [
        for (var j = 0; j < placed.length; j++)
          if (j != i) placed[j],
      ],
      bubbles[i].text,
      sizes[i],
      padding,
    );
  }
  return [
    for (var i = 0; i < bubbles.length; i++)
      BubbleLayout(
        text: bubbles[i].text,
        rect: placed[i],
        padding: paddings[i],
        fontSize: sizes[i],
        fill: Color(bubbles[i].fill ?? 0xFFFFFFFF),
      ),
  ];
}

/// [wide] around [box], narrowed so it stays clear of the other bubbles
/// beside it; never narrower than [box].
Rect _widenClear(Rect box, Rect wide, List<Rect> own, int index) {
  var left = wide.left, right = wide.right;
  for (var j = 0; j < own.length; j++) {
    if (j == index) continue;
    final other = own[j];
    if (other.bottom <= wide.top || other.top >= wide.bottom) continue;
    // Neighbours share the gap between them: half each.
    if (other.right <= box.left) {
      left = math.max(left, (other.right + box.left) / 2 + 1);
    }
    if (other.left >= box.right) {
      right = math.min(right, (box.right + other.left) / 2 - 1);
    }
  }
  left = math.min(left, box.left);
  right = math.max(right, box.right);
  return Rect.fromLTRB(left, wide.top, right, wide.bottom);
}

/// [box] made [height] tall around its centre, moved and widened into the
/// space other bubbles leave free. Overlaps only when the page has no room.
Rect _growClear(
  Rect box,
  double height,
  Rect image,
  List<Rect> others,
  String text,
  double fontSize,
  double padding,
) {
  bool clear(Rect rect) =>
      others.every((other) => !rect.deflate(0.5).overlaps(other));
  Rect tall(Rect base, double h) {
    final double top = (base.center.dy - h / 2).clamp(
      image.top,
      math.max(image.top, image.bottom - h),
    );
    return Rect.fromLTWH(base.left, top, base.width, math.min(h, image.height));
  }

  // Taller around the centre, then nudged up or down.
  final candidate = tall(box, height);
  if (clear(candidate)) return candidate;
  for (final shift in [0.25, -0.25, 0.5, -0.5]) {
    final moved = candidate.shift(Offset(0, (height - box.height) * shift));
    if (moved.top >= image.top &&
        moved.bottom <= image.bottom &&
        clear(moved)) {
      return moved;
    }
  }
  // Wider, so it needs fewer lines.
  for (final factor in [1.25, 1.5, 1.8]) {
    final width = math.min(box.width * factor, image.width);
    final wide = Rect.fromCenter(
      center: box.center,
      width: width,
      height: box.height,
    );
    final double left = wide.left.clamp(image.left, image.right - width);
    final shifted = Rect.fromLTWH(left, wide.top, width, wide.height);
    final h = textHeight(text, fontSize, width - padding * 2) + padding * 2;
    final grown = tall(shifted, math.max(h, box.height));
    if (clear(grown)) return grown;
  }
  return candidate;
}

/// Where an image of [imageSize] is drawn in a box of [box].
Rect pageImageRect(Size imageSize, Size box, BoxFit fit, Alignment alignment) {
  final fitted = applyBoxFit(fit, imageSize, box);
  return alignment.inscribe(fitted.destination, Offset.zero & box);
}

Rect _onImage(Rect normalized, Rect image) => Rect.fromLTWH(
  image.left + normalized.left * image.width,
  image.top + normalized.top * image.height,
  normalized.width * image.width,
  normalized.height * image.height,
);

/// The box a translation covers on the drawn page [image]: the inside of
/// the speech bubble when the page was looked at, otherwise the original
/// text plus a margin. Vertical columns are widened since the translation
/// runs across.
Rect bubbleRect(TextBubble bubble, Rect image, {bool widen = true}) {
  final text = _onImage(bubble.rect, image);
  var rect = switch (bubble.area) {
    final area? => _onImage(area, image).expandToInclude(text.inflate(1)),
    null => text.inflate(math.min(text.width, text.height) * 0.12 + 2),
  };
  if (bubble.vertical && widen) {
    final width = math.max(rect.width, rect.height * 0.8);
    rect = Rect.fromCenter(
      center: rect.center,
      width: width,
      height: rect.height,
    );
  }
  // Keep it on the page.
  final dx = rect.left < image.left
      ? image.left - rect.left
      : (rect.right > image.right ? image.right - rect.right : 0.0);
  final dy = rect.top < image.top
      ? image.top - rect.top
      : (rect.bottom > image.bottom ? image.bottom - rect.bottom : 0.0);
  return rect.shift(Offset(dx, dy)).intersect(image);
}

const _bubbleStyle = TextStyle(
  color: Color(0xFF111111),
  fontWeight: FontWeight.w600,
  height: 1.12,
);

const _minFontSize = 9.0;

TextPainter _painter(String text, double size, TextStyle style) => TextPainter(
  text: TextSpan(
    text: text,
    style: style.copyWith(fontSize: size),
  ),
  textAlign: TextAlign.center,
  textDirection: TextDirection.ltr,
);

/// Height of [text] at [size] wrapped to [width].
double textHeight(String text, double size, double width) {
  final painter = _painter(text, size, _bubbleStyle)
    ..layout(maxWidth: math.max(1, width));
  final height = painter.height;
  painter.dispose();
  return height;
}

/// The largest font size, from [max] down to [min], at which [text] fits in
/// [box] with no word broken across lines.
/// Width of the longest word of [text] at [size].
double widestWord(String text, double size, {TextStyle style = _bubbleStyle}) {
  var widest = 0.0;
  for (final word in text.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    final painter = _painter(word, 10, style)..layout();
    widest = math.max(widest, painter.width / 10);
    painter.dispose();
  }
  return widest * size;
}

double fitFontSize(
  String text,
  Size box, {
  TextStyle style = _bubbleStyle,
  double max = 22,
  double min = _minFontSize,
}) {
  if (box.width <= 0 || box.height <= 0) return min;
  // Width scales with the size: the longest word sets a ceiling.
  final widest = widestWord(text, 1, style: style);
  if (widest > 0) max = math.max(min, math.min(max, box.width / widest));

  bool fits(double size) {
    final painter = _painter(text, size, style)..layout(maxWidth: box.width);
    final ok = painter.height <= box.height;
    painter.dispose();
    return ok;
  }

  var low = min, high = max;
  if (fits(high)) return high;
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

class _Bubble extends StatelessWidget {
  const _Bubble({required this.layout});

  final BubbleLayout layout;

  @override
  Widget build(BuildContext context) {
    final size = layout.rect.size;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: layout.fill,
        borderRadius: BorderRadius.circular(
          math.min(8, math.min(size.width, size.height) * 0.2),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(layout.padding),
        child: Center(
          // Exactly the style the size was measured with: the app's font
          // and letter spacing would make lines wider and break words.
          child: DefaultTextStyle(
            style: const TextStyle(),
            child: Text(
              layout.text,
              textAlign: TextAlign.center,
              // The size was fitted without the person's text scale.
              textScaler: TextScaler.noScaling,
              softWrap: true,
              overflow: TextOverflow.clip,
              style: _bubbleStyle.copyWith(
                fontSize: layout.fontSize,
                color: layout.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TranslatingBadge extends StatelessWidget {
  const _TranslatingBadge();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Padding(
        padding: EdgeInsets.all(6),
        child: SizedBox.square(
          dimension: 14,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
      ),
    );
  }
}
