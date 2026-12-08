import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_clean.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_clean_text.dart';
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
