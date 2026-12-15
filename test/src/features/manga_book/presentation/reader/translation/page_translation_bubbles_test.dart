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
    // Measured letters say the same: still one bubble.
    final measured = fitBubblesToPage(
      [
        TextBubble(
          text: 'WHAT ARE YOU',
          rect: page.norm(const Rect.fromLTRB(150, 120, 250, 134)),
          vertical: false,
          letterSize: 14 / 400,
        ),
        TextBubble(
          text: 'DOING HERE?',
          rect: page.norm(const Rect.fromLTRB(160, 150, 240, 164)),
          vertical: false,
          letterSize: 14 / 400,
        ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(measured, hasLength(1));
  });

  test('lines of one bubble join with the spaces of their language', () {
    final page = _bubblePage();
    List<String> joined(String first, String second) => [
      for (final bubble in fitBubblesToPage(
        [
          TextBubble(
            text: first,
            rect: page.norm(const Rect.fromLTRB(150, 120, 250, 134)),
            vertical: false,
          ),
          TextBubble(
            text: second,
            rect: page.norm(const Rect.fromLTRB(160, 150, 240, 164)),
            vertical: false,
          ),
        ],
        page.rgba,
        page.width,
        page.height,
      ))
        bubble.text,
    ];
    // Korean is written with spaces, like English.
    expect(joined('도, 독자 씨?', '이게 대체...'), ['도, 독자 씨? 이게 대체...']);
    expect(joined('なんで', 'ここにいるの？'), ['なんでここにいるの？']);
    expect(joined('你真是', '聪明的女人。'), ['你真是聪明的女人。']);
    // A word broken over the two lines is whole again.
    expect(joined('I can not be-', 'lieve it'), ['I can not believe it']);
  });

  test('a big column beside a small one in a bubble reads as one text', () {
    final page = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 120, 120, 120)
      ..fill(const Rect.fromLTRB(96, 76, 304, 244), 0, 0, 0)
      ..fill(const Rect.fromLTRB(100, 80, 300, 240), 255, 255, 255);
    TextBubble piece(String text, Rect px, double size) => TextBubble(
      text: text,
      rect: page.norm(px),
      vertical: false,
      letterSize: size / 400,
    );
    final bubbles = fitBubblesToPage(
      [
        piece("I'LL", const Rect.fromLTRB(230, 95, 262, 111), 16),
        piece('JUST HOW', const Rect.fromLTRB(130, 110, 190, 119), 9),
        // Vision measured this line at the big column's height.
        piece('WORTHLESS THE', const Rect.fromLTRB(120, 121, 200, 137), 16),
        piece('TEACH', const Rect.fromLTRB(215, 120, 275, 136), 16),
        piece('WEAK REALLY', const Rect.fromLTRB(125, 139, 195, 148), 9),
        piece('YOU', const Rect.fromLTRB(228, 145, 262, 161), 16),
        piece('ARE.', const Rect.fromLTRB(145, 150, 170, 159), 9),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles.map((b) => b.text), [
      "I'LL TEACH YOU JUST HOW WORTHLESS THE WEAK REALLY ARE.",
    ]);
    // Lettered at the body's size, not the big words'.
    expect(bubbles.single.letterSize, closeTo(9 / 400, 1e-9));
  });

  test('lobes of a joined bubble, a sentence each, stay apart', () {
    final page = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 120, 120, 120)
      ..fill(const Rect.fromLTRB(96, 76, 304, 244), 0, 0, 0)
      ..fill(const Rect.fromLTRB(100, 80, 300, 240), 255, 255, 255);
    TextBubble piece(String text, Rect px, double size) => TextBubble(
      text: text,
      rect: page.norm(px),
      vertical: false,
      letterSize: size / 400,
    );
    final bubbles = fitBubblesToPage(
      [
        piece('YOU WANNA', const Rect.fromLTRB(210, 100, 280, 109), 9),
        piece("FIGHT, DON'T", const Rect.fromLTRB(205, 111, 285, 120), 9),
        piece('YOU?', const Rect.fromLTRB(230, 122, 260, 131), 9),
        piece('THEN', const Rect.fromLTRB(130, 120, 175, 140), 20),
        piece('COME AT', const Rect.fromLTRB(115, 144, 190, 164), 20),
        piece('ME.', const Rect.fromLTRB(135, 168, 170, 188), 20),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles.map((b) => b.text), [
      "YOU WANNA FIGHT, DON'T YOU?",
      'THEN COME AT ME.',
    ]);
  });

  test('rows of a list in one box each keep their own place', () {
    // A dark credits panel: a header across from a name, then rows of a
    // role over a name, a wide gap between rows.
    final page = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 40, 40, 40);
    final rows = <Rect>[
      const Rect.fromLTRB(40, 40, 120, 54), // Credits
      const Rect.fromLTRB(260, 40, 360, 54), // SHINIGAMI
      const Rect.fromLTRB(60, 100, 160, 114), // Translator
      const Rect.fromLTRB(60, 118, 150, 132), // Shinigami
      const Rect.fromLTRB(60, 170, 170, 184), // Proofreader
      const Rect.fromLTRB(60, 188, 150, 202), // Shinigami
    ];
    for (final row in rows) {
      page.fill(row, 230, 230, 230);
    }
    const texts = [
      'Credits',
      'SHINIGAMI',
      'Translator',
      'Shinigami',
      'Proofreader',
      'Shinigami',
    ];
    final bubbles = fitBubblesToPage(
      [
        for (var i = 0; i < rows.length; i++)
          TextBubble(
            text: texts[i],
            rect: page.norm(rows[i]),
            vertical: false,
            letterSize: 14 / 400,
          ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles.map((b) => b.text), [
      'Credits',
      'SHINIGAMI',
      'Translator Shinigami',
      'Proofreader Shinigami',
    ]);
    // A title over its small byline stays apart too.
    final title = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 40, 40, 40)
      ..fill(const Rect.fromLTRB(40, 40, 200, 80), 230, 230, 230)
      ..fill(const Rect.fromLTRB(40, 86, 180, 100), 230, 230, 230);
    final card = fitBubblesToPage(
      [
        TextBubble(
          text: 'Eleceed',
          rect: title.norm(const Rect.fromLTRB(40, 40, 200, 80)),
          vertical: false,
          letterSize: 40 / 400,
        ),
        TextBubble(
          text: 'By Son Jeho',
          rect: title.norm(const Rect.fromLTRB(40, 86, 180, 100)),
          vertical: false,
          letterSize: 14 / 400,
        ),
      ],
      title.rgba,
      title.width,
      title.height,
    );
    expect(card, hasLength(2));
  });

  test('a credits table keeps its roles and names apart', () {
    // White page: a column of roles, a column of names beside it, about a
    // letter apart. Read as one text they came out "Role: Role: … Name
    // Name …".
    final page = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 255, 255, 255);
    const roles = Rect.fromLTRB(70, 100, 152, 220);
    const names = Rect.fromLTRB(163, 101, 360, 222);
    for (var y = 100; y < 220; y += 15) {
      page
        ..fill(Rect.fromLTRB(70, y + 0.0, 150, y + 11.0), 20, 20, 20)
        ..fill(Rect.fromLTRB(163, y + 1.0, 300, y + 12.0), 20, 20, 20);
    }
    final bubbles = fitBubblesToPage(
      [
        TextBubble(
          text: 'Karya Asli: Kepala Penulis: Editor:',
          rect: page.norm(roles),
          vertical: false,
          letterSize: 11 / 400,
        ),
        TextBubble(
          text: 'Owl Cute Abalone Jin Xiao Ming',
          rect: page.norm(names),
          vertical: false,
          letterSize: 11 / 400,
        ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles, hasLength(2));
  });

  test('links in a box stay apart: no row joins across another', () {
    // A grey links box, rows a line apart: a header, one link, two links
    // side by side, then a line under them.
    final page = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 40, 40, 40)
      ..fill(const Rect.fromLTRB(40, 90, 360, 200), 120, 120, 120);
    final rows = <(String, Rect)>[
      ('LINKS', const Rect.fromLTRB(170, 100, 230, 114)),
      ('patreon.com/scans', const Rect.fromLTRB(130, 126, 270, 140)),
      ('discord.gg/abc', const Rect.fromLTRB(60, 152, 180, 166)),
      ('scans.com', const Rect.fromLTRB(220, 152, 340, 166)),
      ('JOIN OUR DISCORD', const Rect.fromLTRB(80, 178, 320, 192)),
    ];
    for (final (_, rect) in rows) {
      page.fill(rect, 230, 230, 230);
    }
    final bubbles = fitBubblesToPage(
      [
        for (final (text, rect) in rows)
          TextBubble(
            text: text,
            rect: page.norm(rect),
            vertical: false,
            letterSize: 14 / 400,
          ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles.map((b) => b.text), [
      'LINKS patreon.com/scans',
      'discord.gg/abc',
      'scans.com',
      'JOIN OUR DISCORD',
    ]);
  });

  test('lines of one bubble join whatever order they come in', () {
    final page = _Page(400, 400)
      ..fill(const Rect.fromLTWH(0, 0, 400, 400), 120, 120, 120)
      ..fill(const Rect.fromLTRB(96, 76, 304, 244), 0, 0, 0)
      ..fill(const Rect.fromLTRB(100, 80, 300, 240), 255, 255, 255);
    final lines = <(String, Rect)>[
      ('WHAT', const Rect.fromLTRB(170, 110, 230, 124)),
      ('HERE?', const Rect.fromLTRB(165, 150, 235, 164)),
      ('ARE YOU DOING', const Rect.fromLTRB(140, 130, 260, 144)),
    ];
    for (final (_, rect) in lines) {
      page.fill(rect, 0, 0, 0);
    }
    final bubbles = fitBubblesToPage(
      [
        for (final (text, rect) in lines)
          TextBubble(
            text: text,
            rect: page.norm(rect),
            vertical: false,
            letterSize: 14 / 400,
          ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles, hasLength(1));
    expect(bubbles.single.text, 'WHAT ARE YOU DOING HERE?');
  });

  test('lines of a see-through bubble stacked tight become one text', () {
    final page = _Page(400, 400);
    // The art shows through the bubble: stripes every 3 pixels.
    for (var x = 0; x < 400; x += 3) {
      page.fill(Rect.fromLTWH(x.toDouble(), 0, 1, 400), 255, 255, 255);
    }
    final lines = <(String, Rect)>[
      ('TO', const Rect.fromLTRB(180, 100, 220, 120)),
      ('DAWNBARTH!', const Rect.fromLTRB(140, 128, 260, 148)),
    ];
    final bubbles = fitBubblesToPage(
      [
        for (final (text, rect) in lines)
          TextBubble(
            text: text,
            rect: page.norm(rect),
            vertical: false,
            letterSize: 20 / 400,
          ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    expect(bubbles, hasLength(1));
    expect(bubbles.single.text, 'TO DAWNBARTH!');
  });

  test('lines over art a line apart, or out of line, stay apart', () {
    final page = _Page(400, 400);
    for (var x = 0; x < 400; x += 3) {
      page.fill(Rect.fromLTWH(x.toDouble(), 0, 1, 400), 255, 255, 255);
    }
    List<TextBubble> fit(List<(String, Rect)> lines) => fitBubblesToPage(
      [
        for (final (text, rect) in lines)
          TextBubble(
            text: text,
            rect: page.norm(rect),
            vertical: false,
            letterSize: 20 / 400,
          ),
      ],
      page.rgba,
      page.width,
      page.height,
    );
    // A line's height between them.
    expect(
      fit([
        ('BOOM', const Rect.fromLTRB(160, 100, 240, 120)),
        ('CRASH', const Rect.fromLTRB(150, 144, 250, 164)),
      ]),
      hasLength(2),
    );
    // Close, but one starts where the other ends.
    expect(
      fit([
        ('BOOM', const Rect.fromLTRB(60, 100, 160, 120)),
        ('CRASH', const Rect.fromLTRB(140, 126, 300, 146)),
      ]),
      hasLength(2),
    );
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

  test('a joined word breaks after its hyphen instead of shrinking', () {
    const box = Size(80, 200);
    final size = fitFontSize('bersih-bersih', box);
    // Bigger than the whole word on one line would allow.
    expect(widestWord('bersih bersih', size), greaterThan(box.width / 2));
    expect(widestWord('bersihbersih', size), greaterThan(box.width));
    final painter = TextPainter(
      text: TextSpan(
        text: 'bersih-bersih',
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: box.width);
    // Two lines, broken right after the hyphen.
    expect(painter.computeLineMetrics(), hasLength(2));
    expect(painter.getLineBoundary(const TextPosition(offset: 0)).end, 7);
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

  void expectApart(List<BubbleLayout> layouts) {
    for (var i = 0; i < layouts.length; i++) {
      for (var j = i + 1; j < layouts.length; j++) {
        expect(
          layouts[i].rect.deflate(0.5).overlaps(layouts[j].rect),
          isFalse,
          reason: '${layouts[i].text} / ${layouts[j].text}',
        );
      }
    }
  }

  test('caption boxes drawn over each other split the space', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    // Two dark caption boxes; the second is drawn over the first's corner.
    const bubbles = [
      TextBubble(
        text:
            'Karena dia yang menganggap Yuuto tidak lebih dari sekadar '
            'produk sampingan, aku jadi tidak mempercayai laki-laki.',
        rect: Rect.fromLTWH(0.12, 0.12, 0.2, 0.2),
        vertical: false,
        area: Rect.fromLTWH(0.1, 0.1, 0.3, 0.3),
        fill: 0xFF111111,
      ),
      TextBubble(
        text:
            'Dia meninggalkanku begitu aku hamil Yuuto saat berusia 18 tahun.',
        rect: Rect.fromLTWH(0.33, 0.06, 0.22, 0.1),
        vertical: false,
        area: Rect.fromLTWH(0.3, 0.05, 0.28, 0.14),
        fill: 0xFF111111,
      ),
    ];
    final layouts = layoutBubbles(bubbles, image);
    expectApart(layouts);
    for (final layout in layouts) {
      expect(
        widestWord(layout.text, layout.fontSize),
        lessThanOrEqualTo(layout.rect.width - layout.padding * 2 + 0.5),
        reason: layout.text,
      );
    }
  });

  test('a box with no free room left shrinks its type, not over others', () {
    const image = Rect.fromLTWH(0, 0, 300, 300);
    // Four bubbles fill the page; the first has far too much to say.
    const bubbles = [
      TextBubble(
        text:
            'Ah... tapi meskipun sudah kupikirkan berkali-kali, aku tetap '
            'merasa sedikit lelah, mungkin karena aku terlalu memaksakan diri '
            'hari ini. Kurasa aku perlu istirahat di sini selama seminggu.',
        rect: Rect.fromLTWH(0.05, 0.05, 0.4, 0.15),
        vertical: false,
        area: Rect.fromLTWH(0, 0, 0.5, 0.5),
      ),
      TextBubble(
        text: 'Jadi jangan khawatir.',
        rect: Rect.fromLTWH(0.6, 0.1, 0.3, 0.2),
        vertical: false,
        area: Rect.fromLTWH(0.5, 0, 0.5, 0.5),
      ),
      TextBubble(
        text: 'Kamu naif sekali, Tante.',
        rect: Rect.fromLTWH(0.1, 0.6, 0.3, 0.2),
        vertical: false,
        area: Rect.fromLTWH(0, 0.5, 0.5, 0.5),
      ),
      TextBubble(
        text: 'Kamu sudah berjanji padaku!!',
        rect: Rect.fromLTWH(0.6, 0.6, 0.3, 0.2),
        vertical: false,
        area: Rect.fromLTWH(0.5, 0.5, 0.5, 0.5),
      ),
    ];
    expectApart(layoutBubbles(bubbles, image));
  });

  test('a label over the art steps out of a speech bubble beside it', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    const bubbles = [
      // A sound effect over the art, right against the bubble.
      TextBubble(
        text: 'tertawa terbahak-bahak',
        rect: Rect.fromLTWH(0.3, 0.3, 0.05, 0.12),
        vertical: true,
      ),
      TextBubble(
        text: 'PELAYARAN NTR',
        rect: Rect.fromLTWH(0.36, 0.28, 0.3, 0.05),
        vertical: false,
        area: Rect.fromLTWH(0.34, 0.26, 0.4, 0.1),
      ),
    ];
    expectApart(layoutBubbles(bubbles, image));
  });

  test('bubbles with room share one type size', () {
    const image = Rect.fromLTWH(0, 0, 400, 600);
    const bubbles = [
      TextBubble(
        text: 'Ha... Yuuto!! Jangan merusak suasana!',
        rect: Rect.fromLTWH(0.05, 0.05, 0.25, 0.12),
        vertical: false,
      ),
      TextBubble(
        text: 'Ibu menyukainya.',
        rect: Rect.fromLTWH(0.4, 0.05, 0.25, 0.12),
        vertical: false,
      ),
      TextBubble(
        text: 'Bukankah baju renang Ibu agak terlalu berani?',
        rect: Rect.fromLTWH(0.7, 0.05, 0.25, 0.12),
        vertical: false,
      ),
      TextBubble(
        text: 'Kyaaah, yang terbaik!!',
        rect: Rect.fromLTWH(0.05, 0.4, 0.25, 0.12),
        vertical: false,
      ),
    ];
    final sizes = layoutBubbles(bubbles, image).map((l) => l.fontSize).toList()
      ..sort();
    // Only a bubble too full for it is smaller; short lines are not larger.
    expect(sizes.last, lessThanOrEqualTo(sizes[1] + 0.01));
  });
}
