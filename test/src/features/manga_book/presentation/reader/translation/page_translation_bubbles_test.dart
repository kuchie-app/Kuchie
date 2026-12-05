import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_bubbles.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_overlay.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_text.dart';
import 'package:material_ui/material_ui.dart';

/// A 400 × 400 page: grey art, a white bubble with a black outline at
/// 100..300 × 80..240, and black "text" bars inside it.
class _Page {
  _Page(this.width, this.height)
    : rgba = Uint8List(width * height * 4)..fillRange(0, width * height * 4, 0);

  final int width, height;
  final Uint8List rgba;

  void fill(Rect rect, int r, int g, int b) {
    for (var y = rect.top.toInt(); y < rect.bottom.toInt(); y++) {
      for (var x = rect.left.toInt(); x < rect.right.toInt(); x++) {
        final i = (y * width + x) * 4;
        rgba
          ..[i] = r
          ..[i + 1] = g
          ..[i + 2] = b
          ..[i + 3] = 255;
      }
    }
  }

  Rect norm(Rect px) => Rect.fromLTRB(
    px.left / width,
    px.top / height,
    px.right / width,
    px.bottom / height,
  );
}

_Page _bubblePage({bool secondLine = true}) {
  final page = _Page(400, 400)
    ..fill(const Rect.fromLTWH(0, 0, 400, 400), 120, 120, 120);
  page
    ..fill(const Rect.fromLTRB(96, 76, 304, 244), 0, 0, 0)
    ..fill(const Rect.fromLTRB(100, 80, 300, 240), 255, 255, 255)
    // Lines of letters, read as separate paragraphs.
    ..fill(const Rect.fromLTRB(150, 120, 250, 134), 0, 0, 0);
  if (secondLine) page.fill(const Rect.fromLTRB(160, 150, 240, 164), 0, 0, 0);
  return page;
}

