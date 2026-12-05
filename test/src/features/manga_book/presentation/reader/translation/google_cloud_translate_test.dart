import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_translate.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _config = GoogleCloudConfig(apiKey: 'test-key');

GoogleCloudTiles _onePage(int width, int height) => GoogleCloudTiles(
  width: width,
  height: height,
  scaledWidth: width,
  scaledHeight: height,
  tiles: [
    GoogleCloudTile(
      jpeg: Uint8List(4),
      top: 0,
      height: height,
      coreTop: 0,
      coreBottom: height,
    ),
  ],
);

Map<String, Object?> _symbol(String text, [String? breakType]) => {
  'text': text,
  if (breakType != null)
    'property': {
      'detectedBreak': {'type': breakType},
    },
};

/// Cloud Vision's answer for one image: [paragraphs] as (box, symbols).
Map<String, Object?> _vision(
  int width,
  int height,
  List<(List<Map<String, int>>, List<Map<String, Object?>>)> paragraphs, {
  String? locale,
}) => {
  if (locale != null)
    'textAnnotations': [
      {'locale': locale, 'description': '...'},
    ],
  'fullTextAnnotation': {
    'pages': [
      {
        'width': width,
        'height': height,
        'blocks': [
          {
            'paragraphs': [
              for (final (box, symbols) in paragraphs)
                {
                  'boundingBox': {'vertices': box},
                  'words': [
                    {'symbols': symbols},
                  ],
                },
            ],
          },
        ],
      },
    ],
  },
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  group('slices', () {
    Uint8List rgba(int width, int height) =>
        Uint8List(width * height * 4)..fillRange(0, width * height * 4, 255);

    test('a page is sent whole, as a JPEG', () {
      final tiles = prepareGoogleCloudTiles(
        GoogleCloudImage.pixels(
          rgba(300, 400),
          width: 300,
          height: 400,
          maxPixels: 1 << 30,
        ),
      )!;
      expect(tiles.tiles, hasLength(1));
      final tile = tiles.tiles.single;
      // JPEG start of image.
      expect(tile.jpeg.sublist(0, 2), [0xFF, 0xD8]);
      expect(
        (tile.top, tile.height, tile.coreTop, tile.coreBottom),
        (0, 400, 0, 400),
      );
      expect((tiles.width, tiles.height), (300, 400));
    });

    test('a long strip is cut in overlapping slices that cover it once', () {
      final tiles = prepareGoogleCloudTiles(
        GoogleCloudImage.pixels(
          rgba(100, 1000),
          width: 100,
          height: 1000,
          maxPixels: 1 << 30,
        ),
      )!;
      expect(tiles.tiles.length, greaterThan(1));
      // Every row belongs to exactly one slice's core.
      expect(tiles.tiles.first.coreTop, 0);
      expect(tiles.tiles.last.coreBottom, 1000);
      for (var i = 1; i < tiles.tiles.length; i++) {
        expect(tiles.tiles[i].coreTop, tiles.tiles[i - 1].coreBottom);
        // Slices overlap, so a bubble on a seam is whole in one of them.
        expect(
          tiles.tiles[i].top,
          lessThan(tiles.tiles[i - 1].top + tiles.tiles[i - 1].height),
        );
      }
    });

    test('a very wide page is scaled down; its own size is kept', () {
      final tiles = prepareGoogleCloudTiles(
        GoogleCloudImage.pixels(
          rgba(3000, 2000),
          width: 3000,
          height: 2000,
          maxPixels: 1 << 30,
        ),
      )!;
      expect(tiles.scaledWidth, GoogleCloudTiles.maxWidth);
      expect((tiles.width, tiles.height), (3000, 2000));
    });

    test('too large or unreadable images are not sent', () {
      expect(
        prepareGoogleCloudTiles(
          GoogleCloudImage.pixels(
            rgba(100, 100),
            width: 100,
            height: 100,
            maxPixels: 5000,
          ),
        ),
        isNull,
      );
      expect(
        prepareGoogleCloudTiles(
          GoogleCloudImage.encoded(
            Uint8List.fromList([1, 2, 3]),
            maxPixels: 1 << 30,
          ),
        ),
        isNull,
      );
    });
  });

  test('paragraphs become blocks normalized to the page, with breaks', () {
    final page = _onePage(400, 800);
    final blocks = visionParagraphs(
      _vision(400, 800, [
        (
          // Vision leaves out x: 0.
          [
            {'y': 80},
            {'x': 100, 'y': 80},
            {'x': 100, 'y': 240},
            {'y': 240},
          ],
          [_symbol('一'), _symbol('緒', 'LINE_BREAK'), _symbol('に')],
        ),
        (
          [
            {'x': 200, 'y': 400},
            {'x': 300, 'y': 400},
            {'x': 300, 'y': 440},
            {'x': 200, 'y': 440},
          ],
          [_symbol('HI', 'SPACE'), _symbol('THERE')],
        ),
      ]),
      page,
      page.tiles.single,
    );
    expect(blocks.map((b) => b.text), ['一緒\nに', 'HI THERE']);
    expect(blocks.first.rect, const Rect.fromLTRB(0, 0.1, 0.25, 0.3));
    expect(blocks.last.rect, const Rect.fromLTRB(0.5, 0.5, 0.75, 0.55));
  });

  test('a block in a slice\'s overlap is left to the next slice', () {
    const page = GoogleCloudTiles(
      width: 100,
      height: 300,
      scaledWidth: 100,
      scaledHeight: 300,
      tiles: [],
    );
    final tile = GoogleCloudTile(
      jpeg: Uint8List(0),
      top: 100,
      height: 150,
      coreTop: 125,
      coreBottom: 225,
    );
    List<String> read(int y) => visionParagraphs(
      _vision(100, 150, [
        (
          [
            {'x': 10, 'y': y},
            {'x': 50, 'y': y + 10},
          ],
          [_symbol('A')],
        ),
      ]),
      page,
      tile,
    ).map((b) => b.text).toList();
    expect(read(5), isEmpty); // centre at 110 on the page
    expect(read(60), ['A']); // centre at 165
    expect(read(135), isEmpty); // centre at 240
  });

  test('Cloud Vision gets the key in a header, never in the address', () async {
    late http.Request sent;
    final google = GoogleCloudTranslator(
      client: MockClient((request) async {
        sent = request;
        return _json({
          'responses': [
            _vision(100, 100, [
              (
                [
                  {'x': 10, 'y': 10},
                  {'x': 90, 'y': 30},
                ],
                [_symbol('行'), _symbol('こう')],
              ),
            ], locale: 'ja'),
          ],
        });
      }),
    );
    final reading = await google.read(
      _onePage(100, 100),
      config: _config,
      languageHint: 'ja',
    );
    expect(
      sent.url.toString(),
      'https://vision.googleapis.com/v1/images:annotate',
    );
    expect(sent.url.toString(), isNot(contains('test-key')));
    expect(sent.headers['X-Goog-Api-Key'], 'test-key');
    expect(sent.headers['X-Ios-Bundle-Identifier'], 'app.kuchie.reader');
    final request = (jsonDecode(sent.body) as Map)['requests'][0] as Map;
    expect(request['features'], [
      {'type': 'DOCUMENT_TEXT_DETECTION'},
    ]);
    expect(request['imageContext'], {
      'languageHints': ['ja'],
    });
    expect(reading.language, 'ja');
    expect(reading.blocks.single.text, '行こう');
  });

  test('Cloud Translation v2 translates every text, in order', () async {
    late http.Request sent;
    final google = GoogleCloudTranslator(
      client: MockClient((request) async {
        sent = request;
        final q = (jsonDecode(request.body) as Map)['q'] as List;
        return _json({
          'data': {
            'translations': [
              for (final text in q) {'translatedText': 'id:$text'},
            ],
          },
        });
      }),
    );
    final out = await google.translate(
      ['一緒に学校に行こう!', 'ありがとう'],
      config: _config,
      source: null,
      target: 'id',
    );
    expect(out, ['id:一緒に学校に行こう!', 'id:ありがとう']);
    expect(
      sent.url.toString(),
      'https://translation.googleapis.com/language/translate/v2',
    );
    expect(sent.headers['X-Goog-Api-Key'], 'test-key');
    final body = jsonDecode(sent.body) as Map;
    expect(body['target'], 'id');
    expect(body['format'], 'text');
    // Google detects the language itself.
    expect(body.containsKey('source'), isFalse);
  });

  test('language codes follow Google: Chinese scripts, Portuguese', () {
    expect(googleCloudLanguage('zh-Hans'), 'zh-CN');
    expect(googleCloudLanguage('zh-Hant'), 'zh-TW');
    expect(googleCloudLanguage('pt-BR'), 'pt');
    expect(googleCloudLanguage('id'), 'id');
  });

  test('a key not allowed for an API is a key failure that says why', () async {
    final google = GoogleCloudTranslator(
      client: MockClient(
        (_) async => _json({
          'error': {
            'code': 403,
            'message':
                'Requests to this API translate.googleapis.com are blocked.',
            'status': 'PERMISSION_DENIED',
          },
        }, 403),
      ),
    );
    await expectLater(
      google.translate(['a'], config: _config, source: null, target: 'id'),
      throwsA(
        isA<AiTranslateException>()
            .having((e) => e.failure, 'failure', AiTranslateFailure.key)
            .having((e) => e.detail, 'detail', contains('blocked')),
      ),
    );
  });

  test('a key Google does not know (400) is a key failure', () async {
    final google = GoogleCloudTranslator(
      client: MockClient(
        (_) async => _json({
          'error': {
            'code': 400,
            'message': 'API key not valid. Please pass a valid API key.',
          },
        }, 400),
      ),
    );
    await expectLater(
      google.translate(['a'], config: _config, source: null, target: 'id'),
      throwsA(
        isA<AiTranslateException>().having(
          (e) => e.failure,
          'failure',
          AiTranslateFailure.key,
        ),
      ),
    );
  });

  test('the setup test names the service that refused', () async {
    final google = GoogleCloudTranslator(
      client: MockClient(
        (request) async => request.url.host.startsWith('vision')
            ? _json({
                'error': {'message': 'Cloud Vision API has not been used'},
              }, 403)
            : _json({
                'data': {
                  'translations': [
                    {'translatedText': 'x'},
                  ],
                },
              }),
      ),
    );
    await expectLater(
      google.test(config: _config, sample: ['a'], target: 'id'),
      throwsA(
        isA<GoogleCloudServiceException>().having(
          (e) => e.service,
          'service',
          'Cloud Vision',
        ),
      ),
    );
  });

  test('the cache tag never holds the key', () {
    expect(_config.cacheTag, isNot(contains('test-key')));
  });

  test(
    'a source language Google refuses is left for Google to detect',
    () async {
      final sources = <Object?>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          sources.add(body['source']);
          if (body.containsKey('source')) {
            return _json({
              'error': {'code': 400, 'message': 'Bad language pair: xx|id'},
            }, 400);
          }
          return _json({
            'data': {
              'translations': [
                {'translatedText': 'Oke'},
              ],
            },
          });
        }),
      );
      final out = await google.translate(
        ['オッケー'],
        config: _config,
        source: 'ja',
        target: 'id',
      );
      expect(out, ['Oke']);
      expect(sources, ['ja', null]);
    },
  );

  group('Translation LLM', () {
    const llm = GoogleCloudConfig(apiKey: 'test-key', project: 'kuchie-123');

    http.Response translations(List<String> texts) => _json({
      'data': {
        'translations': [
          for (final text in texts) {'translatedText': text},
        ],
      },
    });

    test('goes through Basic with the key and the full model name', () async {
      final bodies = <Map<Object?, Object?>>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map);
          return translations(['Ayo pergi ke sekolah bersama!']);
        }),
      );
      await google.translate(
        ['一緒に学校に行こう!'],
        config: llm,
        source: 'ja',
        target: 'id',
      );
      expect(
        bodies.single['model'],
        'projects/kuchie-123/locations/us-central1/models/general/'
        'translation-llm',
      );
      expect(llm.cacheTag, isNot(_config.cacheTag));
      expect(llm.cacheTag, isNot(contains('test-key')));
      expect(_config.llmModel, isNull);
    });

    test('a page goes as one text, so each line knows the others', () async {
      final asked = <List<Object?>>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          final q = (jsonDecode(request.body) as Map)['q'] as List;
          asked.add(q);
          return translations([
            for (final text in q) (text as String).replaceAll('A', 'B'),
          ]);
        }),
      );
      final out = await google.translate(
        ['A one', 'A two', 'A three'],
        config: llm,
        source: null,
        target: 'id',
      );
      expect(asked.single, ['A one\nA two\nA three']);
      expect(out, ['B one', 'B two', 'B three']);
    });

    test('lines that come back merged are translated one by one', () async {
      final asked = <List<Object?>>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          final q = (jsonDecode(request.body) as Map)['q'] as List;
          asked.add(q);
          return translations([
            for (final text in q) (text as String).replaceAll('\n', ' '),
          ]);
        }),
      );
      final out = await google.translate(
        ['one', 'two'],
        config: llm,
        source: null,
        target: 'id',
      );
      expect(asked, [
        ['one\ntwo'],
        ['one', 'two'],
      ]);
      expect(out, ['one', 'two']);
    });

    test('a project without Translation LLM falls back to Standard', () async {
      final models = <Object?>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          if (request.url.host.startsWith('vision')) {
            return _json({
              'responses': [<String, Object?>{}],
            });
          }
          final body = jsonDecode(request.body) as Map;
          models.add(body['model']);
          if (body['model'] != null) {
            return _json({
              'error': {'code': 404, 'message': 'Model not found'},
            }, 404);
          }
          return translations([for (final _ in body['q'] as List) 'ok']);
        }),
      );
      final out = await google.translate(
        ['one', 'two'],
        config: llm,
        source: null,
        target: 'id',
      );
      expect(out, ['ok', 'ok']);
      expect(models.last, isNull);
      // The setup's test says so instead.
      await expectLater(
        google.test(config: llm, sample: ['a'], target: 'id'),
        throwsA(
          isA<GoogleCloudServiceException>().having(
            (e) => e.service,
            'service',
            'Translation LLM',
          ),
        ),
      );
    });

    test('a refused key is never hidden by the fallback', () async {
      final google = GoogleCloudTranslator(
        client: MockClient(
          (_) async => _json({
            'error': {'code': 403, 'message': 'API key not valid'},
          }, 403),
        ),
      );
      await expectLater(
        google.translate(['a'], config: llm, source: null, target: 'id'),
        throwsA(
          isA<AiTranslateException>().having(
            (e) => e.failure,
            'failure',
            AiTranslateFailure.key,
          ),
        ),
      );
    });
  });

  group("Kuchie's free translation", () {
    const free = GoogleCloudConfig.free(
      device: '0123456789abcdef0123456789abcdef',
    );

    test('goes to the free server with the device id, never a key', () async {
      final requests = <http.Request>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          requests.add(request);
          return _json({
            'data': {
              'translations': [
                {'translatedText': 'b'},
              ],
            },
          });
        }),
      );
      expect(
        await google.translate(['a'], config: free, source: null, target: 'en'),
        ['b'],
      );
      final request = requests.single;
      expect(request.url.path, endsWith('/language/translate/v2'));
      expect(request.url.host, isNot(contains('googleapis')));
      expect(request.headers['X-Kuchie-Device'], free.device);
      expect(request.headers.containsKey('X-Goog-Api-Key'), isFalse);
      expect((jsonDecode(request.body) as Map).containsKey('model'), isFalse);
      expect(free.cacheTag, _config.cacheTag);
    });

    test('Translation LLM asks the free server for its own project', () async {
      final bodies = <Map<Object?, Object?>>[];
      final google = GoogleCloudTranslator(
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          bodies.add(body);
          return _json({
            'data': {
              'translations': [
                for (final _ in body['q'] as List) {'translatedText': 'x'},
              ],
            },
          });
        }),
      );
      await google.translate(
        ['a'],
        config: const GoogleCloudConfig.free(device: 'd', llm: true),
        source: null,
        target: 'en',
      );
      expect(bodies.single['model'], 'translation-llm');
      expect(
        const GoogleCloudConfig.free(device: 'd', llm: true).cacheTag,
        const GoogleCloudConfig(apiKey: 'k', project: 'p').cacheTag,
      );
    });

    test("today's limit is said at once, without waiting to retry", () async {
      var calls = 0;
      final google = GoogleCloudTranslator(
        client: MockClient((_) async {
          calls++;
          return http.Response(
            jsonEncode({
              'error': {'code': 429, 'message': 'used up'},
            }),
            429,
            headers: {'x-kuchie-free': 'limit'},
          );
        }),
        wait: (_) async => fail('waited to retry'),
      );
      await expectLater(
        google.translate(['a'], config: free, source: null, target: 'en'),
        throwsA(
          isA<AiTranslateException>().having(
            (e) => e.failure,
            'failure',
            AiTranslateFailure.freeLimit,
          ),
        ),
      );
      expect(calls, 1);
    });

    test('the end is its own failure, not a refused key', () async {
      final google = GoogleCloudTranslator(
        client: MockClient(
          (_) async => http.Response(
            '{"error":{"code":403,"message":"ended"}}',
            403,
            headers: {'x-kuchie-free': 'ended'},
          ),
        ),
      );
      await expectLater(
        google.read(_onePage(10, 10), config: free),
        throwsA(
          isA<AiTranslateException>().having(
            (e) => e.failure,
            'failure',
            AiTranslateFailure.freeEnded,
          ),
        ),
      );
    });

    test('runs through its last day', () {
      final day = DateTime(2027, 3, 1);
      expect(
        kuchieFreeActiveUntil('2027-03-01', DateTime(2027, 3, 1, 23)),
        day,
      );
      expect(kuchieFreeActiveUntil('2027-03-01', DateTime(2027, 3, 2)), isNull);
      expect(kuchieFreeActiveUntil('', DateTime(2027)), isNull);
      expect(kuchieFreeActiveUntil(null, DateTime(2027)), isNull);
    });

    test('the device id is random once, then kept', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final id = kuchieFreeDevice(prefs);
      expect(id, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(kuchieFreeDevice(prefs), id);
    });
  });
}
