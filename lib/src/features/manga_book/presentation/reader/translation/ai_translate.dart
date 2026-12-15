// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../auth/data/secure_credentials_provider.dart';
import 'google_cloud_translate.dart';
import 'page_translation_text.dart';

part 'ai_translate.g.dart';

/// A service that answers the OpenAI chat completions format, which almost
/// every AI provider offers. The presets only fill in the address; any
/// other service works through [AiProvider.custom] with its own address.
class AiProvider {
  const AiProvider({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.keyUrl,
    this.modelHint,
    this.anthropicHeaders = false,
  });

  final String id;
  final String name;

  /// Where `/chat/completions` and `/models` are; empty for custom.
  final String baseUrl;

  /// Where a person gets an API key.
  final String? keyUrl;

  /// An example model, shown before the list is loaded.
  final String? modelHint;

  /// Anthropic also wants the key as `x-api-key` to list its models.
  final bool anthropicHeaders;

  static const custom = AiProvider(
    id: 'custom',
    name: 'Custom (OpenAI-compatible)',
    baseUrl: '',
  );
}

const aiProviders = <AiProvider>[
  AiProvider(
    id: 'gemini',
    name: 'Google Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    keyUrl: 'https://aistudio.google.com/apikey',
    modelHint: 'gemini-2.5-flash',
  ),
  AiProvider(
    id: 'openai',
    name: 'OpenAI (ChatGPT)',
    baseUrl: 'https://api.openai.com/v1',
    keyUrl: 'https://platform.openai.com/api-keys',
    modelHint: 'gpt-4.1-mini',
  ),
  AiProvider(
    id: 'anthropic',
    name: 'Anthropic (Claude)',
    baseUrl: 'https://api.anthropic.com/v1',
    keyUrl: 'https://console.anthropic.com/settings/keys',
    modelHint: 'claude-haiku-5-5',
    anthropicHeaders: true,
  ),
  AiProvider(
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    keyUrl: 'https://platform.deepseek.com/api_keys',
    modelHint: 'deepseek-chat',
  ),
  AiProvider(
    id: 'openrouter',
    name: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    keyUrl: 'https://openrouter.ai/keys',
    // The most natural lettering in a test of six models on EN, JA, KO and
    // ZH pages, and the only one to keep names that are also words
    // ("독자 씨" → "Dokja-ssi", not "reader"); about as fast as the rest.
    modelHint: 'google/gemini-3.8-flash',
  ),
  AiProvider(
    id: 'groq',
    name: 'Groq',
    baseUrl: 'https://api.groq.com/openai/v1',
    keyUrl: 'https://console.groq.com/keys',
  ),
  AiProvider(
    id: 'mistral',
    name: 'Mistral',
    baseUrl: 'https://api.mistral.ai/v1',
    keyUrl: 'https://console.mistral.ai/api-keys',
  ),
  AiProvider(
    id: 'xai',
    name: 'xAI (Grok)',
    baseUrl: 'https://api.x.ai/v1',
    keyUrl: 'https://console.x.ai',
  ),
  AiProvider.custom,
];

AiProvider aiProviderById(String? id) => aiProviders.firstWhere(
  (provider) => provider.id == id,
  orElse: () => aiProviders.first,
);

/// Everything AI Translate needs to reach the person's AI service.
class AiTranslateConfig {
  const AiTranslateConfig({
    required this.provider,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.instructions = '',
  });

  final AiProvider provider;
  final String baseUrl;
  final String model;
  final String apiKey;

  /// The person's own wishes: tone, keep honorifics, a glossary.
  final String instructions;

  /// Names the translations this config makes, for the cache: another
  /// service, model or instructions translate again.
  String get cacheTag =>
      'ai|${normalizeBaseUrl(baseUrl)}|$model|${instructions.trim()}';

  Uri endpoint(String path) => Uri.parse('${normalizeBaseUrl(baseUrl)}/$path');

  /// OpenRouter, chosen or typed as a custom address: it takes one setting
  /// for every model's thinking.
  bool get isOpenRouter =>
      provider.id == 'openrouter' ||
      (Uri.tryParse(
            normalizeBaseUrl(baseUrl),
          )?.host.endsWith('openrouter.ai') ??
          false);

  Map<String, String> get headers => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $apiKey',
    if (provider.anthropicHeaders) ...{
      'x-api-key': apiKey,
      'anthropic-version': '2023-06-01',
    },
  };
}

