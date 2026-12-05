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
      );
      return (request, service.translate(request));
    }, [active, imageUrl, target, series]);
    useEffect(() {
      return () => job?.$1.cancelled = true;
    }, [job]);
    final snapshot = useFuture(
      job?.$2,
      initialData: active ? service.cached(imageUrl, target) : null,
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
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final bubble in translation.bubbles)
              if (bubbleRect(bubble, image) case final rect)
                Positioned.fromRect(
                  rect: rect,
                  child: _Bubble(text: bubble.text, size: rect.size),
                ),
          ],
        );
      },
    );
  }
}

/// Where an image of [imageSize] is drawn in a box of [box].
Rect pageImageRect(Size imageSize, Size box, BoxFit fit, Alignment alignment) {
  final fitted = applyBoxFit(fit, imageSize, box);
  return alignment.inscribe(fitted.destination, Offset.zero & box);
}

/// The box a translation covers on the drawn page [image]: the original
/// text plus a margin, widened for vertical columns since the translation
/// runs across.
Rect bubbleRect(TextBubble bubble, Rect image) {
  var rect = Rect.fromLTWH(
    image.left + bubble.rect.left * image.width,
    image.top + bubble.rect.top * image.height,
    bubble.rect.width * image.width,
    bubble.rect.height * image.height,
  );
  if (bubble.vertical) {
    final width = math.max(rect.width, rect.height * 0.8);
    rect = Rect.fromCenter(
      center: rect.center,
      width: width,
      height: rect.height,
    );
  }
  final margin = math.min(rect.width, rect.height) * 0.12 + 2;
  rect = rect.inflate(margin);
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
  height: 1.15,
);

/// The largest font size, from [max] down to [min], at which [text] fits in
/// [box] with words kept whole.
double fitFontSize(
  String text,
  Size box, {
  TextStyle style = _bubbleStyle,
  double max = 24,
  double min = 6,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  bool fits(double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontSize: size),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: box.width);
    final ok =
        painter.height <= box.height &&
        painter.computeLineMetrics().every((l) => l.width <= box.width + 0.5);
    painter.dispose();
    return ok;
  }

  if (box.width <= 0 || box.height <= 0) return min;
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
  const _Bubble({required this.text, required this.size});

  final String text;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final padding = math.min(4.0, math.min(size.width, size.height) * 0.08);
    final inner = Size(size.width - padding * 2, size.height - padding * 2);
    final fontSize = fitFontSize(text, inner);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF7FFFFFF),
        borderRadius: BorderRadius.circular(
          math.min(12, math.min(size.width, size.height) * 0.3),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: Center(
          child: Text(
            text,
            textAlign: TextAlign.center,
            // The size was fitted without the person's text scale.
            textScaler: TextScaler.noScaling,
            overflow: TextOverflow.clip,
            style: _bubbleStyle.copyWith(fontSize: fontSize),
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
