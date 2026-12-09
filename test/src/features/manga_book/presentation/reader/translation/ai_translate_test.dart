import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate.dart';

AiTranslateConfig _config({
  AiProvider provider = AiProvider.custom,
  String baseUrl = 'https://ai.example.test/v1/',
}) => AiTranslateConfig(
  provider: provider,
  baseUrl: baseUrl,
  model: 'some-model',
  apiKey: 'test-key',
  instructions: 'Keep -san.',
);

http.Response _answer(String content) => http.Response(
  jsonEncode({
    'choices': [
      {
        'message': {'role': 'assistant', 'content': content},
      },
    ],
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('the address loses slashes and pasted endpoints', () {
    expect(normalizeBaseUrl(' https://a.test/v1/ '), 'https://a.test/v1');
    expect(
      normalizeBaseUrl('https://a.test/v1/chat/completions'),
      'https://a.test/v1',
    );
    expect(normalizeBaseUrl('https://a.test/v1/models/'), 'https://a.test/v1');
  });

  test(
    'OpenRouter models are asked not to think, or to think little',
    () async {
      final sent = <Map<String, Object?>>[];
      final translator = AiTranslator(
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          sent.add(body);
          final reasoning = body['reasoning'] as Map?;
          if (reasoning?['enabled'] == false) {
            return http.Response(
              jsonEncode({
                'error': {
                  'message':
                      'Reasoning is mandatory for this endpoint and cannot be '
                      'disabled.',
                },
              }),
              400,
            );
          }
          return _answer('["Hi"]');
        }),
      );
      final openRouter = _config(
        provider: aiProviderById('openrouter'),
        baseUrl: 'https://openrouter.ai/api/v1',
      );
      Future<List<String>> translate(AiTranslateConfig config) => translator
          .translate(['やあ'], config: config, source: 'ja', target: 'en');
      expect(await translate(openRouter), ['Hi']);
      expect(sent.map((b) => b['reasoning']), [
        {'enabled': false},
        {'effort': 'low'},
      ]);
      // The model's setting is remembered: one request the next time.
      sent.clear();
      await translate(openRouter);
      expect(sent.single['reasoning'], {'effort': 'low'});
      // Other services get no setting they might not know.
      sent.clear();
      await translate(_config());
      expect(sent.single.containsKey('reasoning'), isFalse);
    },
  );

  test('a page goes out as one chat request and comes back per item', () async {
    late http.Request sent;
    final translator = AiTranslator(
      client: MockClient((request) async {
        sent = request;
        return _answer('["Why are you here?", "I was waiting for you"]');
      }),
    );
    final result = await translator.translate(
      ['なんでここにいるの？', 'お前を待っていたんだ'],
      config: _config(),
      source: 'ja',
      target: 'en',
      previous: ['前のページ'],
    );
    expect(result, ['Why are you here?', 'I was waiting for you']);
    expect(sent.url.toString(), 'https://ai.example.test/v1/chat/completions');
    expect(sent.headers['Authorization'], 'Bearer test-key');
    expect(sent.headers.containsKey('x-api-key'), isFalse);
    final body = jsonDecode(sent.body) as Map;
    expect(body['model'], 'some-model');
    final messages = body['messages'] as List;
    expect(messages.first['content'], contains('exactly 2 strings'));
    expect(messages.first['content'], contains('Keep -san.'));
    final user = jsonDecode(messages.last['content'] as String) as Map;
    expect(user['items'], ['なんでここにいるの？', 'お前を待っていたんだ']);
    expect(user['previous_page'], ['前のページ']);
  });

  test('Anthropic also gets its own key header', () async {
    late http.Request sent;
    final translator = AiTranslator(
      client: MockClient((request) async {
        sent = request;
        return _answer('["Hi"]');
      }),
    );
    await translator.translate(
      ['やあ'],
      config: _config(provider: aiProviderById('anthropic')),
      source: null,
      target: 'en',
    );
    expect(sent.headers['x-api-key'], 'test-key');
    expect(sent.headers['anthropic-version'], isNotNull);
  });

  test('answers in code fences or wrapped in an object still count', () {
    expect(parseTranslations('```json\n["a", "b"]\n```', 2), ['a', 'b']);
    expect(parseTranslations('{"translations": ["a", "b"]}', 2), ['a', 'b']);
    expect(parseTranslations('Sure! ["a", "b"] Hope it helps', 2), ['a', 'b']);
    expect(parseTranslations('["a"]', 2), isNull);
    expect(parseTranslations('no json here', 1), isNull);
  });

  test('an answer with the wrong number of items fails as an answer', () {
    final translator = AiTranslator(
      client: MockClient((_) async => _answer('["only one"]')),
    );
    expect(
      translator.translate(
        ['a', 'b'],
        config: _config(),
        source: null,
        target: 'en',
      ),
      throwsA(
        isA<AiTranslateException>().having(
          (e) => e.failure,
          'failure',
          AiTranslateFailure.answer,
        ),
      ),
    );
  });

  test('a refused key says so and never repeats the key', () async {
    final translator = AiTranslator(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'API key not valid.'},
          }),
          401,
        ),
      ),
    );
    try {
      await translator.translate(
        ['a'],
        config: _config(),
        source: null,
        target: 'en',
      );
      fail('should throw');
    } on AiTranslateException catch (error) {
      expect(error.failure, AiTranslateFailure.key);
      expect(error.detail, 'API key not valid.');
      expect(error.toString(), isNot(contains('test-key')));
    }
  });

  test('too many requests waits as asked, then tries again', () async {
    var calls = 0;
    final waits = <Duration>[];
    final translator = AiTranslator(
      client: MockClient((_) async {
        if (calls++ == 0) {
          return http.Response(
            '{"error": {"details": [{"retryDelay": "7s"}]}}',
            429,
          );
        }
        return _answer('["ok"]');
      }),
      wait: (duration) async => waits.add(duration),
    );
    final result = await translator.translate(
      ['a'],
      config: _config(),
      source: null,
      target: 'en',
    );
    expect(result, ['ok']);
    expect(waits, [const Duration(seconds: 7)]);
  });

  test('a quota that stays used up fails as a limit', () async {
    var calls = 0;
    final translator = AiTranslator(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 429, headers: {'retry-after': '120'});
      }),
      wait: (duration) async => expect(duration.inSeconds, 30),
    );
    await expectLater(
      translator.translate(
        ['a'],
        config: _config(),
        source: null,
        target: 'en',
      ),
      throwsA(
        isA<AiTranslateException>().having(
          (e) => e.failure,
          'failure',
          AiTranslateFailure.limit,
        ),
      ),
    );
    expect(calls, 3);
  });

  test('models are listed without Gemini\'s models/ prefix', () async {
    late http.Request sent;
    final translator = AiTranslator(
      client: MockClient((request) async {
        sent = request;
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 'models/gemini-2.5-flash'},
              {'id': 'models/gemini-2.5-pro'},
              {'id': 'models/gemini-2.5-flash'},
            ],
          }),
          200,
        );
      }),
    );
    final models = await translator.models(_config());
    expect(sent.url.toString(), 'https://ai.example.test/v1/models');
    expect(models, ['gemini-2.5-flash', 'gemini-2.5-pro']);
  });

  test('another model or wish is another cache entry', () {
    final a = _config();
    final b = AiTranslateConfig(
      provider: a.provider,
      baseUrl: a.baseUrl,
      model: 'other-model',
      apiKey: a.apiKey,
    );
    expect(a.cacheTag, isNot(b.cacheTag));
    // The key is never part of what is stored.
    expect(a.cacheTag, isNot(contains('test-key')));
  });
}
