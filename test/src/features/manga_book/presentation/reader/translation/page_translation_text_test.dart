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
}