/// The address without trailing slashes or a pasted endpoint.
String normalizeBaseUrl(String url) {
  var out = url.trim();
  while (out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  for (final suffix in ['/chat/completions', '/models']) {
    if (out.endsWith(suffix)) {
      out = out.substring(0, out.length - suffix.length);
    }
  }
  return out;
}

enum AiTranslateFailure {
  /// The key was refused.
  key,

  /// Too many requests or the free quota is used up.
  limit,

  /// The service or model was not found.
  notFound,

  /// The answer was not one translation per text.
  answer,

  /// No connection, or the service failed.
  service,
}

class AiTranslateException implements Exception {
  const AiTranslateException(this.failure, [this.detail]);

  final AiTranslateFailure failure;

  /// The service's own words, never the key.
  final String? detail;

  @override
  String toString() =>
      'AI Translate: ${failure.name}'
      '${detail == null ? '' : ' ($detail)'}';
}

/// Talks to any OpenAI-compatible chat service with the person's key. Only
/// the text read from the page goes out, never the image.
class AiTranslator {
  AiTranslator({http.Client? client, Future<void> Function(Duration)? wait})
    : _client = client,
      _wait = wait ?? Future<void>.delayed;

  http.Client? _client;
  final Future<void> Function(Duration) _wait;

  http.Client get _http => _client ??= http.Client();

  /// How long one answer may take: thinking models are slow.
  static const answerTimeout = Duration(seconds: 90);

  /// What OpenRouter is asked of a model's thinking, tried in turn: none,
  /// then little (some models must think), then the model's own way.
  /// Thinking made a page wait 5 to 100 s for lettering no better.
  static const _thinking = <Map<String, Object>?>[
    {'enabled': false},
    {'effort': 'low'},
    null,
  ];

  /// Per OpenRouter model, the step of [_thinking] it takes.
  final _thinkingStep = <String, int>{};

  /// [texts] are one page's bubbles in reading order, translated with each
  /// other and the [previous] page's lines in mind.
  Future<List<String>> translate(
    List<String> texts, {
    required AiTranslateConfig config,
    required String? source,
    required String target,
    List<String> previous = const [],
  }) async {
    if (texts.isEmpty) return const [];
    final openRouter = config.isOpenRouter;
    var step = openRouter
        ? _thinkingStep[config.model] ?? 0
        : _thinking.length - 1;
    String body() => jsonEncode({
      'model': config.model,
      'stream': false,
      'reasoning': ?_thinking[step],
      'messages': [
        {
          'role': 'system',
          'content': aiTranslatePrompt(
            target: target,
            count: texts.length,
            instructions: config.instructions,
          ),
        },
        {
          'role': 'user',
          'content': jsonEncode({
            'from': source == null ? 'detect' : _languageName(source),
            'to': _languageName(target),
            if (previous.isNotEmpty) 'previous_page': previous,
            'items': texts,
          }),
        },
      ],
    });
    Object? answer;
    while (true) {
      try {
        answer = await _post(config, 'chat/completions', body());
        break;
      } on AiTranslateException catch (error) {
        // A model that refuses this thinking setting: the next one.
        final refused =
            error.failure == AiTranslateFailure.service &&
            (error.detail?.toLowerCase().contains('reasoning') ?? false);
        if (!openRouter || !refused || step >= _thinking.length - 1) rethrow;
        _thinkingStep[config.model] = ++step;
      }
    }
    final content = _content(answer);
    final items = parseTranslations(content, texts.length);
    if (items == null) {
      throw AiTranslateException(
        AiTranslateFailure.answer,
        content.length > 160 ? '${content.substring(0, 160)}…' : content,
      );
    }
    return items;
  }

  /// The models the service offers, for the person to pick from.
  Future<List<String>> models(AiTranslateConfig config) async {
    final response = await _send(
      () => _http
          .get(config.endpoint('models'), headers: config.headers)
          .timeout(const Duration(seconds: 20)),
    );
    final json = _json(response);
    final data = json is Map ? json['data'] ?? json['models'] : json;
    if (data is! List) {
      throw const AiTranslateException(AiTranslateFailure.answer);
    }
    final ids = <String>{
      for (final item in data)
        if (item is Map && (item['id'] ?? item['name']) is String)
          '${item['id'] ?? item['name']}'.replaceFirst('models/', ''),
    }.toList()..sort();
    return ids;
  }

  Future<Object?> _post(
    AiTranslateConfig config,
    String path,
    String body,
  ) async {
    final response = await _send(
      () => _http
          .post(config.endpoint(path), headers: config.headers, body: body)
          .timeout(answerTimeout),
    );
    return _json(response);
  }

  Future<http.Response> _send(Future<http.Response> Function() request) =>
      sendWithLimitRetries(request, wait: _wait);

  void close() {
    _client?.close();
    _client = null;
  }
}

/// Sends [request], waiting out a free plan's "too many requests" up to
/// twice, and turns a refusal into an [AiTranslateException] that says why.
/// Shared by AI Translate and Google Cloud.
Future<http.Response> sendWithLimitRetries(
  Future<http.Response> Function() request, {
  required Future<void> Function(Duration) wait,
  int retries = 2,
}) async {
  for (var attempt = 0; ; attempt++) {
    final http.Response response;
    try {
      response = await request();
    } on TimeoutException {
      throw const AiTranslateException(
        AiTranslateFailure.service,
        'no answer in time',
      );
    } on SocketException catch (error) {
      throw AiTranslateException(AiTranslateFailure.service, error.message);
    } on http.ClientException catch (error) {
      throw AiTranslateException(AiTranslateFailure.service, error.message);
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) return response;
    final detail = _errorMessage(response);
    if (status == 429 && attempt < retries) {
      await wait(_retryAfter(response));
      continue;
    }
    throw AiTranslateException(switch (status) {
      401 || 403 => AiTranslateFailure.key,
      // Google answers a key it does not know with 400.
      400 when detail?.contains('API key') ?? false => AiTranslateFailure.key,
      429 => AiTranslateFailure.limit,
      404 => AiTranslateFailure.notFound,
      _ => AiTranslateFailure.service,
    }, detail);
  }
}

/// What the model is told. One answer per item, nothing else.
String aiTranslatePrompt({
  required String target,
  required int count,
  String instructions = '',
}) {
  final extra = instructions.trim();
  return [
    'You translate the lettering of comics, manga, manhwa and manhua.',
    'You get one page as JSON: "items" are its speech bubbles and captions '
        'in reading order; "previous_page", when present, is the page '
        'before, for context only.',
    'Translate every item into ${_languageName(target)}, as a professional '
        'scanlation would: natural dialogue that fits the speaker, the same '
        'tone and register, names kept as they are, consistent with the '
        'other items. Read the items together: a sentence may run across '
        'bubbles.',
    'Sound effects get a short equivalent. Leave an item as it is when it '
        'is only a name, number, symbol, watermark or web address, or when '
        'it is no real text: the items were read by OCR, which also picks up '
        'stray letters from the drawings.',
    'Never explain, never add notes, never merge or split items.',
    if (extra.isNotEmpty) 'The reader asks: $extra',
    'Answer with only a JSON array of exactly $count strings, the '
        'translations in the same order as "items".',
  ].join('\n');
}

/// The translations in a model's answer, or null when it is not one string
/// per item. Takes the array out of code fences or a wrapping object.
List<String>? parseTranslations(String content, int count) {
  var text = content.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
  if (fence != null) text = fence.group(1)!.trim();
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    final start = text.indexOf('['), end = text.lastIndexOf(']');
    if (start < 0 || end <= start) return null;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } catch (_) {
      return null;
    }
  }
  if (decoded is Map) {
    decoded = decoded.values.firstWhere(
      (value) => value is List,
      orElse: () => null,
    );
  }
  if (decoded is! List || decoded.length != count) return null;
  return [
    for (final item in decoded)
      item is String
          ? item
          : item is Map && item['text'] is String
          ? item['text'] as String
          : '$item',
  ];
}

