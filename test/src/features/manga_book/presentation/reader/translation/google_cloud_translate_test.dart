import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_text.dart';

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

  group('a paragraph laid out as a list', () {
    Map<String, Object?> box(num l, num t, num r, num b) => {
      'vertices': [
        {'x': l, 'y': t},
        {'x': r, 'y': t},
        {'x': r, 'y': b},
        {'x': l, 'y': b},
      ],
    };
    // A word with its box, its letters side by side in it.
    Map<String, Object?> word(
      String text,
      List<num> r, [
      String breakAfter = 'SPACE',
    ]) {
      final step = (r[2] - r[0]) / text.length;
      return {
        'boundingBox': box(r[0], r[1], r[2], r[3]),
        'symbols': [
          for (var i = 0; i < text.length; i++)
            {
              'text': text[i],
              'boundingBox': box(
                r[0] + step * i,
                r[1],
                r[0] + step * (i + 1),
                r[3],
              ),
              if (i == text.length - 1)
                'property': {
                  'detectedBreak': {'type': breakAfter},
                },
            },
        ],
      };
    }

    List<TextBlock> read(List<Map<String, Object?>> words) {
      final page = _onePage(400, 800);
      return visionParagraphs(
        {
          'fullTextAnnotation': {
            'pages': [
              {
                'width': 400,
                'height': 800,
                'blocks': [
                  {
                    'paragraphs': [
                      {'boundingBox': box(0, 0, 400, 300), 'words': words},
                    ],
                  },
                ],
              },
            ],
          },
        },
        page,
        page.tiles.single,
      );
    }

    test('each item of a credits list keeps its own place', () {
      final blocks = read([
        // A title across from a name, then roles with a name under each.
        word('Credits', [10, 10, 80, 30]),
        word('SHINIGAMI', [250, 10, 350, 30], 'EOL_SURE_SPACE'),
        word('Translator', [10, 60, 100, 80], 'EOL_SURE_SPACE'),
        word('Shinigami', [10, 84, 90, 100], 'EOL_SURE_SPACE'),
        word('Proofreader', [10, 140, 110, 160], 'EOL_SURE_SPACE'),
        word('Shinigami', [10, 164, 90, 180], 'EOL_SURE_SPACE'),
      ]);
      expect(blocks.map((b) => b.text), [
        'Credits',
        'SHINIGAMI',
        'Translator\nShinigami',
        'Proofreader\nShinigami',
      ]);
      expect(blocks[2].rect, const Rect.fromLTRB(0.025, 0.075, 0.25, 0.125));
      expect(blocks[2].letters, hasLength(2));
    });

    test('a title over a much smaller byline is two items', () {
      final blocks = read([
        word('Eleceed', [10, 10, 200, 60], 'EOL_SURE_SPACE'),
        word('By', [10, 64, 30, 80]),
        word('Son', [36, 64, 70, 80]),
        word('Jeho', [76, 64, 120, 80]),
      ]);
      expect(blocks.map((b) => b.text), ['Eleceed', 'By Son Jeho']);
    });

    test('a bubble of dialogue stays one text', () {
      final blocks = read([
        word('I', [100, 100, 110, 120]),
        word("DON'T", [118, 100, 200, 120], 'EOL_SURE_SPACE'),
        word('KNOW!', [120, 126, 190, 146]),
      ]);
      expect(blocks.map((b) => b.text), ["I DON'T\nKNOW!"]);
    });

    test('a line Vision ran across two columns is cut at the gutter', () {
      // "WORTHLESS THE" of a small column, "TEACH" of a big one beside it,
      // read as one line at the big letters' height.
      final blocks = read([
        word('WORTHLESS', [100, 100, 171, 120]),
        word('THE', [173, 100, 197, 120]),
        word('TEACH', [218, 100, 287, 120], 'EOL_SURE_SPACE'),
      ]);
      expect(blocks.map((b) => b.text), ['WORTHLESS THE', 'TEACH']);
    });

    test('two bubbles side by side, read as one paragraph, stay apart', () {
      // The right bubble, then the left one's lines, with no line break
      // where Vision ran on from "SPOT." to "SO".
      final blocks = read([
        word('NEXT', [200, 100, 240, 110]),
        word('TIME,', [246, 100, 290, 110], 'EOL_SURE_SPACE'),
        word('HERE,', [205, 114, 250, 124]),
        word('IN', [256, 114, 270, 124]),
        word('THE', [276, 114, 300, 124], 'EOL_SURE_SPACE'),
        word('FAVORITE', [205, 128, 290, 138], 'EOL_SURE_SPACE'),
        word('SPOT.', [220, 142, 270, 152]),
        word('SO', [120, 121, 140, 131]),
        word('SAVE', [146, 121, 186, 131], 'EOL_SURE_SPACE'),
        word('UP', [122, 135, 142, 145]),
        word('YOUR', [148, 135, 186, 145], 'EOL_SURE_SPACE'),
        word('SPERM.', [124, 149, 184, 159]),
      ]);
      expect(blocks.map((b) => b.text), [
        'NEXT TIME,\nHERE, IN THE\nFAVORITE\nSPOT.',
        'SO SAVE\nUP YOUR\nSPERM.',
      ]);
    });

    test('a bubble whose line break Vision missed stays one text', () {
      final blocks = read([
        word('I', [100, 100, 110, 120]),
        word("DON'T", [118, 100, 200, 120]),
        word('KNOW!', [120, 126, 190, 146]),
      ]);
      expect(blocks.map((b) => b.text), ["I DON'T KNOW!"]);
    });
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

  test('a line two slices group differently is kept once', () {
    // "KONDISINYA" over "PARAH." on the seam: the upper slice reads both as
    // one paragraph whose centre is past its core; the lower one reads
    // them apart, and "KONDISINYA" is short of its core.
    const page = GoogleCloudTiles(
      width: 100,
      height: 300,
      scaledWidth: 100,
      scaledHeight: 300,
      tiles: [],
    );
    final upper = GoogleCloudTile(
      jpeg: Uint8List(0),
      top: 0,
      height: 200,
      coreTop: 0,
      coreBottom: 150,
    );
    final lower = GoogleCloudTile(
      jpeg: Uint8List(0),
      top: 100,
      height: 200,
      coreTop: 150,
      coreBottom: 300,
    );
    List<Map<String, int>> box(int top, int bottom) => [
      {'x': 10, 'y': top},
      {'x': 60, 'y': bottom},
    ];
    final spare = <TextBlock>[];
    final blocks = [
      ...visionParagraphs(
        _vision(100, 200, [
          (box(140, 162), [_symbol('K'), _symbol('P')]),
        ]),
        page,
        upper,
        spare: spare,
      ),
      ...visionParagraphs(
        _vision(100, 200, [
          (box(40, 48), [_symbol('K')]),
          (box(52, 62), [_symbol('P')]),
        ]),
        page,
        lower,
        spare: spare,
      ),
    ];
    expect(blocks.map((b) => b.text), ['P']);
    expect(spare.map((b) => b.text), ['KP', 'K']);
    addSpareParagraphs(blocks, spare);
    expect(blocks.map((b) => b.text), ['K', 'P']);
  });

  test('a paragraph cut by a slice\'s edge is no spare', () {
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
    List<String> spareAt(int top, int bottom) {
      final spare = <TextBlock>[];
      visionParagraphs(
        _vision(100, 150, [
          (
            [
              {'x': 10, 'y': top},
              {'x': 50, 'y': bottom},
            ],
            [_symbol('A')],
          ),
        ]),
        page,
        tile,
        spare: spare,
      );
      return spare.map((b) => b.text).toList();
    }

    expect(spareAt(0, 10), isEmpty); // runs on above the slice
    expect(spareAt(5, 15), ['A']);
    expect(spareAt(140, 150), isEmpty); // runs on below
    expect(spareAt(130, 140), ['A']);
  });

  group('a bubble cut by a slice seam', () {
    TextBlock block(String text, double top, double bottom) =>
        TextBlock(text, Rect.fromLTRB(0.1, top, 0.6, bottom));

    test('is joined where one slice\'s lines end and the next begin', () {
      // The upper slice reads the first lines, the lower one the rest; the
      // lines both saw are lettered once.
      final blocks = joinSliceSeams([
        [
          block('BEFORE.', 0.1, 0.2),
          block('KITA SELALU MENGIRA\nJIKA KEDUA BELAH PIHAK', 0.40, 0.45),
          block(
            'KITALAH YANG MENGENDALIKAN\nSELURUH PERMAINANNYA, DENGAN',
            0.45,
            0.50,
          ),
        ],
        [
          block(
            'JIKA KEDUA BELAH PIHAK\nKITALAH YANG MENGENDALIKAN\n'
            'SELURUH PERMAINANNYA, DENGAN\nSEGALANYA BERJALAN SESUAI\n'
            'DUGAAN KITA,',
            0.43,
            0.56,
          ),
          block('AFTER.', 0.8, 0.9),
        ],
      ]);
      expect(blocks.map((b) => b.text.replaceAll('\n', ' ')), [
        'BEFORE.',
        'KITA SELALU MENGIRA JIKA KEDUA BELAH PIHAK KITALAH YANG '
            'MENGENDALIKAN SELURUH PERMAINANNYA, DENGAN SEGALANYA BERJALAN '
            'SESUAI DUGAAN KITA,',
        'AFTER.',
      ]);
      expect(blocks[1].rect, const Rect.fromLTRB(0.1, 0.40, 0.6, 0.56));
    });

    test('a line both slices read whole is kept once', () {
      final blocks = joinSliceSeams([
        [block('WHO SENT YOU?', 0.40, 0.45)],
        [block('Who sent you', 0.41, 0.46)],
      ]);
      expect(blocks.map((b) => b.text), ['WHO SENT YOU?']);
    });

    test('Chinese is joined by characters', () {
      final blocks = joinSliceSeams([
        [block('真是个聪明的', 0.40, 0.45)],
        [block('个聪明的女人。', 0.42, 0.50)],
      ]);
      expect(blocks.map((b) => b.text), ['真是个聪明的女人。']);
    });

    test('two bubbles apart, or texts that only touch, stay two', () {
      final apart = joinSliceSeams([
        [block('HAH!', 0.40, 0.45)],
        [block('HAH!', 0.60, 0.65)],
      ]);
      expect(apart.map((b) => b.text), ['HAH!', 'HAH!']);
      final touching = joinSliceSeams([
        [block('WAIT FOR ME', 0.40, 0.46)],
        [block('I AM COMING', 0.45, 0.52)],
      ]);
      expect(touching.map((b) => b.text), ['WAIT FOR ME', 'I AM COMING']);
    });

    test('blocks of one slice are never joined', () {
      final blocks = joinSliceSeams([
        [block('SO TONIGHT', 0.40, 0.45), block('SO TONIGHT', 0.41, 0.46)],
      ]);
      expect(blocks, hasLength(2));
    });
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
}
