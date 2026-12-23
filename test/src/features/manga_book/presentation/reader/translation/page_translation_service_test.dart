import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_clean.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_overlay.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_service.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_text.dart';
import 'package:kuchie/src/utils/page_cache_names.dart';
import 'package:material_ui/material_ui.dart';

class _FakeChannel extends PageTranslationChannel {
  // No page files here: bubbles are taken as the reader gives them.
  @override
  Future<Uint8List> readFile(String path) async =>
      throw const FileSystemException('no page files in tests');

  _FakeChannel(this.pages);

  /// What each file reads as.
  final Map<String, RecognizedPage> pages;
  final recognized = <String>[];
  final translated = <(String?, String, List<String>)>[];
  Object? translateError;

  /// Thrown by the next call only.
  Object? translateErrorOnce;

  /// Like a translator that runs a page's paragraphs into one.
  bool mergesParagraphs = false;

  /// iOS 16 and 17 read text but have no Apple Translation.
  bool appleTranslation = true;

  /// The device's own reading: 'none' where it has none.
  String ocr = 'documents';

  @override
  Future<PageTranslationCapabilities> capabilities() async =>
      PageTranslationCapabilities(ocr: ocr, translate: appleTranslation);

  @override
  Future<RecognizedPage> recognizeFile(String path, {String? language}) async {
    recognized.add(path);
    return pages[path]!;
  }

  @override
  Future<List<String>> translate(
    List<String> texts, {
    required String? source,
    required String target,
  }) async {
    translated.add((source, target, texts));
    if (translateErrorOnce case final error?) {
      translateErrorOnce = null;
      throw error;
    }
    if (translateError case final error?) throw error;
    // Line by line, like a real translator keeps paragraphs.
    return [
      for (final text in texts)
        mergesParagraphs
            ? '$target:${text.replaceAll('\n', ' ')}'
            : text
                  .split('\n')
                  .map((l) => l.isEmpty ? l : '$target:$l')
                  .join('\n'),
    ];
  }
}

RecognizedPage _page(List<TextBlock> blocks, {String? language}) =>
    RecognizedPage(
      blocks: blocks,
      language: language,
      paragraphs: true,
      size: const Size(700, 1000),
    );

final _japanese = _page(const [
  TextBlock('なんでここにいるの？', Rect.fromLTWH(0.67, 0.13, 0.18, 0.15)),
  TextBlock('お前を待っていたんだ', Rect.fromLTWH(0.17, 0.5, 0.18, 0.14)),
], language: 'ja');

final _english = _page(const [
  TextBlock('What are you doing here?', Rect.fromLTWH(0.3, 0.1, 0.4, 0.1)),
], language: 'en');

/// An Indonesian page that the reader took for Malay.
final _indonesianAsMalay = _page(const [
  TextBlock(
    'GAWAT! Kita harus pergi sekarang',
    Rect.fromLTWH(0.3, 0.1, 0.4, 0.1),
  ),
], language: 'ms');

final _unclear = _page(const [
  TextBlock('Ahh', Rect.fromLTWH(0.3, 0.1, 0.2, 0.05)),
]);

PageTranslationRequest _request(
  String path, {
  String target = 'en',
  String? series,
  AiTranslateConfig? ai,
}) => PageTranslationRequest(
  key: 'https://example.test/$path',
  filePath: path,
  target: target,
  seriesLanguage: series,
  ai: ai,
);

const _ai = AiTranslateConfig(
  provider: AiProvider.custom,
  baseUrl: 'https://ai.example.test/v1',
  model: 'some-model',
  apiKey: 'test-key',
);

/// The reader's spinner, whichever library draws it.
final _spinner = find.byWidgetPredicate(
  (widget) => widget.runtimeType.toString() == 'CircularProgressIndicator',
);

