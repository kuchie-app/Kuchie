// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/misc/toast/toast.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import 'ai_translate.dart';
import 'ai_translate_screen.dart';
import 'google_cloud_translate.dart';
import 'page_clean.dart';
import 'page_translation_clean_text.dart';
import 'page_translation_service.dart';
import 'page_translation_settings.dart';
import 'page_translation_text.dart';
import 'qa_trace.dart';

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
/// drawn with [fit] and [alignment]. Without translation it is [child], and
/// costs a page nothing more.
class PageTranslationOverlay extends ConsumerWidget {
  const PageTranslationOverlay({
    super.key,
    required this.imageUrl,
    this.pageUrl,
    this.imageProvider,
    this.filePath,
    required this.fit,
    this.alignment = Alignment.center,
    required this.child,
  });

  final String imageUrl;

  /// The page's address in its chapter's page list, when [imageUrl] is
  /// another key for it: what the page's long-press menu knows it by.
  final String? pageUrl;
  final ImageProvider? imageProvider;

  /// For a page drawn in strips: its image file, read in place of
  /// [imageProvider].
  final String? filePath;
  final BoxFit fit;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(pageTranslationActiveProvider)) return child;
    return _TranslatedPage(
      imageUrl: imageUrl,
      pageUrl: pageUrl,
      imageProvider: imageProvider,
      filePath: filePath,
      fit: fit,
      alignment: alignment,
      child: child,
    );
  }
}

class _TranslatedPage extends HookConsumerWidget {
  const _TranslatedPage({
    required this.imageUrl,
    required this.pageUrl,
    required this.imageProvider,
    required this.filePath,
    required this.fit,
    required this.alignment,
    required this.child,
  });

  final String imageUrl;
  final String? pageUrl;
  final ImageProvider? imageProvider;
  final String? filePath;
  final BoxFit fit;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(pageTranslationTargetProvider);
    final source = ref.watch(pageTranslationSourceProvider);
    final ai = ref.watch(pageTranslationAiProvider);
    final google = ref.watch(pageTranslationGoogleProvider);
    final engineTag = PageTranslationRequest.tagFor(google: google, ai: ai);
    final series = seriesLanguage(PageTranslationScope.languageOf(context));
    final service = ref.watch(pageTranslationServiceProvider);
    final cleanOn = ref.watch(pageCleanActiveProvider);
    final inpaint =
        cleanOn && ref.watch(pageCleanModelProvider) == CleanModelState.ready;
    // A rebuilt page may bring a new provider for the same image; the
    // address is what names the page.
    final latestImage = useRef(imageProvider)..value = imageProvider;
    // Each try asks the service again; a page that got nothing (image not
    // ready yet, translator busy, a timeout) tries again by itself.
    // Counted afresh for each page, language and switch-on.
    final triesNotifier = useMemoized(() => ValueNotifier(0), [
      imageUrl,
      target,
      source,
      engineTag,
    ]);
    final tries = useValueListenable(triesNotifier);
    final job = useMemoized(() {
      final request = PageTranslationRequest(
        key: imageUrl,
        image: latestImage.value,
        filePath: filePath,
        target: target,
        seriesLanguage: series,
        source: source,
        ai: ai,
        google: google,
        keepPixels: cleanOn,
      )..distance = () => _offScreen(context);
      return (request, service.translate(request));
    }, [imageUrl, target, source, engineTag, series, tries, cleanOn]);
    useEffect(() {
      return () => job.$1.cancelled = true;
    }, [job]);
    final cachedNow = service.cached(
      imageUrl,
      target,
      source: source,
      engineTag: engineTag,
    );
    final snapshot = useFuture(job.$2, initialData: cachedNow);
    final showOriginal =
        ref.watch(pageTranslationShowOriginalProvider) ||
        ref.watch(
          pageTranslationOriginalPagesProvider.select(
            (pages) => pages.contains(pageUrl ?? imageUrl),
          ),
        );
    final translation = snapshot.data;
    // Clean translation: the page shows as it is until its original text
    // is erased, then the translation lettered in its place; no plain
    // boxes first. A page that could not be cleaned shows them after all.
    final cleaner = ref.watch(pageCleanServiceProvider);
    final hasText = translation != null && translation.bubbles.isNotEmpty;
    // Right after a switch (another language) the last translation still
    // shows until the new one comes: not one to clean the page for.
    final current =
        snapshot.connectionState == ConnectionState.done ||
        identical(translation, cachedNow);
    // Text on plain paper is erased first; text over art follows once the
    // model has redrawn the art behind it.
    final draftNotifier = useMemoized(() => ValueNotifier<CleanedPage?>(null), [
      translation,
      cleanOn,
      inpaint,
      job,
      current,
    ]);
    final draft = useValueListenable(draftNotifier);
    final cleanJob = useMemoized(
      () => cleanOn && hasText && current
          ? cleaner.clean(
              job.$1,
              translation,
              inpaint: inpaint,
              onDraft: (page) => draftNotifier.value = page,
            )
          : null,
      [translation, cleanOn, inpaint, job, current],
    );
    final cleanSnapshot = useFuture(
      cleanJob,
      initialData: cleanOn && hasText
          ? cleaner.cached(job.$1, inpaint: inpaint)
          : null,
    );
    final cleanDone =
        cleanSnapshot.connectionState == ConnectionState.done ||
        cleanSnapshot.data != null;
    final drafting = !cleanDone && draft != null;
    final cleanedNow = cleanSnapshot.data ?? (drafting ? draft : null);
    // A page cleaned for other bubbles would letter the wrong ones.
    final cleaned = hasText && (cleanedNow?.fits(translation) ?? false)
        ? cleanedNow
        : null;
    final cleanFailed =
        cleanJob != null &&
        cleanSnapshot.connectionState == ConnectionState.done &&
        cleaned == null;
    final cleaning = cleanOn && hasText && cleaned == null && !cleanFailed;
    final failed =
        translation == null && snapshot.connectionState == ConnectionState.done;
    final willRetry = failed && tries < _retryDelays.length;
    useEffect(() {
      if (!willRetry) return null;
      final timer = Timer(_retryDelays[tries], () => triesNotifier.value++);
      return timer.cancel;
    }, [willRetry, job]);

