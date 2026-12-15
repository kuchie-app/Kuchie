import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/painting.dart' as painting;
import 'package:flutter/services.dart' show FontLoader, rootBundle;

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_clean.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_clean_text.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_service.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_text.dart';

/// Answers each clean when the test says so.
class _HeldChannel extends PageCleanChannel {
  final calls = <({String path, bool inpaint, Completer<Object?> answer})>[];

  @override
  Future<Object?> clean({
    Uint8List? rgba,
    int width = 0,
    int height = 0,
    String? path,
    required int maxPixels,
    required List<TextBubble> bubbles,
    required String directory,
    required bool inpaint,
  }) {
    final answer = Completer<Object?>();
    calls.add((path: path!, inpaint: inpaint, answer: answer));
    return answer.future;
  }
}

/// Pages read from files that are not decoded here.
class _Translations extends PageTranslationService {
  _Translations(Directory cache)
    : super(cacheDirectory: () async => cache, retryDelay: Duration.zero);

  @override
  Future<(Uint8List, int, int)?> pixelsOf(
    PageTranslationRequest request,
  ) async => null;
}

Map<String, Object> _answer({required bool art, bool erased = true}) => {
  'patches': <Object>[],
  'blocks': [
    {
      'flat': !art,
      'ink': 0xFF111111,
      'rim': 0xFFFFFFFF,
      'paper': 0xFFFFFFFF,
      'erased': erased,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the clean queue', () {
    late Directory cache;
    late _HeldChannel channel;
    late PageCleanService cleaner;
    const page = PageTranslation(
      size: Size(700, 1000),
      bubbles: [
        TextBubble(
          text: 'Hi',
          rect: Rect.fromLTWH(0.2, 0.2, 0.2, 0.05),
          vertical: false,
        ),
      ],
    );
    PageTranslationRequest request(String path) => PageTranslationRequest(
      key: 'https://example.test/$path',
      filePath: path,
      target: 'en',
      seriesLanguage: null,
    );

    setUp(() async {
      cache = await Directory.systemTemp.createTemp('kuchie-clean-queue');
      channel = _HeldChannel();
      cleaner = PageCleanService(_Translations(cache), channel: channel);
    });

    tearDown(() => cache.delete(recursive: true));

    // Files are read for real: wait for the next call to the channel.
    Future<void> called(int count) async {
      for (var i = 0; i < 200 && channel.calls.length < count; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(channel.calls, hasLength(count));
    }

    test('a dialogue page is not held up by art redrawn on a cover', () async {
      CleanedPage? draft;
      final cover = cleaner.clean(
        request('cover'),
        page,
        inpaint: true,
        onDraft: (page) => draft = page,
      );
      await called(1);
      // Plain paper first, without the model.
      expect(channel.calls.single, (
        path: 'cover',
        inpaint: false,
        answer: channel.calls.single.answer,
      ));
      channel.calls.single.answer.complete(_answer(art: true, erased: false));
      await called(2);
      expect(draft!.styles.single!.erased, isFalse);
      // The cover's art is being redrawn, for seconds.
      expect(channel.calls.last.inpaint, isTrue);

      var dialogueDone = false;
      final dialogue = cleaner.clean(request('p2'), page, inpaint: true);
      unawaited(dialogue.then((_) => dialogueDone = true));
      await called(3);
      expect(channel.calls.last.path, 'p2');
      expect(channel.calls.last.inpaint, isFalse);
      channel.calls.last.answer.complete(_answer(art: false));
      final plain = await dialogue;
      // Only plain paper: done, without a pass with the model.
      expect(plain!.styles.single!.erased, isTrue);
      expect(dialogueDone, isTrue);
      expect(channel.calls.where((c) => c.path == 'p2'), hasLength(1));

      channel.calls[1].answer.complete(_answer(art: true));
      expect((await cover)!.styles.single!.erased, isTrue);
      // Kept: asked again, nothing is cleaned again.
      expect(cleaner.cached(request('p2'), inpaint: true), same(plain));
    });

    test('art that cannot be redrawn keeps the plain pass', () async {
      final cover = cleaner.clean(request('cover'), page, inpaint: true);
      await called(1);
      channel.calls.single.answer.complete(_answer(art: true, erased: false));
      await called(2);
      channel.calls.last.answer.complete('not a page');
      expect((await cover)!.styles.single!.erased, isFalse);
    });
  });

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
          'weight': 0.22,
          'inside': [0.4, 0.2, 0.1, 0.2],
          'wide': [0.35, 0.25, 0.2, 0.1],
        },
        {'flat': 'no'},
        {
          'flat': false,
          'ink': 0xFF050202,
          'rim': 0xFF747474,
          'paper': 0xFFFFFFFF,
          'erased': true,
          'onTone': true,
          'rough': true,
        },
      ],
    }, '/cache/page');
    expect(page!.patches.single.rect, const Rect.fromLTWH(0.1, 0.2, 0.3, 0.1));
    expect(page.patches.single.path, '/cache/page/patch-0.png');
    expect(page.styles.first!.flat, isTrue);
    expect(page.styles.first!.weight, 0.22);
    expect(page.styles.first!.wide, const Rect.fromLTWH(0.35, 0.25, 0.2, 0.1));
    expect(BubbleStyle.fromJson(page.styles.first!.toJson())!.weight, 0.22);
    expect(page.styles.first!.onTone, isFalse);
    expect(page.styles.first!.rough, isFalse);
    final title = BubbleStyle.fromJson(page.styles.last!.toJson())!;
    expect(title.onTone, isTrue);
    expect(title.rough, isTrue);
    // A broken style still holds its bubble's place.
    expect(page.styles, hasLength(3));
    expect(page.styles[1], isNull);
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

    test('two touching bubbles: the text stays out of the other one', () {
      // A figure-8 of two bubbles: the upper one's inside was measured as a
      // strip down through the neck into the lower one, stopping just
      // short of its text.
      const upper = TextBubble(
        text:
            'After all, victory was already within reach. Even without '
            'Sword King Feiyun joining the fray, it would have made no '
            'difference.',
        rect: Rect.fromLTWH(0.3, 0.3, 0.42, 0.07),
        vertical: false,
        area: Rect.fromLTWH(0.29, 0.29, 0.44, 0.09),
        letterSize: 0.012,
      );
      const lower = TextBubble(
        text: 'These thieves are doomed to lose. Hehehe...',
        rect: Rect.fromLTWH(0.4, 0.5, 0.32, 0.05),
        vertical: false,
        area: Rect.fromLTWH(0.37, 0.48, 0.38, 0.09),
        letterSize: 0.012,
      );
      const neck = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTRB(0.36, 0.3, 0.66, 0.495),
        wide: Rect.fromLTRB(0.28, 0.29, 0.74, 0.38),
      );
      final layouts = layoutCleanText([upper, lower], [neck, flat], image);
      final top = layouts.firstWhere((l) => l.$1 == 0).$2.rect;
      // Lettered across the upper bubble, clear of the lower one's text.
      expect(top.bottom, lessThanOrEqualTo(0.5 * 600));
      expect(top.width, greaterThan(0.3 * 400));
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

    test('a shout measured far larger than the dialogue keeps its size', () {
      // Three bubbles of small dialogue and one big "TO" of a shout.
      TextBubble talk(double top) => TextBubble(
        text: 'Anda dengan ini dihukum',
        rect: Rect.fromLTWH(0.1, top, 0.2, 0.04),
        vertical: false,
        area: Rect.fromLTWH(0.08, top - 0.02, 0.24, 0.08),
        letterSize: 0.008,
      );
      const shout = TextBubble(
        text: 'KE',
        rect: Rect.fromLTWH(0.6, 0.6, 0.05, 0.03),
        vertical: false,
        area: Rect.fromLTWH(0.55, 0.55, 0.2, 0.12),
        letterSize: 0.028,
      );
      final layouts = layoutCleanText(
        [talk(0.1), talk(0.25), talk(0.4), shout],
        [flat, flat, flat, flat],
        image,
      );
      final talkSize = layouts.first.$2.fontSize;
      final shoutSize = layouts.last.$2.fontSize;
      // 0.028 × 600 px letters: about 23 px type, not the dialogue's size.
      expect(shoutSize, greaterThan(talkSize * 2));
    });

    group('the original letters\' shape', () {
      // Words of [chars] letters each [wide] times as wide as tall, on
      // 12 px letters (0.02 of the page's 600 px).
      TextBubble original(String text, double wide) {
        var left = 0.2;
        final letters = <Rect>[];
        for (final word in text.split(' ')) {
          final width = word.length * wide * 12 / 400;
          letters.add(Rect.fromLTWH(left, 0.3, width, 0.02));
          left += width + 0.02;
        }
        return TextBubble(
          text: text,
          rect: Rect.fromLTRB(0.2, 0.3, left, 0.32),
          vertical: false,
          area: Rect.fromLTRB(0.1, 0.25, left + 0.1, 0.37),
          letters: letters,
          letterSize: 0.02,
        );
      }

      const heavy = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        weight: 0.25,
      );

      test('narrow heavy capitals are lettered narrow and heavy', () {
        final bubble = original(
          'YOU ENDANGERED HIS MAJESTY',
          0.6,
        ).translated('Anda membahayakan Yang Mulia');
        expect(bubble.letterWidth, closeTo(0.6 * 12 / 400, 1e-9));
        final layout = layoutCleanText([bubble], [heavy], image).single.$2;
        expect(layout.squeeze, closeTo(0.7, 0.01));
        expect(layout.bold, greaterThan(0.05));
        // With no stroke measured, nothing is added.
        final plain = layoutCleanText([bubble], [flat], image).single.$2;
        expect(plain.squeeze, layout.squeeze);
        expect(plain.bold, 0);
      });

      test('letters as wide and light as Comic Neue are left as they are', () {
        final bubble = original('YOU ARE HERE', 0.9).translated('Kau di sini');
        const light = BubbleStyle(
          flat: true,
          ink: 0xFF101010,
          rim: 0xFF808080,
          paper: 0xFFFFFFFF,
          erased: true,
          weight: 0.12,
        );
        final layout = layoutCleanText([bubble], [light], image).single.$2;
        expect(layout.squeeze, 1);
        expect(layout.bold, 0);
      });

      test('small letters, columns and CJK keep the font\'s width', () {
        final lower = original('You are here', 0.5).translated('Kau di sini');
        expect(layoutCleanText([lower], [flat], image).single.$2.squeeze, 1);
        final japanese = original('ここにいる', 0.5).translated('Kau di sini');
        expect(japanese.letterWidth, isNull);
        final intoJapanese = original('YOU ARE HERE', 0.5).translated('ここにいる');
        expect(
          layoutCleanText([intoJapanese], [flat], image).single.$2.squeeze,
          1,
        );
      });

      test('the width is kept with the translation', () {
        final bubble = original('YOU ARE HERE', 0.6).translated('KAU DI SINI');
        final back = TextBubble.fromJson(bubble.toJson())!;
        expect(back.letterWidth, bubble.letterWidth);
      });
    });

    test('in a tall oval, wide text gets the room at its middle', () {
      // Wide original lines; the box of the oval's own shape is narrower
      // than they were, the box of their shape is not.
      const bubble = TextBubble(
        text: 'ANDA MEMBAHAYAKAN YANG MULIA RAJA',
        rect: Rect.fromLTWH(0.4, 0.3, 0.2, 0.06),
        vertical: false,
        letterSize: 0.015,
      );
      const tall = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.43, 0.25, 0.14, 0.16),
      );
      const both = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.43, 0.25, 0.14, 0.16),
        wide: Rect.fromLTWH(0.39, 0.27, 0.22, 0.12),
      );
      final narrow = layoutCleanText([bubble], [tall], image).single.$2;
      final wide = layoutCleanText([bubble], [both], image).single.$2;
      expect(wide.fontSize, greaterThan(narrow.fontSize));
      expect(wide.rect.width, greaterThan(0.14 * image.width));
    });

    test('a box of the text\'s shape a little smaller than it still holds the '
        'translation, inside the outline', () {
      // The bubble's own box was measured too small; the text's own one
      // is 90% of the text: lettering stays in it, not out past the outline.
      const bubble = TextBubble(
        text: 'SAYA DI SINI UNTUK MELAPORKAN PENYELESAIAN QUEST',
        rect: Rect.fromLTWH(0.13, 0.09, 0.2, 0.08),
        vertical: false,
        area: Rect.fromLTWH(0.12, 0.07, 0.22, 0.11),
        letterSize: 0.012,
      );
      const style = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.17, 0.09, 0.11, 0.08),
        wide: Rect.fromLTWH(0.135, 0.094, 0.19, 0.076),
      );
      final layout = layoutCleanText([bubble], [style], image).single.$2;
      final wide = Rect.fromLTWH(
        0.135 * image.width,
        0.094 * image.height,
        0.19 * image.width,
        0.076 * image.height,
      );
      expect(wide.inflate(0.5).contains(layout.rect.topLeft), isTrue);
      expect(wide.inflate(0.5).contains(layout.rect.bottomRight), isTrue);
    });

    test('a word too wide for a tiny bubble is narrowed, never broken', () {
      const bubble = TextBubble(
        text: 'JIKA INI TERUS BERLANJUT, KOMANDAN AKAN...!!!',
        rect: Rect.fromLTWH(0.4, 0.3, 0.05, 0.05),
        vertical: false,
        letterSize: 0.008,
      );
      const tiny = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.4, 0.29, 0.05, 0.07),
      );
      final layout = layoutCleanText([bubble], [tiny], image).single.$2;
      final word = painting.TextPainter(
        text: painting.TextSpan(
          text: 'BERLANJUT,',
          style: painting.TextStyle(
            fontFamily: cleanFontFamily,
            fontWeight: FontWeight.w700,
            fontSize: layout.fontSize,
            letterSpacing: layout.fontSize * layout.bold / 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(word.width * layout.squeeze, lessThan(layout.rect.width * 0.99));
      expect(layout.squeeze, lessThan(1));
      word.dispose();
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
      // So is the next bubble's inside, away from the text (bubbles that
      // touch): the translation never grows into it.
      const beside = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: Rect.fromLTWH(0.35, 0.0, 0.25, 0.25),
      );
      final own = layoutCleanText([bubble], [beside], image).single.$2;
      expect(own.rect, narrow.rect);
      // And it survives the cache.
      expect(BubbleStyle.fromJson(inside.toJson())!.inside, inside.inside);
    });

    test('in a large box the translation stays where the original was', () {
      // A name in the top left of a big panel.
      const bubble = TextBubble(
        text: 'Penerjemah',
        rect: Rect.fromLTWH(0.1, 0.1, 0.2, 0.02),
        vertical: false,
        letterSize: 0.015,
      );
      const panel = Rect.fromLTWH(0.05, 0.05, 0.9, 0.5);
      const style = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFF303030,
        erased: true,
        inside: panel,
      );
      final layout = layoutCleanText([bubble], [style], image).single.$2;
      final original = const Rect.fromLTWH(40, 60, 80, 12);
      // Not moved to the panel's middle (180, 180).
      expect((layout.rect.center.dy - original.center.dy).abs(), lessThan(12));
      // One word: as wide as it needs, not the panel's width.
      expect((layout.rect.center.dx - original.center.dx).abs(), lessThan(40));
      expect(layout.rect.width, lessThan(panel.width * 400 / 2));
      expect(layout.rect.height, lessThan(panel.height * 600 / 3));
      expect(layout.rect.overlaps(original), isTrue);
      // Measured only by how far its colour reaches: the same.
      final reached = layoutCleanText(
        [bubble.copyWith(area: panel)],
        [flat],
        image,
      ).single.$2;
      expect((reached.rect.center.dy - original.center.dy).abs(), lessThan(12));
      expect((reached.rect.center.dx - original.center.dx).abs(), lessThan(40));
      expect(reached.rect.overlaps(original), isTrue);
    });

    test('a longer translation grows inside its box, never out of it', () {
      // At the box's right edge; the translation is three times as long.
      const bubble = TextBubble(
        text: 'Pemeriksa ejaan dan tata bahasa',
        rect: Rect.fromLTWH(0.6, 0.3, 0.15, 0.02),
        vertical: false,
        letterSize: 0.015,
      );
      const box = Rect.fromLTWH(0.4, 0.25, 0.37, 0.15);
      const style = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: box,
      );
      final layout = layoutCleanText([bubble], [style], image).single.$2;
      final room = Rect.fromLTWH(160, 150, 148, 90).inflate(1);
      expect(room.contains(layout.rect.topLeft), isTrue);
      expect(room.contains(layout.rect.bottomRight), isTrue);
    });

    test('in a round bubble the lettering stays off the curve', () {
      // Lens-shaped text: its box is wider than the box that fits inside
      // the oval, so its corners lie past the outline.
      const bubble = TextBubble(
        text: 'But his abilities and all of his life force are gone.',
        rect: Rect.fromLTWH(0.15, 0.5, 0.6, 0.05),
        vertical: false,
        letterSize: 0.01,
      );
      const inside = Rect.fromLTWH(0.2, 0.49, 0.5, 0.07);
      const style = BubbleStyle(
        flat: true,
        ink: 0xFF101010,
        rim: 0xFF808080,
        paper: 0xFFFFFFFF,
        erased: true,
        inside: inside,
      );
      final layout = layoutCleanText([bubble], [style], image).single.$2;
      final room = const Rect.fromLTWH(80, 294, 200, 42).inflate(1);
      expect(room.contains(layout.rect.topLeft), isTrue);
      expect(room.contains(layout.rect.bottomRight), isTrue);
    });

    test('Japanese and Chinese may break between any two letters', () {
      // No spaces: the sentence is not one unbreakable word.
      const bubble = TextBubble(
        text: 'これはとても長い日本語の文章です',
        rect: Rect.fromLTWH(0.4, 0.3, 0.15, 0.2),
        vertical: false,
        area: Rect.fromLTWH(0.38, 0.28, 0.19, 0.24),
        letterSize: 0.03,
      );
      final layout = layoutCleanText([bubble], [flat], image).single.$2;
      expect(layout.fontSize, greaterThan(12));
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

    group('a brushed title over a splash of colour', () {
      // Demonic Emperor ch.938: black brush capitals on two lines over a red
      // splash on white paper, the page 800 × 7904 shown 400 wide.
      const page = Rect.fromLTWH(0, 0, 400, 3952);
      setUpAll(() async {
        // Measured with the brush's own letters, as on the device.
        final loader = FontLoader(brushFontFamily)
          ..addFont(
            rootBundle.load(
              'assets/fonts/permanent-marker/PermanentMarker-Regular.ttf',
            ),
          );
        await loader.load();
      });
      TextBubble title(String text) => TextBubble(
        text: text,
        rect: const Rect.fromLTWH(0.119, 0.0975, 0.749, 0.0468),
        vertical: false,
        letters: const [
          Rect.fromLTWH(0.124, 0.0991, 0.685, 0.0252),
          Rect.fromLTWH(0.155, 0.1242, 0.711, 0.0200),
        ],
        letterSize: 0.0177,
        // Condensed: a letter 0.61 as wide as it is tall.
        letterWidth: 0.1074,
        caps: true,
      );
      const splash = BubbleStyle(
        flat: false,
        ink: 0xFF050202,
        rim: 0xFF747474,
        paper: 0xFFFFFFFF,
        erased: true,
        weight: 0.27,
        onTone: true,
        rough: true,
      );

      test('is lettered with the brush in its ink, with no outline', () {
        final layout = layoutCleanText(
          [title('DEMONIC EMPEROR')],
          [splash],
          page,
        ).single.$2;
        expect(layout.brush, isTrue);
        expect(layout.ink, const Color(0xFF050202));
        expect(layout.outline, isNull);
        expect(layout.shadow, isFalse);
        // As heavy as the brush: its strokes were 0.27 of a letter. The
        // brush is heavy already: more stroke would close its insides.
        expect(layout.bold, greaterThan(0));
        expect(layout.bold, lessThanOrEqualTo(0.04 * 0.754 + 1e-9));
      });

      test('keeps the original\'s size and its two lines', () {
        final bubble = title('DEMONIC EMPEROR');
        final layout = layoutCleanText([bubble], [splash], page).single.$2;
        final textRect = Rect.fromLTWH(
          0.119 * 400,
          0.0975 * 3952,
          0.749 * 400,
          0.0468 * 3952,
        );
        // Over the original, as large as text over art is lettered: letters
        // 0.0177 × 3952 = 70 px tall, a capital 0.754 of the font size, and
        // as condensed.
        expect(layout.rect.overlaps(textRect), isTrue);
        expect(layout.fontSize, closeTo(70 * 0.8 / 0.754, 1));
        expect(layout.squeeze, closeTo(0.72, 0.02));
        final painter = painting.TextPainter(
          text: painting.TextSpan(
            text: layout.text,
            style: painting.TextStyle(
              fontFamily: brushFontFamily,
              fontSize: layout.fontSize,
              height: 1.12,
              letterSpacing: layout.fontSize * layout.bold / 2,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: layout.rect.width / layout.squeeze);
        expect(painter.computeLineMetrics(), hasLength(2));
        painter.dispose();
      });

      test('letters the brush has none of keep Comic Neue', () {
        final layout = layoutCleanText(
          [title('HOÀNG ĐẾ QUỶ')],
          [splash],
          page,
        ).single.$2;
        expect(layout.brush, isFalse);
        expect(layout.outline, isNull);
      });

      test('clean letters on a patch are not brushed', () {
        const clean = BubbleStyle(
          flat: false,
          ink: 0xFF050202,
          rim: 0xFF747474,
          paper: 0xFFFFFFFF,
          erased: true,
          onTone: true,
        );
        final layout = layoutCleanText(
          [title('DEMONIC EMPEROR')],
          [clean],
          page,
        ).single.$2;
        expect(layout.brush, isFalse);
        expect(layout.outline, isNull);
      });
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

    test('a long translation of a tiny credit over art fits, clear of the '
        'text below', () {
      // Korean credits by a title: three short lines, translated into a
      // far longer phrase. The next text sits just under it.
      const credit = TextBubble(
        text:
            'Ilustrasi oleh ITEAM | Diadaptasi oleh Lee Dong-wook | '
            'Cerita Asli oleh Park Sae-nal',
        rect: Rect.fromLTWH(0.35, 0.40, 0.056, 0.045),
        vertical: false,
        letterSize: 0.006,
        caps: true,
      );
      const below = TextBubble(
        text: 'DUKUNG MANGAKA DENGAN MEMBELI VERSI RESMI',
        rect: Rect.fromLTWH(0.05, 0.47, 0.33, 0.04),
        vertical: false,
        letterSize: 0.012,
        caps: true,
      );
      final layouts = layoutCleanText([credit, below], [art, art], image);
      final layout = layouts.firstWhere((l) => l.$1 == 0).$2;
      final painter = painting.TextPainter(
        text: painting.TextSpan(
          text: layout.text,
          style: painting.TextStyle(
            fontFamily: cleanFontFamily,
            fontWeight: FontWeight.w700,
            height: 1.12,
            fontSize: layout.fontSize,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: layout.rect.width);
      // Every line fits its place: nothing spills out.
      expect(painter.height, lessThanOrEqualTo(layout.rect.height + 0.5));
      expect(painter.width, lessThanOrEqualTo(layout.rect.width + 0.5));
      painter.dispose();
      final belowRect = Rect.fromLTWH(0.05 * 400, 0.47 * 600, 0.33 * 400, 24);
      expect(layout.rect.overlaps(belowRect), isFalse);
    });
  });
}