void main() {
  test('readings on the device run one at a time', () async {
    final queue = OneAtATime(wait: const Duration(milliseconds: 50));
    final log = <String>[];
    final first = Completer<void>();
    final a = queue.run(() async {
      log.add('a starts');
      await first.future;
      log.add('a ends');
    });
    final b = queue.run(() async => log.add('b starts'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(log, ['a starts']);
    first.complete();
    await Future.wait([a, b]);
    expect(log, ['a starts', 'a ends', 'b starts']);
    // One that never ends holds the next back only for the wait.
    unawaited(queue.run(() => Completer<void>().future));
    expect(await queue.run(() async => 'c'), 'c');
  });

  test('a try again joins the work still running for its page', () async {
    final running = <String, Future<int>>{};
    var started = 0;
    final answer = Completer<int>();
    Future<int> start() {
      started++;
      return answer.future;
    }

    // The first try gave up waiting; its reading goes on natively.
    final first = joinRunning(running, 'page 7', start);
    final again = joinRunning(running, 'page 7', start);
    answer.complete(42);
    expect(await again, 42);
    expect(await first, 42);
    expect(started, 1);
    // Done: the next reading of that page starts anew.
    expect(running, isEmpty);
    final next = joinRunning(running, 'page 7', () async => 7);
    expect(running, hasLength(1));
    expect(await next, 7);
  });

  late _FakeChannel channel;
  late PageTranslationService service;

  setUp(() {
    channel = _FakeChannel({
      'ja': _japanese,
      'ja2': _japanese,
      'en': _english,
      'unclear': _unclear,
      'malay': _indonesianAsMalay,
    });
    service = PageTranslationService(
      channel: channel,
      cacheDirectory: () async => null,
      retryDelay: Duration.zero,
      offScreenWait: Duration.zero,
    );
  });

  test('translates a page in another language, in one batch', () async {
    final result = await service.translate(_request('ja'));
    expect(channel.translated, hasLength(1));
    final (source, target, texts) = channel.translated.single;
    expect((source, target), ('ja', 'en'));
    // The whole page in one text, a paragraph per bubble: read in context.
    expect(texts, ['なんでここにいるの？\n\nお前を待っていたんだ']);
    expect(result!.size, const Size(700, 1000));
    expect(result.bubbles.map((b) => b.text), [
      'en:なんでここにいるの？',
      'en:お前を待っていたんだ',
    ]);
    // A bubble of several short columns is about square: drawn as is.
    expect(result.bubbles.first.vertical, isFalse);
  });

  test('a page that does not come back a paragraph per bubble is translated '
      'bubble by bubble', () async {
    channel.mergesParagraphs = true;
    final result = await service.translate(_request('ja'));
    expect(channel.translated, hasLength(2));
    expect(channel.translated.last.$3, ['なんでここにいるの？', 'お前を待っていたんだ']);
    expect(result!.bubbles.map((b) => b.text), [
      'en:なんでここにいるの？',
      'en:お前を待っていたんだ',
    ]);
  });

  test('leaves a page already in the target language', () async {
    final result = await service.translate(_request('en'));
    expect(result!.bubbles, isEmpty);
    expect(channel.translated, isEmpty);
  });

  test('unclear text goes by the series language', () async {
    final same = await service.translate(_request('unclear', series: 'en'));
    expect(same!.bubbles, isEmpty);
    expect(channel.translated, isEmpty);

    final other = await service.translate(
      _request('unclear', target: 'id', series: 'en'),
    );
    expect(other!.bubbles.single.text, 'id:Ahh');
    expect(channel.translated.single.$1, 'en');
  });

  test(
    'an Indonesian page read as Malay stays as drawn for Indonesian',
    () async {
      final same = await service.translate(_request('malay', target: 'id'));
      expect(same!.bubbles, isEmpty);
      expect(channel.translated, isEmpty);

      // To another language it goes out as the series' Indonesian.
      final other = await service.translate(
        _request('malay', target: 'en', series: 'id'),
      );
      expect(other!.bubbles.single.text, 'en:GAWAT! Kita harus pergi sekarang');
      expect(channel.translated.single.$1, 'id');
    },
  );

  test('a page is read once; the next visit comes from memory', () async {
    await service.translate(_request('ja'));
    final again = service.translate(_request('ja'));
    expect(service.cached('https://example.test/ja', 'en'), isNotNull);
    await again;
    expect(channel.recognized, ['ja']);
    // Another target language is another translation.
    await service.translate(_request('ja', target: 'id'));
    expect(channel.recognized, ['ja', 'ja']);
  });

  test('the waiting page nearest the screen goes first', () async {
    channel.pages['far'] = _japanese;
    final first = service.translate(_request('ja'));
    final far = service.translate(_request('far')..distance = () => 900);
    final shown = service.translate(_request('ja2')..distance = () => 0);
    await Future.wait([first, far, shown]);
    expect(channel.recognized, ['ja', 'ja2', 'far']);
    expect(nearestPage([3.0, 1.0, 1.0, 2.0], (d) => d), 1.0);
  });

  test('a page off the screen waits a moment for the page shown', () async {
    // A chapter opened in the middle: the page above is ready first.
    final waiting = PageTranslationService(
      channel: channel,
      cacheDirectory: () async => null,
      retryDelay: Duration.zero,
      offScreenWait: const Duration(milliseconds: 300),
    );
    final above = waiting.translate(_request('ja')..distance = () => 400);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(channel.recognized, isEmpty);
    final shown = waiting.translate(_request('ja2')..distance = () => -0.9);
    await Future.wait([above, shown]);
    expect(channel.recognized, ['ja2', 'ja']);
  });

  test('of two pages on the screen, the one filling more goes first', () {
    const screen = Rect.fromLTWH(0, 0, 400, 800);
    // The page being read, and the one before it peeking in at the top.
    final read = screenDistance(screen, const Rect.fromLTWH(0, 20, 400, 900));
    final peeking = screenDistance(
      screen,
      const Rect.fromLTWH(0, -880, 400, 900),
    );
    final below = screenDistance(
      screen,
      const Rect.fromLTWH(0, 1000, 400, 900),
    );
    final touching = screenDistance(
      screen,
      const Rect.fromLTWH(0, 800, 400, 900),
    );
    expect(read, closeTo(-780 / 800, 1e-9));
    expect(peeking, closeTo(-20 / 800, 1e-9));
    expect(below, 200);
    expect(touching, 0);
    expect(nearestPage([peeking, read, touching, below], (d) => d), read);
  });

  test('a page scrolled away before its turn is skipped', () async {
    final first = service.translate(_request('ja'));
    final skipped = _request('ja2');
    final second = service.translate(skipped);
    skipped.cancelled = true;
    expect(await first, isNotNull);
    expect(await second, isNull);
    expect(channel.recognized, ['ja']);
  });

  test('a failed language pair is not asked again until reset', () async {
    channel.translateError = Exception('download declined');
    await expectLater(service.translate(_request('ja')), throwsException);
    await expectLater(
      service.translate(_request('ja2')),
      throwsA(isA<PageTranslationException>()),
    );
    expect(channel.translated, hasLength(1));

    channel.translateError = null;
    service.resetFailures();
    final result = await service.translate(_request('ja2'));
    expect(result!.bubbles, hasLength(2));
  });

  test('a page that could not reach the translator may ask again', () async {
    channel.translateError = PlatformException(code: 'translate_retry');
    await expectLater(
      service.translate(_request('ja')),
      throwsA(isA<PlatformException>()),
    );
    // Asked once more, then gave up for now.
    expect(channel.translated, hasLength(2));

    channel.translateError = null;
    final result = await service.translate(_request('ja2'));
    expect(result!.bubbles, hasLength(2));
    expect(channel.translated, hasLength(3));
  });

  test('a page on screen recovers when the translator comes back', () async {
    channel.translateErrorOnce = PlatformException(code: 'translate_retry');
    final result = await service.translate(_request('ja'));
    expect(result!.bubbles, hasLength(2));
    expect(channel.translated, hasLength(2));
  });

  group('AI Translate', () {
    late List<Map<String, dynamic>> asked;
    late PageTranslationService aiService;

    setUp(() {
      asked = [];
      aiService = PageTranslationService(
        channel: channel,
        cacheDirectory: () async => null,
        retryDelay: Duration.zero,
        ai: AiTranslator(
          client: MockClient((request) async {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final page =
                jsonDecode((body['messages'] as List).last['content'] as String)
                    as Map<String, dynamic>;
            asked.add(page);
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {
                      'content': jsonEncode([
                        for (final item in page['items'] as List) 'ai:$item',
                      ]),
                    },
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
      );
    });

    test(
      'translates where Apple Translation is missing, item by item',
      () async {
        channel.appleTranslation = false;
        final result = await aiService.translate(_request('ja', ai: _ai));
        expect(channel.translated, isEmpty);
        expect(asked.single['items'], ['なんでここにいるの？', 'お前を待っていたんだ']);
        expect(result!.bubbles.map((b) => b.text), [
          'ai:なんでここにいるの？',
          'ai:お前を待っていたんだ',
        ]);
        // Without AI, that device translates nothing.
        expect(await aiService.translate(_request('ja2')), isNull);
      },
    );

    test('is kept apart from Apple Translation in the cache', () async {
      await aiService.translate(_request('ja', ai: _ai));
      expect(
        aiService.cached(
          'https://example.test/ja',
          'en',
          engineTag: _ai.cacheTag,
        ),
        isNotNull,
      );
      expect(aiService.cached('https://example.test/ja', 'en'), isNull);
    });

    test('the page before is sent along as context', () async {
      await aiService.translate(_request('ja', ai: _ai));
      await aiService.translate(_request('ja2', ai: _ai));
      expect(asked.first.containsKey('previous_page'), isFalse);
      expect(asked.last['previous_page'], ['なんでここにいるの？', 'お前を待っていたんだ']);
    });

    test('a page already in the target language never goes out', () async {
      await aiService.translate(_request('en', ai: _ai));
      expect(asked, isEmpty);
    });
  });

  group('Google Cloud', () {
    late List<Uri> calls;
    late List<String> sources;
    late List<Map<String, dynamic>> aiAsked;
    late List<img.Image> sent;
    late List<String> pageTexts;
    late String pageLocale;
    late PageTranslationService googleService;
    late String pagePath;
    // Vision reads going on at once, and the most there were.
    var reading = 0, mostReading = 0;
    const google = GoogleCloudConfig(apiKey: 'test-key');

    setUp(() async {
      calls = [];
      sources = [];
      sent = [];
      reading = 0;
      mostReading = 0;
      pageTexts = ['一緒に学校に行こう!', '待って!'];
      pageLocale = 'ja';
      final directory = await Directory.systemTemp.createTemp('gcloud');
      addTearDown(() => directory.delete(recursive: true));
      pagePath = '${directory.path}/page.png';
      // A dark page with two white speech bubbles around the two lines.
      final picture = img.Image(width: 200, height: 300)
        ..clear(img.ColorRgb8(20, 20, 20));
      img.fillRect(
        picture,
        x1: 10,
        y1: 20,
        x2: 190,
        y2: 70,
        color: img.ColorRgb8(255, 255, 255),
      );
      img.fillRect(
        picture,
        x1: 10,
        y1: 190,
        x2: 190,
        y2: 240,
        color: img.ColorRgb8(255, 255, 255),
      );
      await File(pagePath).writeAsBytes(img.encodePng(picture));
      aiAsked = [];
      googleService = PageTranslationService(
        channel: channel,
        cacheDirectory: () async => null,
        retryDelay: Duration.zero,
        ai: AiTranslator(
          client: MockClient((request) async {
            calls.add(request.url);
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final page =
                jsonDecode((body['messages'] as List).last['content'] as String)
                    as Map<String, dynamic>;
            aiAsked.add(page);
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {
                      'content': jsonEncode([
                        for (final item in page['items'] as List) 'ai:$item',
                      ]),
                    },
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
        google: GoogleCloudTranslator(
          client: MockClient((request) async {
            calls.add(request.url);
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final Object answer;
            if (request.url.host.startsWith('vision')) {
              mostReading = math.max(mostReading, ++reading);
              await Future<void>.delayed(const Duration(milliseconds: 20));
              reading--;
              for (final r in body['requests'] as List) {
                final content = ((r as Map)['image'] as Map)['content'];
                sent.add(img.decodeJpg(base64Decode(content as String))!);
              }
              Map<String, Object?> paragraph(String text, int top) => {
                'boundingBox': {
                  'vertices': [
                    {'x': 20, 'y': top},
                    {'x': 180, 'y': top},
                    {'x': 180, 'y': top + 30},
                    {'x': 20, 'y': top + 30},
                  ],
                },
                'words': [
                  {
                    'symbols': [
                      {'text': text},
                    ],
                  },
                ],
              };
              answer = {
                'responses': [
                  for (final _ in body['requests'] as List)
                    {
                      'textAnnotations': [
                        {'locale': pageLocale},
                      ],
                      'fullTextAnnotation': {
                        'pages': [
                          {
                            'width': 200,
                            'height': 300,
                            'blocks': [
                              {
                                'paragraphs': [
                                  paragraph(pageTexts[0], 30),
                                  paragraph(pageTexts[1], 200),
                                ],
                              },
                            ],
                          },
                        ],
                      },
                    },
                ],
              };
            } else {
              sources.add(
                '${body['source']}: ${(body['q'] as List).join(' | ')}',
              );
              answer = {
                'data': {
                  'translations': [
                    for (final q in body['q'] as List)
                      {'translatedText': '${body['target']}:$q'},
                  ],
                },
              };
            }
            return http.Response(
              jsonEncode(answer),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
      );
    });

    PageTranslationRequest request({
      String target = 'id',
      AiTranslateConfig? ai,
    }) => PageTranslationRequest(
      key: 'https://example.test/cloud',
      filePath: pagePath,
      target: target,
      seriesLanguage: null,
      google: google,
      ai: ai,
    );

    test('pages are read a few at a time; a page asked twice, once', () async {
      PageTranslationRequest page(int n) => PageTranslationRequest(
        key: 'https://example.test/cloud$n',
        filePath: pagePath,
        target: 'id',
        seriesLanguage: null,
        google: google,
      );
      final gone = page(0);
      final asked = [
        googleService.translate(gone),
        googleService.translate(page(0)),
        for (var n = 1; n < 6; n++) googleService.translate(page(n)),
      ];
      // Scrolled away from by one view, still on screen in another.
      gone.cancelled = true;
      final results = await Future.wait(asked);
      expect(results, everyElement(isNotNull));
      expect(identical(results[0], results[1]), isTrue);
      expect(calls.where((u) => u.host.startsWith('vision')), hasLength(6));
      expect(mostReading, 3);
    });

    test('a page everyone scrolled away from is not read', () async {
      PageTranslationRequest page() => PageTranslationRequest(
        key: 'https://example.test/cloud-gone',
        filePath: pagePath,
        target: 'id',
        seriesLanguage: null,
        google: google,
      )..cancelled = true;
      expect(
        await Future.wait([
          googleService.translate(page()),
          googleService.translate(page()),
        ]),
        [null, null],
      );
      expect(calls, isEmpty);
    });

    test('reads and translates where the device can do neither', () async {
      channel
        ..ocr = 'none'
        ..appleTranslation = false;
      final result = await googleService.translate(request());
      // Nothing read on the device.
      expect(channel.recognized, isEmpty);
      expect(channel.translated, isEmpty);
      expect(calls.map((u) => u.host), [
        'vision.googleapis.com',
        'translation.googleapis.com',
      ]);
      expect(result!.size, const Size(200, 300));
      expect(result.bubbles.map((b) => b.text), ['id:一緒に学校に行こう!', 'id:待って!']);
      expect(result.bubbles.first.rect.top, closeTo(0.1, 0.001));
      // The page's own pixels show each bubble and its colour.
      expect(result.bubbles.first.fill, 0xFFFFFFFF);
      expect(result.bubbles.first.area, isNotNull);
      // The page's language, not a guess per bubble.
      expect(sources, ['ja: 一緒に学校に行こう! | 待って!']);
    });

    test('a 2 GB device sends a large page scaled down', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const memory = MethodChannel('kuchie/apple_liquid_glass');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            memory,
            (call) async =>
                call.method == 'physicalMemory' ? 2 * 1000 * 1000 * 1000 : null,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(memory, null),
      );
      final big = img.Image(width: 1800, height: 6000)
        ..clear(img.ColorRgb8(255, 255, 255));
      await File(pagePath).writeAsBytes(img.encodePng(big));
      channel.ocr = 'none';
      expect(await googleService.pixelBudget, 8 * 1000 * 1000);
      await googleService.translate(request());
      expect(sent, isNotEmpty);
      // Slices of a strip scaled to the budget: 1800 × 6000 is 10.8 MP.
      expect(sent.first.width, lessThan(1800));
      expect(sent.first.width * 6000 * sent.first.width / 1800, lessThan(8e6));
    });

    test(
      'Vision reads and AI Translate translates when both are set',
      () async {
        channel.ocr = 'none';
        final result = await googleService.translate(request(ai: _ai));
        expect(calls.map((u) => u.host), [
          'vision.googleapis.com',
          'ai.example.test',
        ]);
        expect(aiAsked.single['items'], ['一緒に学校に行こう!', '待って!']);
        expect(result!.bubbles.map((b) => b.text), [
          'ai:一緒に学校に行こう!',
          'ai:待って!',
        ]);
        // Kept apart from Google's own translations.
        expect(
          googleService.cached(
            'https://example.test/cloud',
            'id',
            engineTag: google.cacheTag,
          ),
          isNull,
        );
        expect(
          googleService.cached(
            'https://example.test/cloud',
            'id',
            engineTag: PageTranslationRequest.tagFor(google: google, ai: _ai),
          ),
          isNotNull,
        );
      },
    );

    test('a line in another script is left for Google to detect', () async {
      channel.ocr = 'none';
      const english =
          'Wait for me at the gate. I will be there soon, I promise.';
      pageTexts = [english, 'ちょっと待って'];
      pageLocale = 'en';
      await googleService.translate(request());
      expect(sources, ['en: $english', 'null: ちょっと待って']);
    });

    test('a sound effect in another script is left as drawn', () async {
      channel.ocr = 'none';
      pageTexts = ['Wait for me at the gate.', 'ギョッ'];
      pageLocale = 'en';
      final result = await googleService.translate(request());
      expect(sources, ['en: Wait for me at the gate.']);
      expect(result!.bubbles.map((b) => b.text), [
        'id:Wait for me at the gate.',
      ]);
    });

    test('is kept apart from the other translators in the cache', () async {
      await googleService.translate(request());
      expect(
        googleService.cached(
          'https://example.test/cloud',
          'id',
          engineTag: google.cacheTag,
        ),
        isNotNull,
      );
      expect(googleService.cached('https://example.test/cloud', 'id'), isNull);
      // A second visit costs nothing.
      await googleService.translate(request());
      expect(calls, hasLength(2));
    });

    test('a page already in the target language is not translated', () async {
      await googleService.translate(request(target: 'ja'));
      expect(calls.map((u) => u.host), ['vision.googleapis.com']);
    });
  });

  test('results are kept on disk for later visits', () async {
    final directory = await Directory.systemTemp.createTemp('page_tr_');
    addTearDown(() => directory.delete(recursive: true));
    final first = PageTranslationService(
      channel: channel,
      cacheDirectory: () async => directory,
    );
    await first.translate(_request('ja'));
    // Let the write finish.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final later = PageTranslationService(
      channel: channel,
      cacheDirectory: () async => directory,
    );
    final result = await later.translate(_request('ja'));
    expect(result!.bubbles.first.text, 'en:なんでここにいるの？');
    expect(channel.recognized, ['ja']);
  });

  group("Apple's reader", () {
    Map<String, Object?> block(String text, double y, double h, [int? slice]) =>
        {'text': text, 'x': 0.2, 'y': y, 'w': 0.6, 'h': h, 'slice': ?slice};

    test('a bubble cut by a slice seam is lettered once', () {
      final page = recognizedPageOf({
        'language': 'en',
        'paragraphs': true,
        'width': 800,
        'height': 8000,
        'blocks': [
          block('WE ALWAYS THOUGHT', 0.10, 0.02, 0),
          {
            ...block('THAT IF THE TWO OF US', 0.30, 0.01, 0),
            'g': [
              [0.2, 0.30, 0.6, 0.01],
            ],
          },
          {
            ...block(
              'THAT IF THE TWO OF US CONTROLLED THE WHOLE GAME',
              0.30,
              0.03,
              1,
            ),
            'g': [
              [0.2, 0.30, 0.6, 0.01],
              [0.2, 0.31, 0.6, 0.02],
            ],
          },
          block('NOTHING COULD STOP US', 0.50, 0.02, 1),
        ],
      });
      expect(page.blocks.map((b) => b.text), [
        'WE ALWAYS THOUGHT',
        'THAT IF THE TWO OF US CONTROLLED THE WHOLE GAME',
        'NOTHING COULD STOP US',
      ]);
      // The bubble's line both slices read is erased once.
      expect(page.blocks[1].letters, hasLength(2));
    });

    test("the words' boxes reach the bubble clean translation erases", () {
      final page = recognizedPageOf({
        'paragraphs': true,
        'width': 800,
        'height': 1000,
        'blocks': [
          {
            'text': 'KOMIK INI\nDITERJEMAHKAN',
            'x': 0.1,
            'y': 0.1,
            'w': 0.6,
            'h': 0.2,
            'g': [
              [0.1, 0.1, 0.25, 0.08],
              [0.4, 0.1, 0.2, 0.08],
              [0.1, 0.2, 0.6, 0.1],
              'not a box',
            ],
          },
        ],
      });
      const words = [
        Rect.fromLTWH(0.1, 0.1, 0.25, 0.08),
        Rect.fromLTWH(0.4, 0.1, 0.2, 0.08),
        Rect.fromLTWH(0.1, 0.2, 0.6, 0.1),
      ];
      expect(page.blocks.single.letters, words);
      // The middle word's height: what clean translation measures by.
      expect(page.blocks.single.letterSize, closeTo(0.08, 1e-9));
      final bubble = groupBubbles(
        page.blocks,
        aspect: 0.8,
        paragraphs: true,
      ).single;
      expect(bubble.letters, words);
    });

    test('letter size from word boxes, across columns too', () {
      expect(wordLetterSize(const [], aspect: 0.5), isNull);
      // Rows: the words' height.
      expect(
        wordLetterSize(const [
          Rect.fromLTWH(0, 0, 0.3, 0.02),
          Rect.fromLTWH(0, 0, 0.1, 0.03),
          Rect.fromLTWH(0, 0, 0.5, 0.02),
        ], aspect: 0.5),
        0.02,
      );
      // Columns on a page twice as tall as wide: a word 0.1 of the width
      // is 0.05 of the height.
      expect(
        wordLetterSize(const [
          Rect.fromLTWH(0, 0, 0.1, 0.3),
          Rect.fromLTWH(0, 0, 0.1, 0.4),
        ], aspect: 0.5),
        closeTo(0.05, 1e-9),
      );
    });

    test('a block without word boxes is erased by its own box', () {
      final page = recognizedPageOf({
        'paragraphs': true,
        'blocks': [block('HELLO THERE', 0.1, 0.05)],
      });
      expect(page.blocks.single.letters, isEmpty);
      expect(page.blocks.single.letterSize, isNull);
      final bubble = groupBubbles(
        page.blocks,
        aspect: 0.8,
        paragraphs: true,
      ).single;
      expect(bubble.letters, [page.blocks.single.rect]);
    });

    test('a page read whole, or without slices, keeps every block', () {
      for (final slice in [null, 0]) {
        final page = recognizedPageOf({
          'blocks': [
            block('HELLO THERE MY FRIEND', 0.1, 0.05, slice),
            block('HELLO THERE MY FRIEND', 0.12, 0.05, slice),
          ],
        });
        expect(page.blocks, hasLength(2));
      }
    });
  });

  test('a page whose address moves is found again under its name', () async {
    // Local mode downloads an online chapter into a new temporary folder on
    // each visit; page 0 is still page 0.
    final name = localPageCacheName('series', 'chapter-1', 0);
    pageCacheNames['file:///tmp/kuchie-reader-a/00000.image'] = name;
    pageCacheNames['file:///tmp/kuchie-reader-b/00000.image'] = name;
    addTearDown(pageCacheNames.clear);
    PageTranslationRequest visit(String folder) => PageTranslationRequest(
      key: 'file:///tmp/$folder/00000.image',
      filePath: 'ja',
      target: 'en',
      seriesLanguage: null,
    );
    await service.translate(visit('kuchie-reader-a'));
    final again = await service.translate(visit('kuchie-reader-b'));
    expect(again!.bubbles.first.text, 'en:なんでここにいるの？');
    expect(channel.recognized, ['ja']);
    expect(
      service.cacheKeyOf(visit('kuchie-reader-a')),
      service.cacheKeyOf(visit('kuchie-reader-b')),
    );
    // Another page of the chapter keeps its own result.
    pageCacheNames['file:///tmp/kuchie-reader-b/00001.image'] =
        localPageCacheName('series', 'chapter-1', 1);
    expect(
      service.cached('file:///tmp/kuchie-reader-b/00001.image', 'en'),
      isNull,
    );
  });

  test('a spread shows its originals together and goes back together', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final pages = container.read(pageTranslationOriginalPagesProvider.notifier);
    Set<String> state() => container.read(pageTranslationOriginalPagesProvider);
    container.listen(pageTranslationOriginalPagesProvider, (_, _) {});

    pages.toggle(['a']);
    expect(state(), {'a'});
    // Half of the spread already shows its original: show both.
    pages.toggle(['a', 'b']);
    expect(state(), {'a', 'b'});
    pages.toggle(['a', 'b']);
    expect(state(), isEmpty);
  });

  group('overlay', () {
    Widget overlay(ProviderContainer container, {bool active = true}) =>
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Center(
              child: SizedBox(
                width: 350,
                height: 600,
                child: PageTranslationOverlay(
                  imageUrl: 'https://example.test/ja',
                  filePath: 'ja',
                  fit: BoxFit.contain,
                  child: ColoredBox(key: Key('page'), color: Colors.grey),
                ),
              ),
            ),
          ),
        );

    ProviderContainer container({
      bool active = true,
      PageCleanService? cleaner,
    }) {
      final container = ProviderContainer(
        overrides: [
          pageTranslationServiceProvider.overrideWithValue(service),
          pageTranslationActiveProvider.overrideWithValue(active),
          pageTranslationTargetProvider.overrideWithValue('en'),
          pageTranslationSourceProvider.overrideWithValue(null),
          pageTranslationAiProvider.overrideWithValue(null),
          pageTranslationGoogleProvider.overrideWithValue(null),
          pageCleanActiveProvider.overrideWithValue(cleaner != null),
          if (cleaner != null) ...[
            pageCleanServiceProvider.overrideWithValue(cleaner),
            pageCleanModelProvider.overrideWith(_NoModel.new),
          ],
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    testWidgets('draws the translations over the page', (tester) async {
      final scope = container();
      await tester.pumpWidget(overlay(scope));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);
      expect(find.text('en:お前を待っていたんだ'), findsOneWidget);

      // The page is 700×1000 drawn at 350×500 in the middle of 350×600.
      final box = tester.getRect(
        find
            .ancestor(
              of: find.text('en:なんでここにいるの？'),
              matching: find.byType(Positioned),
            )
            .first,
      );
      final page = tester.getRect(find.byKey(const Key('page')));
      expect(box.top, greaterThan(page.top + 50));
      expect(box.center.dx, greaterThan(page.center.dx));

      // Show original hides them for the session.
      scope.read(pageTranslationShowOriginalProvider.notifier).toggle();
      await tester.pump();
      expect(find.text('en:なんでここにいるの？'), findsNothing);
    });

    testWidgets('clean translation waits for the cleaned page, no boxes', (
      tester,
    ) async {
      final cleaner = _SlowCleaner(service);
      await tester.pumpWidget(overlay(container(cleaner: cleaner)));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      // Translated, still cleaning: the page as it is, and the spinner.
      expect(cleaner.asked, isTrue);
      expect(find.text('en:なんでここにいるの？'), findsNothing);
      expect(_spinner, findsOneWidget);
      // The page could not be cleaned: the translation shows after all.
      cleaner.done.complete(null);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);
      expect(_spinner, findsNothing);
    });

    testWidgets('plain bubbles show first; text over art waits, unlabelled', (
      tester,
    ) async {
      const plain = BubbleStyle(
        flat: true,
        ink: 0xFF111111,
        rim: 0xFFFFFFFF,
        paper: 0xFFFFFFFF,
        erased: true,
      );
      final cleaner = _SlowCleaner(service)
        ..draft = CleanedPage(
          patches: const [],
          styles: [plain, plain.copyWithArt(erased: false)],
        );
      await tester.pumpWidget(overlay(container(cleaner: cleaner)));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);
      // Its art is still being redrawn: no label over the original.
      expect(find.text('en:お前を待っていたんだ'), findsNothing);
      expect(_spinner, findsOneWidget);

      cleaner.done.complete(
        CleanedPage(
          patches: const [],
          styles: [plain, plain.copyWithArt(erased: true)],
          basis: cleanBasis((await service.translate(_request('ja')))!.bubbles),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      // Lettered over the redrawn art, with an outline.
      expect(find.text('en:お前を待っていたんだ'), findsWidgets);
      expect(_spinner, findsNothing);
    });

    testWidgets('a failed page tries again, then offers a retry button', (
      tester,
    ) async {
      channel.translateError = Exception('translator not ready');
      await tester.pumpWidget(overlay(container()));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      // Still working on it: the spinner stays while it tries again.
      expect(_spinner, findsOneWidget);
      expect(find.byKey(const Key('translation-retry')), findsNothing);

      for (final wait in const [2, 5, 10]) {
        await tester.pump(Duration(seconds: wait));
        await tester.pump();
      }
      // Given up for now: no endless spinner, a button instead.
      expect(_spinner, findsNothing);
      expect(find.byKey(const Key('translation-retry')), findsOneWidget);
      expect(find.textContaining('en:'), findsNothing);

      // The translator is back: one tap brings the page in.
      channel.translateError = null;
      await tester.tap(find.byKey(const Key('translation-retry')));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);
      expect(find.byKey(const Key('translation-retry')), findsNothing);
    });

    testWidgets('a page that failed once comes in on its own', (tester) async {
      channel.translateErrorOnce = Exception('translator busy');
      await tester.pumpWidget(overlay(container()));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.textContaining('en:'), findsNothing);
      // The pair rests after a failure; the next try after the rest works.
      service.resetFailures();
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);
    });

    testWidgets('a long-pressed page shows its original, the others do not', (
      tester,
    ) async {
      final scope = container();
      await tester.pumpWidget(overlay(scope));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);

      // Another page: this one keeps its translation.
      scope.read(pageTranslationOriginalPagesProvider.notifier).toggle([
        'https://example.test/other',
      ]);
      await tester.pump();
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);

      // This page.
      scope.read(pageTranslationOriginalPagesProvider.notifier).toggle([
        'https://example.test/ja',
      ]);
      await tester.pump();
      expect(find.text('en:なんでここにいるの？'), findsNothing);

      // And back.
      scope.read(pageTranslationOriginalPagesProvider.notifier).toggle([
        'https://example.test/ja',
      ]);
      await tester.pump();
      expect(find.text('en:なんでここにいるの？'), findsOneWidget);
    });

    testWidgets('is only the page when translation is off', (tester) async {
      await tester.pumpWidget(overlay(container(active: false)));
      await tester.pump();
      expect(find.byType(Positioned), findsNothing);
      expect(channel.recognized, isEmpty);
    });
  });

  group('layout', () {
    test('pageImageRect follows fit and alignment', () {
      expect(
        pageImageRect(
          const Size(700, 1000),
          const Size(350, 600),
          BoxFit.contain,
          Alignment.center,
        ),
        const Rect.fromLTWH(0, 50, 350, 500),
      );
      expect(
        pageImageRect(
          const Size(700, 1000),
          const Size(500, 500),
          BoxFit.contain,
          Alignment.centerRight,
        ),
        const Rect.fromLTWH(150, 0, 350, 500),
      );
    });

    test('bubbleRect widens vertical columns and stays on the page', () {
      const image = Rect.fromLTWH(0, 0, 700, 1000);
      final vertical = bubbleRect(
        const TextBubble(
          text: 'x',
          rect: Rect.fromLTWH(0.95, 0.1, 0.04, 0.2),
          vertical: true,
        ),
        image,
      );
      expect(vertical.width, greaterThan(150));
      expect(vertical.right, lessThanOrEqualTo(700));
      expect(vertical.left, greaterThanOrEqualTo(0));

      final flat = bubbleRect(
        const TextBubble(
          text: 'x',
          rect: Rect.fromLTWH(0.3, 0.4, 0.4, 0.05),
          vertical: false,
        ),
        image,
      );
      // Covers the original text with a margin.
      expect(flat.contains(const Offset(210, 400)), isTrue);
      expect(flat.contains(const Offset(489, 449)), isTrue);
    });

    test('fitFontSize shrinks long text to fit', () {
      const box = Size(120, 60);
      final short = fitFontSize('Hi!', box);
      final long = fitFontSize(
        'Why are you here? I have been waiting for you all day long.',
        box,
      );
      expect(short, 22);
      expect(long, lessThan(short));
      expect(long, greaterThanOrEqualTo(9));
      expect(fitFontSize('anything', Size.zero), 9);
    });
  });
}

/// Cleans a page only when the test says so.
class _SlowCleaner extends PageCleanService {
  _SlowCleaner(super.translations);

  final done = Completer<CleanedPage?>();
  var asked = false;

  @override
  CleanedPage? cached(
    PageTranslationRequest request, {
    required bool inpaint,
  }) => null;

  /// The page with only its plain-paper text erased, sent while [done]
  /// waits.
  CleanedPage? draft;

  @override
  Future<CleanedPage?> clean(
    PageTranslationRequest request,
    PageTranslation translation, {
    required bool inpaint,
    ValueChanged<CleanedPage>? onDraft,
  }) {
    asked = true;
    if (draft case final page?) {
      // Later, as the plain pass answers: never while the page builds.
      scheduleMicrotask(
        () => onDraft?.call(
          CleanedPage(
            patches: page.patches,
            styles: page.styles,
            basis: cleanBasis(translation.bubbles),
          ),
        ),
      );
    }
    return done.future;
  }
}

class _NoModel extends PageCleanModel {
  @override
  CleanModelState build() => CleanModelState.missing;
}

extension on BubbleStyle {
  BubbleStyle copyWithArt({required bool erased}) => BubbleStyle(
    flat: false,
    ink: ink,
    rim: rim,
    paper: 0xFF406080,
    erased: erased,
  );
}