    final pending = translation == null && (!failed || willRetry);
    final showing =
        translation != null &&
        translation.bubbles.isNotEmpty &&
        !showOriginal &&
        !cleaning;
    useEffect(() {
      if (!qaTrace) return null;
      qaTraceEvent(showing ? 'shown' : 'asked', {
        'key': service.cacheKeyOf(job.$1),
        'clean': cleaned != null,
        'draft': drafting,
      });
      return null;
    }, [showing, job, drafting]);
    return Stack(
      // The page keeps the constraints it had without the overlay.
      fit: StackFit.passthrough,
      children: [
        child,
        if (translation != null &&
            translation.bubbles.isNotEmpty &&
            !showOriginal &&
            !cleaning)
          Positioned.fill(
            child: IgnorePointer(
              child: cleanOn && cleaned != null
                  ? _CleanPage(
                      translation: translation,
                      cleaned: cleaned,
                      fit: fit,
                      alignment: alignment,
                      draft: drafting,
                    )
                  : _Bubbles(
                      translation: translation,
                      fit: fit,
                      alignment: alignment,
                    ),
            ),
          ),
        if (pending || ((cleaning || drafting) && !showOriginal))
          const Positioned(top: 8, right: 8, child: _TranslatingBadge())
        else if (failed)
          Positioned(
            top: 8,
            right: 8,
            child: _RetryBadge(
              onTap: () {
                // Say why AI Translate failed: a refused key or a used-up
                // quota is for the person to fix.
                if (snapshot.error case final AiTranslateException error) {
                  ref
                      .read(toastProvider)
                      ?.showError(aiTranslateFailureText(context, error));
                }
                service.resetFailures();
                triesNotifier.value++;
              },
            ),
          ),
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
        // One shared backdrop for every mask of the page: cheap enough for
        // small devices.
        return BackdropGroup(
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // Every original first, so no label is covered by a mask.
              for (final layout in layouts)
                if (layout.mask != layout.rect)
                  Positioned.fromRect(
                    rect: layout.mask,
                    child: _FrostedMask(layout: layout),
                  ),
              for (final layout in layouts)
                Positioned.fromRect(
                  rect: layout.rect,
                  child: _Bubble(layout: layout),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A cleaned page: the erased parts drawn over the page, each translation
/// lettered where its original was. Bubbles whose original could not be
/// erased keep the usual label.
class _CleanPage extends StatelessWidget {
  const _CleanPage({
    required this.translation,
    required this.cleaned,
    required this.fit,
    required this.alignment,
    this.draft = false,
  });

  final PageTranslation translation;
  final CleanedPage cleaned;
  final BoxFit fit;
  final Alignment alignment;

  /// The art behind some text is still being redrawn: that text stays as
  /// drawn for now, with no label over it.
  final bool draft;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
        final image = pageImageRect(translation.size, size, fit, alignment);
        final bubbles = translation.bubbles;
        final letters = layoutCleanText(bubbles, cleaned.styles, image);
        final lettered = {for (final (i, _) in letters) i};
        final rest = [
          for (var i = 0; i < bubbles.length; i++)
            if (!lettered.contains(i)) bubbles[i],
        ];
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final patch in cleaned.patches)
              Positioned.fromRect(
                rect: _onImage(patch.rect, image),
                child: Image.file(
                  File(patch.path),
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  // A missing file shows the page as it is.
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            if (rest.isNotEmpty && !draft)
              Positioned.fill(
                child: _Bubbles(
                  translation: PageTranslation(
                    size: translation.size,
                    bubbles: rest,
                  ),
                  fit: fit,
                  alignment: alignment,
                ),
              ),
            for (final (_, layout) in letters)
              Positioned.fromRect(
                rect: layout.rect,
                child: CleanText(layout: layout),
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
    Rect? mask,
  }) : mask = mask ?? rect;

  final String text;

  /// Where the translation is written.
  final Rect rect;

  /// Covers the original text, which [rect] may not: a column of vertical
  /// text is narrower than its translation, and a moved label leaves it.
  final Rect mask;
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
  // One type size for the page's dialogue, as a letterer would: a bubble
  // with room takes the page's size, not the largest that fits. Only a box
  // with far more room than text (a title, a sound effect) is a little
  // larger; a bubble too full for the page's size is smaller.
  if (sizes.length >= 2) {
    final sorted = [...sizes]..sort();
    final page = sorted[(sorted.length - 1) ~/ 2];
    for (var i = 0; i < sizes.length; i++) {
      sizes[i] = math.min(sizes[i], sizes[i] >= page * 2 ? page * 1.3 : page);
    }
  }
  final placed = [...boxes];
  final paddings = [for (final box in boxes) paddingOf(box)];
  for (var i = 0; i < bubbles.length; i++) {
    var box = placed[i];
    final padding = paddings[i];
    // A word longer than the box even in the smallest type: widen the box
    // rather than break the word.
    final perPoint = widestWord(bubbles[i].text, 1);
    if (perPoint * sizes[i] + padding * 2 > box.width) {
      final others = [
        for (var j = 0; j < placed.length; j++)
          if (j != i) placed[j],
      ];
      Rect widened(double size) => _widenAside(
        box,
        math.min(perPoint * size + padding * 2 + 2, image.width),
        image,
        others,
      );
      final wide = widened(sizes[i]);
      final smaller = (box.width - padding * 2 - 2) / perPoint;
      if (!_coversAny(wide, others)) {
        box = placed[i] = wide;
      } else if (smaller >= _crowdedFontSize) {
        // Crowded: smaller type rather than a box over a neighbour.
        sizes[i] = smaller;
      } else {
        sizes[i] = _crowdedFontSize;
        box = placed[i] = widened(_crowdedFontSize);
      }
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
  bool tightLabel(int i) => bubbles[i].vertical || bubbles[i].area == null;
  // Boxes that still cover each other (bubbles drawn over one another, or
  // a box that found no free room) split the space between their texts
  // and take smaller type where they must. Two labels over the art step
  // aside inside their boxes instead, further down.
  final texts = [for (final bubble in bubbles) _onImage(bubble.rect, image)];
  void splitApart(List<Rect> rects, int i, int j) {
    final split = _split(
      rects[i],
      rects[j],
      texts[i],
      texts[j],
      bubbles[i].text,
      bubbles[j].text,
    );
    if (split == null) return;
    rects[i] = split.$1;
    rects[j] = split.$2;
    for (final k in [i, j]) {
      paddings[k] = math.min(paddings[k], paddingOf(rects[k]));
      sizes[k] = math.min(
        sizes[k],
        fitFontSize(bubbles[k].text, inner(rects[k]), min: _smallestFontSize),
      );
    }
  }

  for (var i = 0; i < placed.length; i++) {
    for (var j = i + 1; j < placed.length; j++) {
      if (tightLabel(i) && tightLabel(j)) continue;
      if (placed[i].deflate(0.5).overlaps(placed[j])) splitApart(placed, i, j);
    }
  }
  final labels = <Rect>[];
  for (var i = 0; i < bubbles.length; i++) {
    final box = placed[i];
    final padding = paddings[i];
    // Text over art (a vertical column, a caption without a bubble) gets a
    // label just around its words, centred where the text was; a speech
    // bubble stays filled to its outline.
    final tight = tightLabel(i);
    var label = box;
    if (tight) {
      final (:width, :height) = textBox(
        bubbles[i].text,
        sizes[i],
        box.width - padding * 2,
      );
      label = _slideClear(
        Rect.fromCenter(
          center: box.center,
          width: math.min(box.width, width + padding * 2 + 2),
          height: math.min(box.height, height + padding * 2),
        ),
        box,
        [
          ...labels,
          // Later labels make room for this one; speech bubbles keep theirs.
          for (var j = i + 1; j < placed.length; j++)
            if (!tightLabel(j)) placed[j],
        ],
      );
    }
    labels.add(label);
  }
  // Labels that found no clear place: the last resort, so no translation
  // is ever written over another.
  for (var i = 0; i < labels.length; i++) {
    for (var j = i + 1; j < labels.length; j++) {
      if (labels[i].deflate(0.5).overlaps(labels[j])) splitApart(labels, i, j);
    }
  }
  return [
    for (var i = 0; i < bubbles.length; i++)
      BubbleLayout(
        text: bubbles[i].text,
        rect: labels[i],
        mask: own[i].expandToInclude(labels[i]) == labels[i]
            ? labels[i]
            : own[i],
        padding: paddings[i],
        fontSize: sizes[i],
        fill: Color(bubbles[i].fill ?? 0xFFFFFFFF),
      ),
  ];
}

/// [label] moved up or down inside [box] to the nearest place clear of
/// [others]: labels of tall columns side by side stagger instead of
/// covering each other. Stays put when no place is clear.
Rect _slideClear(Rect label, Rect box, List<Rect> others) {
  if (!_coversAny(label, others)) return label;
  final room = box.height - label.height;
  if (room <= 0) return label;
  final step = math.max(2.0, label.height / 4);
  for (var d = step; d <= room; d += step) {
    for (final dy in [-d, d]) {
      final moved = label.shift(Offset(0, dy));
      if (moved.top < box.top - 0.01 || moved.bottom > box.bottom + 0.01) {
        continue;
      }
      if (!_coversAny(moved, others)) return moved;
    }
  }
  return label;
}

/// [wide] around [box], narrowed so it stays clear of the other bubbles
/// beside it; never narrower than [box].
Rect _widenClear(Rect box, Rect wide, List<Rect> own, int index) {
  var left = wide.left, right = wide.right;
  for (var j = 0; j < own.length; j++) {
    if (j == index) continue;
    final other = own[j];
    if (other.bottom <= wide.top || other.top >= wide.bottom) continue;
    // Neighbours share the gap between them: half each. Columns close
    // together have margins that already overlap: they split those too.
    if (other.center.dx < box.center.dx) {
      left = math.max(left, (other.right + box.left) / 2 + 1);
    } else {
      right = math.min(right, (box.right + other.left) / 2 - 1);
    }
  }
  // Never narrower than the column's own text (the middle of [box]).
  final text = box.deflate(math.min(box.width, box.height) * 0.1);
  left = math.min(left, text.left);
  right = math.max(right, text.right);
  return Rect.fromLTRB(left, wide.top, right, wide.bottom);
}

/// [box] made [width] wide: around its centre, or reaching out to one side
/// when that side is free. Where every way covers a neighbour, the way that
/// covers the least.
Rect _widenAside(Rect box, double width, Rect image, List<Rect> others) {
  Rect at(double left) => Rect.fromLTWH(
    left.clamp(image.left, image.right - width),
    box.top,
    width,
    box.height,
  );
  final ways = [
    at(box.center.dx - width / 2),
    at(box.right - width),
    at(box.left),
  ];
  double covered(Rect rect) {
    var area = 0.0;
    for (final other in others) {
      final overlap = rect.intersect(other);
      if (overlap.width > 0.5 && overlap.height > 0.5) {
        area += overlap.width * overlap.height;
      }
    }
    return area;
  }

  return ways.reduce((a, b) => covered(b) < covered(a) ? b : a);
}

/// [a] and [b] cut apart on a line half way between their texts [ta] and
/// [tb], across or down the page: the way that leaves both [textA] and
/// [textB] the larger type. Null when no cut leaves both boxes room.
(Rect, Rect)? _split(
  Rect a,
  Rect b,
  Rect ta,
  Rect tb,
  String textA,
  String textB,
) {
  (Rect, Rect)? cut({required bool down}) {
    final aFirst = down
        ? ta.center.dy <= tb.center.dy
        : ta.center.dx <= tb.center.dx;
    final (first, second) = aFirst ? (a, b) : (b, a);
    final (textFirst, textSecond) = aFirst ? (ta, tb) : (tb, ta);
    final Rect one, two;
    if (down) {
      final line = (textFirst.bottom + textSecond.top) / 2;
      one = Rect.fromLTRB(
        first.left,
        first.top,
        first.right,
        math.min(first.bottom, line - 0.5),
      );
      two = Rect.fromLTRB(
        second.left,
        math.max(second.top, line + 0.5),
        second.right,
        second.bottom,
      );
    } else {
      final line = (textFirst.right + textSecond.left) / 2;
      one = Rect.fromLTRB(
        first.left,
        first.top,
        math.min(first.right, line - 0.5),
        first.bottom,
      );
      two = Rect.fromLTRB(
        math.max(second.left, line + 0.5),
        second.top,
        second.right,
        second.bottom,
      );
    }
    if (one.width < 8 || one.height < 8 || two.width < 8 || two.height < 8) {
      return null;
    }
    return aFirst ? (one, two) : (two, one);
  }

  double typeOf((Rect, Rect) split) => math.min(
    fitFontSize(textA, split.$1.size, min: _smallestFontSize),
    fitFontSize(textB, split.$2.size, min: _smallestFontSize),
  );

  final across = cut(down: true);
  final beside = cut(down: false);
  if (across == null) return beside;
  if (beside == null) return across;
  return typeOf(beside) > typeOf(across) ? beside : across;
}

/// Type may go this small where bubbles drawn over each other share space.
const _smallestFontSize = 6.0;

bool _coversAny(Rect rect, List<Rect> others) =>
    others.any((other) => rect.deflate(0.5).overlaps(other));

/// Type may go this small where columns stand close together.
const _crowdedFontSize = 7.0;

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

/// Longest line and height of [text] at [size] wrapped to [maxWidth].
({double width, double height}) textBox(
  String text,
  double size,
  double maxWidth,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: _bubbleStyle.copyWith(fontSize: size),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    textWidthBasis: TextWidthBasis.longestLine,
  )..layout(maxWidth: math.max(1, maxWidth));
  final result = (width: painter.width, height: painter.height);
  painter.dispose();
  return result;
}

/// Width of the longest word of [text] at [size]; see [lineUnits].
double widestWord(String text, double size, {TextStyle style = _bubbleStyle}) {
  var widest = 0.0;
  for (final word in lineUnits(text)) {
    final painter = _painter(word, 10, style)..layout();
    widest = math.max(widest, painter.width / 10);
    painter.dispose();
  }
  return widest * size;
}

/// The largest font size, from [max] down to [min], at which [text] fits in
/// [box] with no word broken across lines.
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

/// Hides the original text where the translation's label does not reach
/// (text over art): the art shows through blurred and lightly tinted, the
/// letters do not, and no solid block covers the drawing.
class _FrostedMask extends StatelessWidget {
  const _FrostedMask({required this.layout});

  final BubbleLayout layout;

  @override
  Widget build(BuildContext context) {
    final mask = layout.mask;
    final short = math.min(mask.width, mask.height);
    final sigma = (short * 0.18).clamp(3.0, 9.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(math.min(6, short / 2)),
      child: BackdropFilter.grouped(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: ColoredBox(color: layout.fill.withValues(alpha: 0.5)),
      ),
    );
  }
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

/// Waits before each automatic try again.
const _retryDelays = [
  Duration(seconds: 2),
  Duration(seconds: 5),
  Duration(seconds: 10),
];

/// The page could not be translated after its tries: tap to try again.
class _RetryBadge extends StatelessWidget {
  const _RetryBadge({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: localText(context, 'Translate again', 'Terjemahkan lagi'),
      child: GestureDetector(
        key: const ValueKey('translation-retry'),
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Padding(
            padding: EdgeInsets.all(6),
            child: Icon(
              FluentIcons.arrow_clockwise_24_regular,
              size: 16,
              color: Colors.white,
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

/// Reads, translates and cleans a page the reader loads ahead, [file] being
/// its image, so it is ready when it comes on screen. [ahead] counts pages
/// after the one on screen: pages on screen, then nearer ones, go first.
/// Nothing happens while translation is off. Call the result when the page
/// is no longer wanted.
VoidCallback prepareTranslatedPage(
  BuildContext context,
  WidgetRef ref, {
  required String imageUrl,
  required String file,
  required int ahead,
}) {
  if (!ref.read(pageTranslationActiveProvider)) return () {};
  final cleanOn = ref.read(pageCleanActiveProvider);
  final inpaint =
      cleanOn && ref.read(pageCleanModelProvider) == CleanModelState.ready;
  final request = PageTranslationRequest(
    key: imageUrl,
    filePath: file,
    target: ref.read(pageTranslationTargetProvider),
    seriesLanguage: seriesLanguage(PageTranslationScope.languageOf(context)),
    source: ref.read(pageTranslationSourceProvider),
    ai: ref.read(pageTranslationAiProvider),
    google: ref.read(pageTranslationGoogleProvider),
    keepPixels: cleanOn,
  )..distance = () => 1e6 * ahead;
  final cleaner = ref.read(pageCleanServiceProvider);
  unawaited(
    ref
        .read(pageTranslationServiceProvider)
        .translate(request)
        .then((translation) async {
          if (!cleanOn || request.cancelled) return;
          if (translation == null || translation.bubbles.isEmpty) return;
          await cleaner.clean(request, translation, inpaint: inpaint);
        })
        .catchError((Object _) {
          // The page asks again when it comes on screen.
        }),
  );
  return () => request.cancelled = true;
}

/// How far [context]'s page is from the screen, in logical pixels: 0 while
/// any of it shows, infinity once it is gone.
double _offScreen(BuildContext context) {
  if (!context.mounted) return double.infinity;
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) {
    return double.infinity;
  }
  // Not View.of: this runs outside build, where no dependency belongs.
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null) return 0;
  return screenDistance(
    Offset.zero & (view.physicalSize / view.devicePixelRatio),
    box.localToGlobal(Offset.zero) & box.size,
  );
}

/// How far [page] is from [screen], in logical pixels. A page on the screen
/// is below zero by the share of the screen it fills: the page being read
/// goes before one that only peeks in at an edge.
double screenDistance(Rect screen, Rect page) {
  final dx = math.max(screen.left - page.right, page.left - screen.right);
  final dy = math.max(screen.top - page.bottom, page.top - screen.bottom);
  final away = math.max(dx, dy);
  if (away >= 0) return away;
  final seen = screen.intersect(page);
  final area = screen.width * screen.height;
  if (area <= 0) return 0;
  return -seen.width * seen.height / area;
}
