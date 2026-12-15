import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_text.dart';

void main() {
  group('groupBubbles from lines', () {
    test('merges stacked horizontal lines of one bubble, top to bottom', () {
      final bubbles = groupBubbles(
        const [
          TextBlock('뭐 하는 거야?', Rect.fromLTWH(0.34, 0.20, 0.28, 0.035)),
          TextBlock('너 여기서', Rect.fromLTWH(0.38, 0.16, 0.20, 0.035)),
          // Another bubble, far below.
          TextBlock('오늘은 정말', Rect.fromLTWH(0.40, 0.60, 0.25, 0.035)),
          TextBlock('운이 좋은 날이야', Rect.fromLTWH(0.39, 0.64, 0.32, 0.035)),
        ],
        aspect: 0.7,
        paragraphs: false,
      );
      expect(bubbles.map((b) => b.text), [
        '너 여기서 뭐 하는 거야?',
        '오늘은 정말 운이 좋은 날이야',
      ]);
      expect(bubbles.every((b) => !b.vertical), isTrue);
      expect(bubbles.first.rect.top, closeTo(0.16, 1e-9));
      expect(bubbles.first.rect.bottom, closeTo(0.235, 1e-9));
    });

    test('joins Chinese lines without spaces', () {
      final bubbles = groupBubbles(
        const [
          TextBlock('你为什么', Rect.fromLTWH(0.38, 0.17, 0.2, 0.04)),
          TextBlock('会在这里？', Rect.fromLTWH(0.36, 0.215, 0.24, 0.04)),
        ],
        aspect: 0.7,
        paragraphs: false,
      );
      expect(bubbles.single.text, '你为什么会在这里？');
    });

    test('reads vertical Japanese columns right to left', () {
      // Three tall columns of one bubble, given in a jumbled order.
      final bubbles = groupBubbles(
        const [
          TextBlock('ここに', Rect.fromLTWH(0.74, 0.12, 0.04, 0.12)),
          TextBlock('なんで', Rect.fromLTWH(0.80, 0.12, 0.04, 0.12)),
          TextBlock('いるの？', Rect.fromLTWH(0.68, 0.12, 0.04, 0.14)),
        ],
        aspect: 0.7,
        paragraphs: false,
      );
      expect(bubbles.single.text, 'なんでここにいるの？');
      expect(bubbles.single.vertical, isTrue);
    });

    test('joins English lines with spaces and mends broken words', () {
      final bubbles = groupBubbles(
        const [
          TextBlock('WHAT ARE YOU', Rect.fromLTWH(0.3, 0.1, 0.3, 0.03)),
          TextBlock('DOING HERE?', Rect.fromLTWH(0.31, 0.135, 0.28, 0.03)),
          TextBlock('It was unbeliev-', Rect.fromLTWH(0.3, 0.5, 0.3, 0.03)),
          TextBlock('able', Rect.fromLTWH(0.4, 0.535, 0.1, 0.03)),
        ],
        aspect: 0.7,
        paragraphs: false,
      );
      expect(bubbles.map((b) => b.text), [
        'WHAT ARE YOU DOING HERE?',
        'It was unbelievable',
      ]);
    });

    test('leaves page numbers, symbols and one-letter sounds alone', () {
      final bubbles = groupBubbles(
        const [
          TextBlock('12', Rect.fromLTWH(0.45, 0.95, 0.05, 0.02)),
          TextBlock('!!', Rect.fromLTWH(0.1, 0.1, 0.05, 0.02)),
          TextBlock('A', Rect.fromLTWH(0.6, 0.3, 0.05, 0.05)),
          TextBlock('ドン', Rect.fromLTWH(0.2, 0.4, 0.1, 0.05)),
        ],
        aspect: 0.7,
        paragraphs: false,
      );
      expect(bubbles.map((b) => b.text), ['ドン']);
    });

    test('keeps lines of very different sizes apart', () {
      final bubbles = groupBubbles(
        const [
          TextBlock('CHAPTER ONE', Rect.fromLTWH(0.2, 0.1, 0.6, 0.08)),
          TextBlock('The next morning', Rect.fromLTWH(0.3, 0.19, 0.4, 0.02)),
        ],
        aspect: 0.7,
        paragraphs: false,
      );
      expect(bubbles, hasLength(2));
    });
  });

  test('paragraph blocks (iOS 26) are bubbles as they are, in their order', () {
    final bubbles = groupBubbles(
      const [
        TextBlock('お前を待っていたんだ', Rect.fromLTWH(0.17, 0.5, 0.06, 0.2)),
        TextBlock('너 여기서 뭐 하는 거야?', Rect.fromLTWH(0.34, 0.17, 0.28, 0.08)),
      ],
      aspect: 0.7,
      paragraphs: true,
    );
    // Vision gives paragraphs in reading order already.
    expect(bubbles.map((b) => b.text), ['お前を待っていたんだ', '너 여기서 뭐 하는 거야?']);
    // One tall column: vertical.
    expect(bubbles.first.vertical, isTrue);
    expect(bubbles.last.vertical, isFalse);
  });

  test('paragraph columns of one caption become one bubble', () {
    final bubbles = groupBubbles(
      const [
        // One caption's columns, each read as its own paragraph.
        TextBlock('自然とこのような', Rect.fromLTWH(0.20, 0.10, 0.04, 0.30)),
        TextBlock('女達が子産みに', Rect.fromLTWH(0.15, 0.16, 0.04, 0.26)),
        // Another caption across the page, and lines of a speech bubble
        // stacked close together, which stay as Vision read them.
        TextBlock('ゆえに', Rect.fromLTWH(0.80, 0.05, 0.04, 0.10)),
        TextBlock('WHAT ARE YOU', Rect.fromLTWH(0.3, 0.6, 0.3, 0.03)),
        TextBlock('DOING HERE?', Rect.fromLTWH(0.31, 0.635, 0.28, 0.03)),
      ],
      aspect: 0.7,
      paragraphs: true,
    );
    expect(bubbles.map((b) => b.text), [
      '自然とこのような女達が子産みに',
      'ゆえに',
      'WHAT ARE YOU',
      'DOING HERE?',
    ]);
    expect(bubbles.first.vertical, isTrue);
    expect(bubbles.first.rect.left, closeTo(0.15, 1e-9));
    expect(bubbles.first.rect.right, closeTo(0.24, 1e-9));
  });

  test('TextBubble survives the disk cache round trip', () {
    const bubble = TextBubble(
      text: 'Hi',
      rect: Rect.fromLTWH(0.1, 0.2, 0.3, 0.4),
      vertical: true,
    );
    final back = TextBubble.fromJson(bubble.toJson())!;
    expect(back.text, 'Hi');
    expect(back.rect, bubble.rect);
    expect(back.vertical, isTrue);
    expect(TextBubble.fromJson({'t': 1}), isNull);
  });

  test('clean translation data survives the disk cache round trip', () {
    const bubble = TextBubble(
      text: 'Hi',
      rect: Rect.fromLTWH(0.1, 0.2, 0.3, 0.4),
      vertical: false,
      letters: [Rect.fromLTWH(0.1, 0.2, 0.1, 0.05)],
      letterSize: 0.02,
      caps: true,
    );
    final back = TextBubble.fromJson(bubble.toJson())!;
    expect(back.letters, bubble.letters);
    expect(back.letterSize, 0.02);
    expect(back.caps, isTrue);
    // Results cached before clean translation have none of it.
    final old = TextBubble.fromJson({
      't': 'Hi',
      'r': [0.1, 0.2, 0.3, 0.4],
    })!;
    expect(old.letters, isEmpty);
    expect(old.letterSize, isNull);
    expect(old.caps, isFalse);
  });

  test('a translation is in capitals when its original was', () {
    const bubble = TextBubble(
      text: 'WHAT ARE YOU DOING?!',
      rect: Rect.zero,
      vertical: false,
    );
    expect(bubble.translated('Kamu sedang apa?!').caps, isTrue);
    expect(
      bubble.copyWith(text: 'What are you doing?').translated('Apa?').caps,
      isFalse,
    );
    expect(writtenInCapitals('HUH... ok'), isTrue);
    expect(writtenInCapitals('一緒に'), isFalse);
  });

  test('bubbles keep their words\' boxes and the letter size', () {
    final bubbles = groupBubbles(
      const [
        TextBlock(
          'HELLO THERE',
          Rect.fromLTRB(0.1, 0.1, 0.4, 0.12),
          letters: [
            Rect.fromLTRB(0.1, 0.1, 0.2, 0.12),
            Rect.fromLTRB(0.25, 0.1, 0.4, 0.12),
          ],
          letterSize: 0.018,
        ),
      ],
      aspect: 0.7,
      paragraphs: true,
    );
    expect(bubbles.single.letters, hasLength(2));
    expect(bubbles.single.letterSize, 0.018);
    // Lines without boxes: the line is the letters, its height their size.
    final lines = groupBubbles(
      const [
        TextBlock('ONE LINE', Rect.fromLTRB(0.1, 0.1, 0.4, 0.13)),
        TextBlock('AND MORE', Rect.fromLTRB(0.1, 0.135, 0.4, 0.165)),
      ],
      aspect: 0.7,
      paragraphs: false,
    );
    expect(lines.single.letters, hasLength(2));
    expect(lines.single.letterSize, closeTo(0.03, 1e-9));
  });

  test('a CJK title read row by row is rebuilt into columns', () {
    // Two columns, 전지적 (left) and 독자시점 (right), that the reader took
    // as rows: 전 alone, 지독, 적자, then 시 and 점 alone.
    Rect cell(int column, int row) =>
        Rect.fromLTWH(0.5 + column * 0.1, 0.1 + row * 0.07, 0.08, 0.06);
    TextBlock row(List<(String, int, int)> chars) => TextBlock(
      chars.map((c) => c.$1).join(),
      chars.map((c) => cell(c.$2, c.$3)).reduce((a, b) => a.expandToInclude(b)),
      symbols: [for (final c in chars) (c.$1, cell(c.$2, c.$3))],
    );
    final blocks = rebuildCjkColumns([
      const TextBlock('Chapter 1', Rect.fromLTWH(0.1, 0.8, 0.3, 0.03)),
      row([('전', 0, 0)]),
      row([('지', 0, 1), ('독', 1, 1)]),
      row([('적', 0, 2), ('자', 1, 2)]),
      row([('시', 1, 3)]),
      row([('점', 1, 4)]),
    ], 1.0);
    expect(blocks.map((b) => b.text), ['Chapter 1', '전지적 독자시점']);
    final title = blocks.last;
    expect(title.vertical, isTrue);
    expect(title.letters, hasLength(2));
    // Whole columns: a character the reader missed is erased too.
    expect(title.letters.last.top, closeTo(cell(1, 1).top, 1e-9));
    expect(title.letters.last.bottom, closeTo(cell(1, 4).bottom, 1e-9));
    // Japanese columns read right to left.
    final japanese = rebuildCjkColumns([
      row([('一', 0, 0), ('緒', 1, 0)]),
      row([('に', 0, 1), ('来', 1, 1)]),
    ], 1.0);
    expect(japanese.single.text, '緒来一に');
    // Text set in rows stays as it was.
    final rows = [
      row([('一', 0, 0), ('緒', 1, 0), ('に', 2, 0)]),
    ];
    expect(rebuildCjkColumns(rows, 1.0), same(rows));
  });

  group('rejoinSplitLines', () {
    // Letters 0.02 wide and 0.03 tall, a space 0.012: about 0.4 letter.
    (Rect, List<(String, Rect)>) word(String text, double left, int row) {
      final top = 0.1 + row * 0.04;
      return (
        Rect.fromLTWH(left, top, text.length * 0.02, 0.03),
        [
          for (var i = 0; i < text.length; i++)
            (text[i], Rect.fromLTWH(left + i * 0.02, top, 0.02, 0.03)),
        ],
      );
    }

    TextBlock block(List<(Rect, List<(String, Rect)>)> words) => TextBlock(
      words.map((w) => w.$2.map((c) => c.$1).join()).join(' '),
      words.map((w) => w.$1).reduce((a, b) => a.expandToInclude(b)),
      letters: [for (final w in words) w.$1],
      symbols: [for (final w in words) ...w.$2],
      letterSize: 0.03,
    );

    test('lines cut into paragraphs side by side are read row by row', () {
      final blocks = rejoinSplitLines([
        const TextBlock('Chapter 1', Rect.fromLTWH(0.1, 0.8, 0.3, 0.03)),
        block([
          word('BESIDES,', 0.30, 0),
          word('STILL', 0.27, 1),
          word('TOO', 0.382, 1),
        ]),
        block([word("IT'S", 0.472, 0), word('EARLY', 0.454, 1)]),
        block([word('TO', 0.33, 2)]),
        block([word('CELEBRATE.', 0.382, 2)]),
      ], 1.0);
      // Rows stacked under each other are the bubbles' to join, as for
      // any lines read apart.
      expect(blocks.map((b) => b.text), [
        'Chapter 1',
        "BESIDES, IT'S\nSTILL TOO EARLY",
        'TO CELEBRATE.',
      ]);
      expect(blocks[1].letters, hasLength(5));
      expect(blocks[1].letterSize, 0.03);
    });

    test('items a wider gap apart and stacked lines stay as they are', () {
      final credits = [
        block([word('Translator', 0.1, 0)]),
        block([word('Reza', 0.4, 0)]),
      ];
      expect(rejoinSplitLines(credits, 1.0), same(credits));
      final stacked = [
        block([word('WAIT', 0.3, 0)]),
        block([word('FOR ME!', 0.3, 1)]),
      ];
      expect(rejoinSplitLines(stacked, 1.0), same(stacked));
      // Letters of another size: a title beside its byline.
      final sizes = [
        block([word('BIG', 0.3, 0)]),
        TextBlock(
          'small',
          Rect.fromLTWH(0.372, 0.1, 0.05, 0.015),
          letters: const [Rect.fromLTWH(0.372, 0.1, 0.05, 0.015)],
          symbols: const [('s', Rect.fromLTWH(0.372, 0.1, 0.01, 0.015))],
          letterSize: 0.015,
        ),
      ];
      expect(rejoinSplitLines(sizes, 1.0), same(sizes));
    });
  });

  test('furigana beside a column is erased but not read', () {
    // あれ on the right, 黒瀬くん on its left, and くろせ in small kana
    // between them, beside 黒瀬.
    TextBlock column(List<(String, Rect)> chars) => TextBlock(
      chars.map((c) => c.$1).join(),
      chars.map((c) => c.$2).reduce((a, b) => a.expandToInclude(b)),
      symbols: chars,
    );
    Rect main(double left, int row) =>
        Rect.fromLTWH(left, 0.1 + row * 0.065, 0.08, 0.06);
    Rect small(int row) => Rect.fromLTWH(0.635, 0.1 + row * 0.04, 0.035, 0.035);
    final blocks = rebuildCjkColumns([
      column([('あ', main(0.7, 0)), ('れ', main(0.7, 1))]),
      column([('く', small(0)), ('ろ', small(1)), ('せ', small(2))]),
      column([
        ('黒', main(0.55, 0)),
        ('瀬', main(0.55, 1)),
        ('く', main(0.55, 2)),
        ('ん', main(0.55, 3)),
      ]),
    ], 1.0);
    expect(blocks.single.text, 'あれ黒瀬くん');
    // Its box stays, so cleaning erases it too.
    expect(blocks.single.letters, hasLength(3));
    // Small kana of the text itself (ょ, っ) sit in its column and stay.
    final own = rebuildCjkColumns([
      column([
        ('今', main(0.55, 0)),
        ('日', main(0.55, 1)),
        ('ょ', Rect.fromLTWH(0.57, 0.1 + 2 * 0.065, 0.045, 0.045)),
      ]),
      column([('あ', main(0.7, 0)), ('っ', main(0.7, 1))]),
    ], 1.0);
    expect(own.single.text, 'あっ今日ょ');
  });

  group('pageLanguage', () {
    test('goes by script for Japanese, Korean and Chinese', () {
      // Kanji with kana is Japanese even when NaturalLanguage says Chinese.
      expect(pageLanguage('お前を待っていたんだ', 'zh-Hans'), 'ja');
      expect(pageLanguage('너 여기서 뭐 하는 거야?', null), 'ko');
      expect(pageLanguage('我一直在等你回来', null), 'zh-Hans');
      expect(pageLanguage('我一直在等你回來', 'zh-Hant'), 'zh-Hant');
    });

    test('goes by NaturalLanguage for other scripts', () {
      expect(pageLanguage('What are you doing here?', 'en'), 'en');
      expect(pageLanguage('Kenapa kamu di sini?', 'id'), 'id');
      expect(pageLanguage('Hmm', 'und'), isNull);
      expect(pageLanguage('Hmm', null), isNull);
      // One sound effect in kana does not make an English page Japanese.
      expect(pageLanguage('Wait for me at the gate.\nドン', 'en'), 'en');
    });
  });

  group('leaveSoundEffects', () {
    TextBubble b(String text) =>
        TextBubble(text: text, rect: Rect.zero, vertical: false);
    List<String> kept(List<String> texts) => leaveSoundEffects([
      for (final t in texts) b(t),
    ]).map((b) => b.text).toList();

    test('a few letters in the page\'s other script are left', () {
      expect(kept(['Wait for me at the gate.', 'ギョッ', 'ドン!!']), [
        'Wait for me at the gate.',
      ]);
      expect(kept(['お前を待っていたんだ', 'BAM!']), ['お前を待っていたんだ']);
    });

    test('longer text in the other script, and the page\'s own, stay', () {
      expect(kept(['Wait for me.', 'ちょっと待ってよ']), ['Wait for me.', 'ちょっと待ってよ']);
      expect(kept(['ドン', 'ゴゴゴ']), ['ドン', 'ゴゴゴ']);
      expect(kept(['OK', 'NO']), ['OK', 'NO']);
    });

    test('a few letters in any other script are left', () {
      // OCR reads drawn lines as Thai on an English page.
      expect(kept(['YOU SEEM FOND OF BEING PUNISHED.', 'ภา', 'COLA?']), [
        'YOU SEEM FOND OF BEING PUNISHED.',
        'COLA?',
      ]);
      expect(kept(['Подожди меня у ворот.', 'BAM!']), [
        'Подожди меня у ворот.',
      ]);
      // Latin with marks is Latin.
      expect(kept(['Đợi tôi ở cổng nhé.', 'Ừ!']), [
        'Đợi tôi ở cổng nhé.',
        'Ừ!',
      ]);
      // No script ahead: nothing is left out.
      expect(kept(['ABC', 'Где']), ['ABC', 'Где']);
    });

    test('a noise with no vowel is left, words are not', () {
      expect(kept(['TCH...!', 'Wait for me.', 'HMPH', 'PSST!']), [
        'Wait for me.',
      ]);
      expect(kept(['MY GOD!', 'WHY?', 'NO.']), ['MY GOD!', 'WHY?', 'NO.']);
    });
  });

  group('needsTranslation', () {
    test('only for another language', () {
      expect(needsTranslation('ja', 'en'), isTrue);
      expect(needsTranslation('en', 'en'), isFalse);
      expect(needsTranslation('en-US', 'en'), isFalse);
      expect(needsTranslation('pt-BR', 'pt-BR'), isFalse);
      expect(needsTranslation('id', 'en'), isTrue);
      // Unknown: translate, the framework works the language out.
      expect(needsTranslation(null, 'en'), isTrue);
    });

    test('Simplified and Traditional Chinese count as different', () {
      expect(needsTranslation('zh-Hans', 'zh-Hant'), isTrue);
      expect(needsTranslation('zh', 'zh-Hans'), isFalse);
      expect(needsTranslation('zh-TW', 'zh-Hant'), isFalse);
    });

    test('Indonesian read as Malay is not translated to Indonesian', () {
      expect(needsTranslation('ms', 'id'), isFalse);
      expect(needsTranslation('id', 'ms'), isFalse);
      expect(needsTranslation('in', 'id'), isFalse);
      expect(needsTranslation('ms-MY', 'id'), isFalse);
      expect(needsTranslation('ms', 'en'), isTrue);
      expect(needsTranslation('en', 'id'), isTrue);
    });
  });

  test('seriesLanguage ignores sources of many languages', () {
    expect(seriesLanguage('ja'), 'ja');
    expect(seriesLanguage('all'), isNull);
    expect(seriesLanguage('multi'), isNull);
    expect(seriesLanguage('localsourcelang'), isNull);
    expect(seriesLanguage(''), isNull);
    expect(seriesLanguage(null), isNull);
  });

  test('translationLanguage gives codes Apple Translation accepts', () {
    expect(translationLanguage('zh'), 'zh-Hans');
    expect(translationLanguage('zh-Hant'), 'zh-Hant');
    expect(translationLanguage('zh-TW'), 'zh-Hant');
    expect(translationLanguage('pt'), 'pt-BR');
    expect(translationLanguage('es-419'), 'es');
    expect(translationLanguage('in'), 'id');
    expect(translationLanguage('ko'), 'ko');
  });

  test('defaultTranslationTarget follows the app language', () {
    expect(defaultTranslationTarget(const Locale('id')), 'id');
    expect(defaultTranslationTarget(const Locale('en', 'GB')), 'en');
    expect(
      defaultTranslationTarget(
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ),
      'zh-Hant',
    );
    expect(defaultTranslationTarget(const Locale('pt', 'PT')), 'pt-BR');
    // A language translation cannot write falls back to English.
    expect(defaultTranslationTarget(const Locale('eo')), 'en');
    expect(defaultTranslationTarget(null), 'en');
  });

  test('a line may break after the hyphen of a joined word', () {
    expect(lineUnits('Hari ini disuruh bersih-bersih lagi ya?'), [
      'Hari',
      'ini',
      'disuruh',
      'bersih-',
      'bersih',
      'lagi',
      'ya?',
    ]);
    expect(lineUnits('Eh, itu Kurose-kun, kan?'), [
      'Eh,',
      'itu',
      'Kurose-',
      'kun,',
      'kan?',
    ]);
    // A stutter and a lone letter stay whole.
    expect(lineUnits('T-Tuan Pembaca?  X-ray'), [
      'T-Tuan',
      'Pembaca?',
      'X-ray',
    ]);
  });
}