void main() {
  test('a bubble reaches to its outline and takes its colour', () {
    final page = _bubblePage(secondLine: false);
    final bubbles = fitBubblesToPage(
      [
        TextBubble(
          text: 'WHAT ARE YOU',
          rect: page.norm(const Rect.fromLTRB(150, 120, 250, 134)),
          vertical: false,
        ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    final bubble = bubbles.single;
    expect(bubble.fill, 0xFFFFFFFF);
    final area = bubble.area!;
    // Much wider and taller than the text, but inside the outline.
    expect(area.left * 400, inInclusiveRange(100, 120));
    expect(area.right * 400, inInclusiveRange(280, 300));
    expect(area.top * 400, inInclusiveRange(80, 100));
    expect(area.bottom * 400, inInclusiveRange(220, 240));
  });

  test('lines read apart in one bubble become one bubble', () {
    final page = _bubblePage();
    final bubbles = fitBubblesToPage(
      [
        TextBubble(
          text: 'WHAT ARE YOU',
          rect: page.norm(const Rect.fromLTRB(150, 120, 250, 134)),
          vertical: false,
        ),
        TextBubble(
          text: 'DOING HERE?',
          rect: page.norm(const Rect.fromLTRB(160, 150, 240, 164)),
          vertical: false,
        ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles, hasLength(1));
    expect(bubbles.single.text, 'WHAT ARE YOU DOING HERE?');
  });

  test('a dark caption box keeps its colour and gets light text', () {
    final page = _Page(300, 200)
      ..fill(const Rect.fromLTWH(0, 0, 300, 200), 255, 255, 255)
      ..fill(const Rect.fromLTRB(20, 20, 220, 100), 0, 0, 0)
      ..fill(const Rect.fromLTRB(60, 50, 180, 64), 255, 255, 255);
    final bubble = fitBubblesToPage(
      [
        TextBubble(
          text: 'THREE DAYS LATER',
          rect: page.norm(const Rect.fromLTRB(60, 50, 180, 64)),
          vertical: false,
        ),
      ],
      page.rgba,
      page.width,
      page.height,
    ).single;
    expect(bubble.fill, 0xFF000000);
    final layout = layoutBubbles([
      bubble,
    ], const Rect.fromLTWH(0, 0, 300, 200)).single;
    expect(layout.ink.computeLuminance(), greaterThan(0.8));
  });

  test('text on art keeps a small box around the letters', () {
    final page = _Page(200, 200);
    // Busy art: stripes every 3 pixels.
    for (var x = 0; x < 200; x += 3) {
      page.fill(Rect.fromLTWH(x.toDouble(), 0, 1, 200), 255, 255, 255);
    }
    page.fill(const Rect.fromLTRB(80, 90, 120, 104), 250, 250, 250);
    final bubble = fitBubblesToPage(
      [
        TextBubble(
          text: 'BAM',
          rect: page.norm(const Rect.fromLTRB(80, 90, 120, 104)),
          vertical: false,
        ),
      ],
      page.rgba,
      page.width,
      page.height,
    ).single;
    final area = bubble.area;
    if (area != null) expect(area.width * 200, lessThan(60));
  });

  test('a page without pixels keeps its bubbles as they are', () {
    const bubble = TextBubble(
      text: 'Hi',
      rect: Rect.fromLTWH(0.1, 0.1, 0.2, 0.1),
      vertical: false,
    );
    expect(fitBubblesToPage([bubble], Uint8List(0), 10, 10), [bubble]);
  });

  test('fitFontSize never breaks a word across lines', () {
    const box = Size(120, 200);
    final size = fitFontSize('Sebenarnya', box);
    final painter = TextPainter(
      text: TextSpan(
        text: 'Sebenarnya',
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(painter.width, lessThanOrEqualTo(box.width + 0.5));
    painter.dispose();
  });

  test('one short line does not shout over the rest of the page', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    const bubbles = [
      TextBubble(
        text: 'Kenapa kamu masih di sini sekarang?',
        rect: Rect.fromLTWH(0.1, 0.1, 0.3, 0.08),
        vertical: false,
      ),
      TextBubble(
        text: 'Aku sudah bilang jangan kembali.',
        rect: Rect.fromLTWH(0.5, 0.3, 0.3, 0.08),
        vertical: false,
      ),
      TextBubble(
        text: 'Tempat ini tidak aman lagi.',
        rect: Rect.fromLTWH(0.1, 0.6, 0.3, 0.08),
        vertical: false,
      ),
      TextBubble(
        text: 'Bam',
        rect: Rect.fromLTWH(0.5, 0.7, 0.4, 0.2),
        vertical: false,
      ),
    ];
    final layouts = layoutBubbles(bubbles, image);
    final others = layouts.take(3).map((l) => l.fontSize).toList()..sort();
    expect(layouts.last.fontSize, lessThanOrEqualTo(others.last * 1.3 + 0.01));
  });

  test('translations of columns side by side never cover each other', () {
    const image = Rect.fromLTWH(0, 0, 600, 900);
    // Three tall Chinese columns close together, as in webtoons.
    const bubbles = [
      TextBubble(
        text: 'Wah... ekspresi Yumei',
        rect: Rect.fromLTWH(0.86, 0.02, 0.05, 0.12),
        vertical: true,
      ),
      TextBubble(
        text: 'Apakah ada yang super',
        rect: Rect.fromLTWH(0.52, 0.08, 0.05, 0.1),
        vertical: true,
      ),
      TextBubble(
        text: 'Melihatnya membuatku langsung bersemangat lagi',
        rect: Rect.fromLTWH(0.42, 0.14, 0.05, 0.24),
        vertical: true,
      ),
    ];
    final layouts = layoutBubbles(bubbles, image);
    for (var i = 0; i < layouts.length; i++) {
      for (var j = i + 1; j < layouts.length; j++) {
        expect(
          layouts[i].rect.deflate(0.5).overlaps(layouts[j].rect),
          isFalse,
          reason: '${layouts[i].text} / ${layouts[j].text}',
        );
      }
      // Never narrower than its own column.
      expect(
        layouts[i].rect.width,
        greaterThanOrEqualTo(bubbles[i].rect.width * 600 - 0.5),
      );
    }
  });

  test('a box that must grow moves into free space, not over a neighbour', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    const bubbles = [
      TextBubble(
        text:
            'Kalimat yang sangat panjang sekali dan tidak muat di kotak '
            'kecil ini sama sekali walau hurufnya sudah kecil',
        rect: Rect.fromLTWH(0.3, 0.3, 0.2, 0.03),
        vertical: false,
      ),
      TextBubble(
        text: 'Tetangga',
        rect: Rect.fromLTWH(0.3, 0.36, 0.2, 0.03),
        vertical: false,
      ),
    ];
    final layouts = layoutBubbles(bubbles, image);
    expect(layouts[0].rect.deflate(0.5).overlaps(layouts[1].rect), isFalse);
  });

  test('a word too long for its bubble widens the box instead of breaking', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    const bubble = TextBubble(
      text: 'Tidak sebenarnya.',
      rect: Rect.fromLTWH(0.45, 0.2, 0.06, 0.03),
      vertical: false,
    );
    final layout = layoutBubbles([bubble], image).single;
    final word = widestWord('sebenarnya.', layout.fontSize);
    expect(layout.rect.width - layout.padding * 2, greaterThanOrEqualTo(word));
  });
  test('crowded columns take smaller type instead of covering each other', () {
    const image = Rect.fromLTWH(0, 0, 600, 900);
    // Three narrow columns with little room between them.
    const bubbles = [
      TextBubble(
        text: 'Dipilih untuk melahirkan',
        rect: Rect.fromLTWH(0.30, 0.1, 0.03, 0.2),
        vertical: true,
      ),
      TextBubble(
        text: 'secara alami dan seperti ini',
        rect: Rect.fromLTWH(0.34, 0.1, 0.03, 0.2),
        vertical: true,
      ),
      TextBubble(
        text: 'Dari zaman kuno',
        rect: Rect.fromLTWH(0.38, 0.1, 0.03, 0.2),
        vertical: true,
      ),
    ];
    final layouts = layoutBubbles(bubbles, image);
    for (var i = 0; i < layouts.length; i++) {
      for (var j = i + 1; j < layouts.length; j++) {
        expect(
          layouts[i].rect.deflate(0.5).overlaps(layouts[j].rect),
          isFalse,
          reason: '${layouts[i].text} / ${layouts[j].text}',
        );
      }
      // Every word still fits on its line.
      final layout = layouts[i];
      expect(
        widestWord(layout.text, layout.fontSize),
        lessThanOrEqualTo(layout.rect.width - layout.padding * 2 + 0.5),
        reason: layout.text,
      );
    }
  });

  test(
    'text over art: the label hugs the words, the mask hides the original',
    () {
      const image = Rect.fromLTWH(0, 0, 600, 900);
      const bubble = TextBubble(
        text: 'Anehnya',
        rect: Rect.fromLTWH(0.8, 0.1, 0.04, 0.25),
        vertical: true,
      );
      final layout = layoutBubbles([bubble], image).single;
      final original = bubbleRect(bubble, image, widen: false);
      // Not the whole widened column: just around the word.
      expect(layout.rect.height, lessThan(original.height * 0.5));
      // The original column is still covered.
      expect(layout.mask.contains(original.topLeft), isTrue);
      expect(
        layout.mask.contains(original.bottomRight - const Offset(1, 1)),
        isTrue,
      );
    },
  );
}
