import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_clean.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_clean_text.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_service.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_text.dart';

void main() {
  test('the native answer becomes patches and a style per bubble', () {
    final page = CleanedPage.fromJson({
      'width': 600,
      'height': 900,
      'patches': [
        {
          'r': [0.1, 0.2, 0.3, 0.1],
          'file': 'patch-0.png',
        },
        {'r': 'bad', 'file': 'x.png'},
      ],
      'blocks': [
        {
          'flat': true,
          'ink': 0xFF111111,
          'rim': 0xFFFFFFFF,
          'paper': 0xFFFFFFFF,
          'erased': true,
        },
        {'flat': 'no'},
      ],
    }, '/cache/page');
    expect(page!.patches.single.rect, const Rect.fromLTWH(0.1, 0.2, 0.3, 0.1));
    expect(page.patches.single.path, '/cache/page/patch-0.png');
    expect(page.styles.first!.flat, isTrue);
    // A broken style still holds its bubble's place.
    expect(page.styles, hasLength(2));
    expect(page.styles.last, isNull);
    expect(CleanedPage.fromJson('nope', '/x'), isNull);
  });

  test('a cleaned page is used only for the bubbles it was cleaned for', () {
    const wait = TextBubble(
      text: 'WAIT...',
      rect: Rect.fromLTWH(0.2, 0.2, 0.3, 0.01),
      vertical: false,
      letterSize: 0.003,
    );
    const credit = TextBubble(
      text: 'TRANSLATED BY',
      rect: Rect.fromLTWH(0.1, 0.01, 0.5, 0.02),
      vertical: false,
    );
    const size = Size(800, 8000);
    final english = PageTranslation(size: size, bubbles: const [credit, wait]);
    // The same page in another language: other words, same bubbles.
    final french = PageTranslation(
      size: size,
      bubbles: [
        credit.copyWith(text: 'TRADUIT PAR'),
        wait.copyWith(text: 'ATTENDS...'),
      ],
    );
    // A language that leaves out a bubble already in it.
    final indonesian = PageTranslation(
      size: size,
      bubbles: [wait.copyWith(text: 'TUNGGU...')],
    );
    final page = CleanedPage.fromJson({
      'patches': [],
      'blocks': [{}, {}],
      'basis': cleanBasis(english.bubbles),
    }, '/x')!;
    expect(page.fits(english), isTrue);
    expect(page.fits(french), isTrue);
    expect(page.fits(indonesian), isFalse);
    // Saved before the basis was kept: cleaned again.
    expect(
      CleanedPage.fromJson({'patches': [], 'blocks': []}, '/x')!.fits(english),
      isFalse,
    );
  });

  group('layoutCleanText', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    const flat = BubbleStyle(
      flat: true,
      ink: 0xFF101010,
      rim: 0xFF808080,
      paper: 0xFFFFFFFF,
      erased: true,
    );
    const art = BubbleStyle(
      flat: false,
      ink: 0xFF101010,
      rim: 0xFFFFFFFF,
      paper: 0xFF406080,
      erased: true,
    );

    test('a bubble is lettered at the original size, in its ink', () {
      const bubble = TextBubble(
        text: 'Ya.',
        rect: Rect.fromLTWH(0.4, 0.4, 0.1, 0.03),
        vertical: false,
        area: Rect.fromLTWH(0.3, 0.35, 0.3, 0.15),
        letterSize: 0.02,
      );
      final layouts = layoutCleanText([bubble], [flat], image);
      final layout = layouts.single.$2;
      // 0.02 × 600 px letters, a capital 0.69 of the size.
      expect(layout.fontSize, closeTo(12 * 0.95 / 0.69, 0.01));
      expect(layout.ink, const Color(0xFF101010));
      expect(layout.outline, isNull);
      expect(image.contains(layout.rect.center), isTrue);
    });

    test('dialogue on one page is lettered at one size', () {
      // The second bubble was measured at half the size (ruby beside it).
      const big = TextBubble(
        text: 'Ya.',
        rect: Rect.fromLTWH(0.1, 0.1, 0.2, 0.05),
        vertical: false,
        area: Rect.fromLTWH(0.05, 0.05, 0.4, 0.2),
        letterSize: 0.02,
      );
      const small = TextBubble(
        text: 'Oh.',
        rect: Rect.fromLTWH(0.5, 0.6, 0.2, 0.05),
        vertical: false,
        area: Rect.fromLTWH(0.45, 0.55, 0.4, 0.2),
        letterSize: 0.01,
      );
      final sizes = [
        for (final (_, l) in layoutCleanText([big, small], [flat, flat], image))
          l.fontSize,
      ];
      expect(sizes.last, greaterThanOrEqualTo(sizes.first * 0.85 - 0.01));
    });

    test('a roomy bubble is not lettered far larger than a full one', () {
      // Same letters; the first bubble's long word only fits small.
      const full = TextBubble(
        text: 'Sebenarnya',
        rect: Rect.fromLTWH(0.1, 0.1, 0.1, 0.05),
        vertical: false,
        area: Rect.fromLTWH(0.08, 0.08, 0.14, 0.09),
        letterSize: 0.04,
      );
      const roomy = TextBubble(
        text: 'Ya.',
        rect: Rect.fromLTWH(0.3, 0.5, 0.4, 0.2),
        vertical: false,
        area: Rect.fromLTWH(0.25, 0.45, 0.5, 0.3),
        letterSize: 0.04,
      );
      final sizes = [
        for (final (_, l) in layoutCleanText(
          [full, roomy],
          [flat, flat],
          image,
        ))
          l.fontSize,
      ];
      expect(sizes.last, lessThanOrEqualTo(sizes.first * 1.3 + 0.01));
    });

    test('a long word uses the whole bubble, not only where the text was', () {
      // A narrow column of the original; its bubble is three times wider.
      const bubble = TextBubble(
        text: 'Sebenarnya asing.',
        rect: Rect.fromLTWH(0.45, 0.3, 0.05, 0.2),
        vertical: true,
        area: Rect.fromLTWH(0.43, 0.28, 0.09, 0.24),
        letterSize: 0.03,
      );
      const inside = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.35, 0.3, 0.25, 0.2),
      );
      final narrow = layoutCleanText([bubble], [flat], image).single.$2;
      final wide = layoutCleanText([bubble], [inside], image).single.$2;
      expect(wide.fontSize, greaterThan(narrow.fontSize * 1.5));
      expect(wide.rect.width, greaterThan(narrow.rect.width * 2));
      // An inside smaller than the text was measured wrong: not used.
      const broken = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.46, 0.35, 0.02, 0.02),
      );
      final kept = layoutCleanText([bubble], [broken], image).single.$2;
      expect(kept.rect, narrow.rect);
      // And it survives the cache.
      expect(BubbleStyle.fromJson(inside.toJson())!.inside, inside.inside);
    });

    test('text over art gets an outline in its rim colour', () {
      const bubble = TextBubble(
        text: 'BOOM',
        rect: Rect.fromLTWH(0.2, 0.2, 0.3, 0.05),
        vertical: false,
        letterSize: 0.04,
        caps: true,
      );
      final layout = layoutCleanText([bubble], [art], image).single.$2;
      expect(layout.outline, const Color(0xFFFFFFFF));
      expect(layout.outlineWidth, greaterThanOrEqualTo(2));
    });

    test('capitals follow the original; unerased bubbles are left out', () {
      const shout = TextBubble(
        text: 'Awas!',
        rect: Rect.fromLTWH(0.1, 0.1, 0.2, 0.03),
        vertical: false,
        letterSize: 0.02,
        caps: true,
      );
      const kept = TextBubble(
        text: 'Halo',
        rect: Rect.fromLTWH(0.1, 0.6, 0.2, 0.03),
        vertical: false,
      );
      final layouts = layoutCleanText(
        [shout, kept],
        [
          flat,
          const BubbleStyle(
            flat: false,
            ink: 0xFF000000,
            rim: 0xFFFFFFFF,
            paper: 0xFFFFFFFF,
            erased: false,
          ),
        ],
        image,
      );
      expect(layouts.map((l) => (l.$1, l.$2.text)), [(0, 'AWAS!')]);
    });

    test('a translation never runs over another bubble\'s text', () {
      const left = TextBubble(
        text: 'Ini terjemahan yang cukup panjang sekali',
        rect: Rect.fromLTWH(0.1, 0.3, 0.2, 0.03),
        vertical: false,
        letterSize: 0.02,
      );
      const right = TextBubble(
        text: 'Lain',
        rect: Rect.fromLTWH(0.38, 0.3, 0.2, 0.03),
        vertical: false,
        letterSize: 0.02,
      );
      final layouts = layoutCleanText([left, right], [art, art], image);
      final first = layouts.first.$2.rect;
      expect(first.right, lessThanOrEqualTo(0.38 * 400));
    });
  });
}