String _languageName(String code) {
  final name = translationTargets[code];
  return name == null ? code : '$name ($code)';
}

Object? _json(http.Response response) {
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } catch (_) {
    throw const AiTranslateException(AiTranslateFailure.answer, 'not JSON');
  }
}

String _content(Object? answer) {
  if (answer is Map) {
    final choices = answer['choices'];
    if (choices is List && choices.isNotEmpty) {
      final message = (choices.first as Map?)?['message'];
      final content = message is Map ? message['content'] : null;
      if (content is String) return content;
      // Some services answer in parts.
      if (content is List) {
        return [
          for (final part in content)
            if (part is Map && part['text'] is String) part['text'],
        ].join();
      }
    }
  }
  throw const AiTranslateException(AiTranslateFailure.answer, 'no message');
}

String? _errorMessage(http.Response response) {
  try {
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    final error = json is List && json.isNotEmpty ? json.first : json;
    final inner = error is Map ? error['error'] ?? error : null;
    final message = inner is Map ? inner['message'] : inner;
    if (message is String && message.isNotEmpty) {
      return message.length > 200 ? '${message.substring(0, 200)}…' : message;
    }
  } catch (_) {}
  return 'HTTP ${response.statusCode}';
}

/// How long a "too many requests" asks to wait, at most 30 seconds.
Duration _retryAfter(http.Response response) {
  final header = int.tryParse(response.headers['retry-after'] ?? '');
  final body = RegExp(
    r'"retryDelay"\s*:\s*"(\d+)(?:\.\d+)?s"',
  ).firstMatch(response.body);
  final seconds = header ?? int.tryParse(body?.group(1) ?? '') ?? 5;
  return Duration(seconds: math.max(1, math.min(seconds, 30)));
}

/// Settings › Reader › Translation › Translator: 'apple' or 'ai'.
@riverpod
class PageTranslationEngine extends _$PageTranslationEngine
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.pageTranslationEngine);
}

@riverpod
class AiTranslateProviderChoice extends _$AiTranslateProviderChoice
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.aiTranslateProvider);
}

@riverpod
class AiTranslateBaseUrl extends _$AiTranslateBaseUrl
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.aiTranslateBaseUrl);
}

@riverpod
class AiTranslateModel extends _$AiTranslateModel
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.aiTranslateModel);
}

@riverpod
class AiTranslateInstructions extends _$AiTranslateInstructions
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.aiTranslateInstructions);
}

const _apiKeyName = 'ai_translate_api_key';

/// The person's API key, kept in the keychain on this device only.
@Riverpod(keepAlive: true)
class AiTranslateApiKey extends _$AiTranslateApiKey {
  @override
  Future<String?> build() =>
      readSecureOrAbsent(ref.watch(secureStorageProvider), _apiKeyName);

  Future<void> save(String? key) async {
    final value = key?.trim();
    final storage = ref.read(secureStorageProvider);
    if (value == null || value.isEmpty) {
      await deleteSecure(storage, _apiKeyName);
      state = const AsyncData(null);
    } else {
      await writeSecure(storage, _apiKeyName, value);
      state = AsyncData(value);
    }
  }
}

/// AI Translate as set up, or null while something is missing.
@riverpod
AiTranslateConfig? aiTranslateConfig(Ref ref) {
  final provider = aiProviderById(ref.watch(aiTranslateProviderChoiceProvider));
  final baseUrl = ref.watch(aiTranslateBaseUrlProvider) ?? provider.baseUrl;
  final model = ref.watch(aiTranslateModelProvider);
  final key = ref.watch(aiTranslateApiKeyProvider).value;
  if (baseUrl.trim().isEmpty ||
      model == null ||
      model.trim().isEmpty ||
      key == null ||
      key.isEmpty) {
    return null;
  }
  return AiTranslateConfig(
    provider: provider,
    baseUrl: baseUrl,
    model: model.trim(),
    apiKey: key,
    instructions: ref.watch(aiTranslateInstructionsProvider) ?? '',
  );
}

/// The chosen translator's key is still being read from the keychain, as
/// right after launch. Until then whether it is set up is not known.
@riverpod
bool pageTranslationKeyLoading(Ref ref) {
  bool loading(AsyncValue<String?> key) => key.isLoading && !key.hasValue;
  return switch (ref.watch(pageTranslationEngineProvider)) {
    'ai' => loading(ref.watch(aiTranslateApiKeyProvider)),
    'google' =>
      loading(ref.watch(googleCloudApiKeyProvider)) ||
          (ref.watch(googleCloudTranslatorChoiceProvider) == 'ai' &&
              loading(ref.watch(aiTranslateApiKeyProvider))),
    _ => false,
  };
}

/// The AI Translate pages use: set up and chosen, or null for Apple
/// Translation.
@riverpod
AiTranslateConfig? pageTranslationAi(Ref ref) =>
    switch (ref.watch(pageTranslationEngineProvider)) {
      'ai' => ref.watch(aiTranslateConfigProvider),
      // Google Cloud Vision reads, AI Translate translates.
      'google' when ref.watch(googleCloudTranslatorChoiceProvider) == 'ai' =>
        ref.watch(aiTranslateConfigProvider),
      _ => null,
    };
