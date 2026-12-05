// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../auth/data/secure_credentials_provider.dart';
import 'ai_translate.dart';
import 'page_translation_text.dart';

part 'google_cloud_translate.g.dart';

/// Google Cloud: Cloud Vision reads the page, Cloud Translation (Basic, v2)
/// translates its bubbles, with Google's Translation LLM when [project] is
/// set. With the person's own key, sent in a header and never in an
/// address, or through Kuchie's free translation ([GoogleCloudConfig.free]).
class GoogleCloudConfig {
  const GoogleCloudConfig({required this.apiKey, this.project}) : device = null;

  /// Kuchie's free translation: its server holds the key, counts each
  /// [device]'s daily use and runs Translation LLM ([llm]) in its own
  /// project.
  const GoogleCloudConfig.free({required String this.device, bool llm = false})
    : apiKey = '',
      project = llm ? _freeLlm : null;

  /// What the free server takes as "Translation LLM in my project".
  static const _freeLlm = 'translation-llm';

  final String apiKey;

  /// The Google Cloud project that runs Translation LLM; null translates
  /// with the standard model.
  final String? project;

  /// This device's random id, for the free server's limits.
  final String? device;

  bool get free => device != null;

  /// Translation LLM's full name, which Cloud Translation Basic takes as its
  /// model with an API key; null for the standard model.
  String? get llmModel {
    final id = project?.trim();
    if (id == null || id.isEmpty) return null;
    if (free) return _freeLlm;
    return 'projects/$id/locations/$googleCloudLlmLocation/models/general/'
        'translation-llm';
  }

  /// The same key with the standard model.
  GoogleCloudConfig get standard => free
      ? GoogleCloudConfig.free(device: device!)
      : GoogleCloudConfig(apiKey: apiKey);

  /// Names the translations this engine makes, for the cache. Never the key.
  /// The free server gives what the same model gives with a key.
  String get cacheTag =>
      llmModel == null ? 'gcloud|vision1|translate2' : 'gcloud|vision1|llm1';

  Uri get visionUrl =>
      free ? Uri.parse('$kuchieFreeTranslateUrl$_visionPath') : _visionUrl;

  Uri get translateUrl => free
      ? Uri.parse('$kuchieFreeTranslateUrl$_translatePath')
      : _translateUrl;

  Map<String, String> get headers => {
    'Content-Type': 'application/json; charset=utf-8',
    if (device case final device?)
      'X-Kuchie-Device': device
    else ...{
      'X-Goog-Api-Key': apiKey,
      // A key limited to iOS apps only answers requests that name the app.
      'X-Ios-Bundle-Identifier': googleCloudBundleId,
    },
  };
}

/// Kuchie's free translation server (tools/free-translate); empty hides the
/// free choice.
const kuchieFreeTranslateUrl = String.fromEnvironment(
  'KUCHIE_FREE_TRANSLATE_URL',
);

/// Kuchie's bundle id, for keys restricted to it in Google Cloud.
const googleCloudBundleId = 'app.kuchie.reader';

/// Where Translation LLM runs.
const googleCloudLlmLocation = 'us-central1';

const _visionPath = '/v1/images:annotate';
const _translatePath = '/language/translate/v2';
final _visionUrl = Uri.parse('https://vision.googleapis.com$_visionPath');
final _translateUrl = Uri.parse(
  'https://translation.googleapis.com$_translatePath',
);

/// A page made ready for Cloud Vision: JPEG slices of its width, top to
/// bottom, in a space scaled to at most [GoogleCloudTiles.maxWidth] wide.
class GoogleCloudTiles {
  const GoogleCloudTiles({
    required this.width,
    required this.height,
    required this.scaledWidth,
    required this.scaledHeight,
    required this.tiles,
  });

  /// Wider pages are scaled down: Vision reads lettering well at this
  /// width, and the upload stays small.
  static const maxWidth = 2000;

  /// The image as drawn, in pixels.
  final int width, height;
  final int scaledWidth, scaledHeight;
  final List<GoogleCloudTile> tiles;
}

class GoogleCloudTile {
  const GoogleCloudTile({
    required this.jpeg,
    required this.top,
    required this.height,
    required this.coreTop,
    required this.coreBottom,
  });

  final Uint8List jpeg;

  /// Where the slice sits, in the scaled page.
  final int top, height;

  /// A block whose centre falls between these belongs to this slice, so a
  /// bubble on a seam between two slices is read once.
  final int coreTop, coreBottom;
}

/// What [prepareGoogleCloudTiles] reads: the pixels already decoded, or an
/// image file's bytes.
class GoogleCloudImage {
  const GoogleCloudImage.pixels(
    Uint8List this.rgba, {
    required this.width,
    required this.height,
    required this.maxPixels,
  }) : encoded = null;

  const GoogleCloudImage.encoded(
    Uint8List this.encoded, {
    required this.maxPixels,
  }) : rgba = null,
       width = 0,
       height = 0;

  final Uint8List? rgba;
  final Uint8List? encoded;
  final int width, height;

  /// Larger images are not read: decoding them takes too much memory.
  final int maxPixels;
}

/// Runs in a background isolate: decodes, scales and slices a page into
/// JPEGs. Long strips (webtoons) are cut in overlapping slices, as the
/// device's own reader does: Vision scales a whole strip down until its
/// lettering is too small to read. Null when the image cannot be read.
GoogleCloudTiles? prepareGoogleCloudTiles(GoogleCloudImage input) {
  img.Image? image;
  if (input.rgba case final rgba?) {
    if (input.width * input.height > input.maxPixels) return null;
    image = img.Image.fromBytes(
      width: input.width,
      height: input.height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
    );
  } else if (input.encoded case final bytes?) {
    try {
      final decoder = img.findDecoderForData(bytes);
      final info = decoder?.startDecode(bytes);
      if (decoder == null || info == null) return null;
      if (info.width * info.height > input.maxPixels) return null;
      image = decoder.decode(bytes, frame: 0);
    } catch (_) {
      // A broken or unknown file is not sent.
      return null;
    }
  }
  if (image == null || image.width == 0 || image.height == 0) return null;
  final width = image.width, height = image.height;
  if (width > GoogleCloudTiles.maxWidth) {
    image = img.copyResize(
      image,
      width: GoogleCloudTiles.maxWidth,
      interpolation: img.Interpolation.average,
    );
  }
  final w = image.width, h = image.height;
  final tileHeight = math.max(w * 3 ~/ 2, 1);
  final tiles = <GoogleCloudTile>[];
  if (h <= tileHeight * 4 ~/ 3) {
    tiles.add(
      GoogleCloudTile(
        jpeg: img.encodeJpg(image, quality: 85),
        top: 0,
        height: h,
        coreTop: 0,
        coreBottom: h,
      ),
    );
  } else {
    final overlap = w ~/ 2;
    var top = 0;
    while (top < h) {
      final bottom = math.min(top + tileHeight, h);
      tiles.add(
        GoogleCloudTile(
          jpeg: img.encodeJpg(
            img.copyCrop(image, x: 0, y: top, width: w, height: bottom - top),
            quality: 85,
          ),
          top: top,
          height: bottom - top,
          coreTop: top == 0 ? 0 : top + overlap ~/ 2,
          coreBottom: bottom == h ? h : bottom - overlap ~/ 2,
        ),
      );
      if (bottom == h) break;
      top = bottom - overlap;
    }
  }
  return GoogleCloudTiles(
    width: width,
    height: height,
    scaledWidth: w,
    scaledHeight: h,
    tiles: tiles,
  );
}

/// Text read by Cloud Vision: paragraphs with boxes normalized to the page.
class GoogleCloudReading {
  const GoogleCloudReading({required this.blocks, required this.language});

  final List<TextBlock> blocks;
  final String? language;
}

class GoogleCloudTranslator {
  GoogleCloudTranslator({
    http.Client? client,
    Future<void> Function(Duration)? wait,
  }) : _client = client,
       _wait = wait ?? Future<void>.delayed;

  http.Client? _client;
  final Future<void> Function(Duration) _wait;

  http.Client get _http => _client ??= http.Client();

  /// Vision takes at most 16 images per request.
  static const _imagesPerRequest = 16;

  /// Translation takes at most 128 texts per request.
  static const _textsPerRequest = 100;

  static const _timeout = Duration(seconds: 60);

  /// Reads the lettering on [page]'s slices, in reading order per slice.
  Future<GoogleCloudReading> read(
    GoogleCloudTiles page, {
    required GoogleCloudConfig config,
    String? languageHint,
  }) async {
    final blocks = <TextBlock>[];
    String? language;
    for (var start = 0; start < page.tiles.length; start += _imagesPerRequest) {
      final tiles = page.tiles.sublist(
        start,
        math.min(start + _imagesPerRequest, page.tiles.length),
      );
      final body = jsonEncode({
        'requests': [
          for (final tile in tiles)
            {
              'image': {'content': base64Encode(tile.jpeg)},
              'features': [
                {'type': 'DOCUMENT_TEXT_DETECTION'},
              ],
              if (languageHint != null)
                'imageContext': {
                  'languageHints': [googleCloudLanguage(languageHint)],
                },
            },
        ],
      });
      final response = await sendWithLimitRetries(
        () => _http
            .post(config.visionUrl, headers: config.headers, body: body)
            .timeout(_timeout),
        wait: _wait,
      );
      final answers = _json(response);
      final list = answers is Map ? answers['responses'] : null;
      if (list is! List || list.length != tiles.length) {
        throw const AiTranslateException(
          AiTranslateFailure.answer,
          'Cloud Vision gave no answer per image',
        );
      }
      for (var i = 0; i < tiles.length; i++) {
        final answer = list[i];
        if (answer is! Map) continue;
        if (answer['error'] case final Map error) {
          throw AiTranslateException(
            AiTranslateFailure.service,
            '${error['message'] ?? 'Cloud Vision failed'}',
          );
        }
        language ??= _language(answer);
        blocks.addAll(visionParagraphs(answer, page, tiles[i]));
      }
    }
    return GoogleCloudReading(blocks: blocks, language: language);
  }

  /// [texts] translated into [target]; [source] null lets Google detect it.
  Future<List<String>> translate(
    List<String> texts, {
    required GoogleCloudConfig config,
    required String? source,
    required String target,
    bool fallBack = true,
  }) async {
    // Translation LLM reads a page's lines as one text, so each line is
    // translated knowing the others (who speaks, what came before).
    if (config.llmModel != null &&
        texts.length > 1 &&
        texts.every((t) => !t.contains('\n') && t.trim().isNotEmpty)) {
      try {
        final page = await _translate(
          [texts.join('\n')],
          config: config,
          source: source,
          target: target,
        );
        final lines = page.single
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        if (lines.length == texts.length) return lines;
        // Lines merged or split: each on its own instead.
      } on AiTranslateException catch (error) {
        if (!fallBack || !_modelRefused(error)) rethrow;
        return _translate(
          texts,
          config: config.standard,
          source: source,
          target: target,
        );
      }
    }
    try {
      return await _translate(
        texts,
        config: config,
        source: source,
        target: target,
      );
    } on AiTranslateException catch (error) {
      // Translation LLM unavailable for this project: pages keep being
      // translated with the standard model. The setup's Test says why.
      if (config.llmModel == null || !fallBack || !_modelRefused(error)) {
        rethrow;
      }
      return _translate(
        texts,
        config: config.standard,
        source: source,
        target: target,
      );
    }
  }

  /// A refusal of the model or project, not of the key or the quota.
  static bool _modelRefused(AiTranslateException error) =>
      error.failure == AiTranslateFailure.notFound ||
      error.failure == AiTranslateFailure.service;

  Future<List<String>> _translate(
    List<String> texts, {
    required GoogleCloudConfig config,
    required String? source,
    required String target,
  }) async {
    final out = <String>[];
    for (var start = 0; start < texts.length; start += _textsPerRequest) {
      final chunk = texts.sublist(
        start,
        math.min(start + _textsPerRequest, texts.length),
      );
      final body = jsonEncode({
        'q': chunk,
        'target': googleCloudLanguage(target),
        if (source != null) 'source': googleCloudLanguage(source),
        'format': 'text',
        'model': ?config.llmModel,
      });
      http.Response response;
      try {
        response = await sendWithLimitRetries(
          () => _http
              .post(config.translateUrl, headers: config.headers, body: body)
              .timeout(_timeout),
          wait: _wait,
        );
      } on AiTranslateException catch (error) {
        // A source language Google does not take: let it detect instead.
        final detail = (error.detail ?? '').toLowerCase();
        if (source == null ||
            error.failure != AiTranslateFailure.service ||
            !(detail.contains('language') || detail.contains('invalid'))) {
          rethrow;
        }
        return _translate(texts, config: config, source: null, target: target);
      }
      final json = _json(response);
      final data = json is Map ? json['data'] : null;
      final list = data is Map ? data['translations'] : null;
      if (list is! List || list.length != chunk.length) {
        throw const AiTranslateException(
          AiTranslateFailure.answer,
          'Cloud Translation gave no answer per text',
        );
      }
      for (final item in list) {
        final text = item is Map ? item['translatedText'] : null;
        out.add(text is String ? text : '');
      }
    }
    return out;
  }

  /// Checks that the key reaches both services: Vision reads a blank image
  /// (one unit of its free monthly quota) and Translation [sample].
  /// With [translate] false only Vision is checked (AI Translate
  /// translates) and the result is empty.
  Future<List<String>> test({
    required GoogleCloudConfig config,
    required List<String> sample,
    required String target,
    bool translate = true,
  }) async {
    final blank = img.Image(width: 64, height: 32)
      ..clear(img.ColorRgb8(255, 255, 255));
    final jpeg = img.encodeJpg(blank, quality: 80);
    try {
      await read(
        GoogleCloudTiles(
          width: 64,
          height: 32,
          scaledWidth: 64,
          scaledHeight: 32,
          tiles: [
            GoogleCloudTile(
              jpeg: jpeg,
              top: 0,
              height: 32,
              coreTop: 0,
              coreBottom: 32,
            ),
          ],
        ),
        config: config,
      );
    } on AiTranslateException catch (error) {
      throw GoogleCloudServiceException('Cloud Vision', error);
    }
    if (!translate) return const [];
    try {
      return await this.translate(
        sample,
        config: config,
        source: null,
        target: target,
        fallBack: false,
      );
    } on AiTranslateException catch (error) {
      throw GoogleCloudServiceException(
        config.llmModel == null ? 'Cloud Translation' : 'Translation LLM',
        error,
      );
    }
  }

  void close() {
    _client?.close();
    _client = null;
  }
}

/// Which of the two services refused, for the setup's Test.
class GoogleCloudServiceException implements Exception {
  const GoogleCloudServiceException(this.service, this.error);

  final String service;
  final AiTranslateException error;

  @override
  String toString() => '$service: $error';
}

/// Cloud Vision's paragraphs on [tile], as blocks normalized to the whole
/// page; those whose centre lies in the slice's overlap are left to the
/// slice next to it.
List<TextBlock> visionParagraphs(
  Map<Object?, Object?> answer,
  GoogleCloudTiles page,
  GoogleCloudTile tile,
) {
  final full = answer['fullTextAnnotation'];
  final pages = full is Map ? full['pages'] : null;
  if (pages is! List) return const [];
  final blocks = <TextBlock>[];
  for (final visionPage in pages) {
    if (visionPage is! Map) continue;
    final pageWidth = (visionPage['width'] as num?)?.toDouble() ?? 0;
    final pageHeight = (visionPage['height'] as num?)?.toDouble() ?? 0;
    if (pageWidth <= 0 || pageHeight <= 0) continue;
    for (final block in (visionPage['blocks'] as List?) ?? const []) {
      if (block is! Map) continue;
      for (final paragraph in (block['paragraphs'] as List?) ?? const []) {
        if (paragraph is! Map) continue;
        final text = _paragraphText(paragraph).trim();
        final box = _box(paragraph['boundingBox']);
        if (text.isEmpty || box == null) continue;
        // Into the scaled page's pixels.
        final scaleY = tile.height / pageHeight;
        final top = tile.top + box.top * scaleY;
        final bottom = tile.top + box.bottom * scaleY;
        final centre = (top + bottom) / 2;
        if (centre < tile.coreTop || centre >= tile.coreBottom) continue;
        final left = box.left / pageWidth, right = box.right / pageWidth;
        blocks.add(
          TextBlock(
            text,
            ui.Rect.fromLTRB(
              left.clamp(0, 1),
              (top / page.scaledHeight).clamp(0, 1),
              right.clamp(0, 1),
              (bottom / page.scaledHeight).clamp(0, 1),
            ),
          ),
        );
      }
    }
  }
  return blocks;
}

/// The paragraph's letters, with Vision's spaces and line breaks.
String _paragraphText(Map<Object?, Object?> paragraph) {
  final out = StringBuffer();
  for (final word in (paragraph['words'] as List?) ?? const []) {
    if (word is! Map) continue;
    for (final symbol in (word['symbols'] as List?) ?? const []) {
      if (symbol is! Map) continue;
      out.write(symbol['text'] ?? '');
      final property = symbol['property'];
      final detected = property is Map ? property['detectedBreak'] : null;
      final type = detected is Map ? detected['type'] : null;
      switch (type) {
        case 'SPACE' || 'SURE_SPACE':
          out.write(' ');
        case 'EOL_SURE_SPACE' || 'LINE_BREAK' || 'HYPHEN':
          out.write('\n');
      }
    }
  }
  return out.toString();
}

ui.Rect? _box(Object? box) {
  final vertices = box is Map ? box['vertices'] : null;
  if (vertices is! List || vertices.isEmpty) return null;
  double? left, top, right, bottom;
  for (final vertex in vertices) {
    if (vertex is! Map) continue;
    // Vision leaves out a coordinate that is 0.
    final x = (vertex['x'] as num?)?.toDouble() ?? 0;
    final y = (vertex['y'] as num?)?.toDouble() ?? 0;
    left = left == null ? x : math.min(left, x);
    right = right == null ? x : math.max(right, x);
    top = top == null ? y : math.min(top, y);
    bottom = bottom == null ? y : math.max(bottom, y);
  }
  if (left == null || top == null || right == null || bottom == null) {
    return null;
  }
  if (right <= left || bottom <= top) return null;
  return ui.Rect.fromLTRB(left, top, right, bottom);
}

String? _language(Map<Object?, Object?> answer) {
  final annotations = answer['textAnnotations'];
  if (annotations is List && annotations.isNotEmpty) {
    final first = annotations.first;
    if (first is Map && first['locale'] is String) {
      return first['locale'] as String;
    }
  }
  final full = answer['fullTextAnnotation'];
  final pages = full is Map ? full['pages'] : null;
  if (pages is List && pages.isNotEmpty && pages.first is Map) {
    final property = (pages.first as Map)['property'];
    final languages = property is Map ? property['detectedLanguages'] : null;
    if (languages is List && languages.isNotEmpty && languages.first is Map) {
      return (languages.first as Map)['languageCode'] as String?;
    }
  }
  return null;
}

/// Kuchie's language codes as Cloud Translation names them.
String googleCloudLanguage(String code) => switch (translationLanguage(code)) {
  'zh-Hans' => 'zh-CN',
  'zh-Hant' => 'zh-TW',
  'pt-BR' => 'pt',
  final other => other,
};

Object? _json(http.Response response) {
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } catch (_) {
    throw const AiTranslateException(AiTranslateFailure.answer, 'not JSON');
  }
}

const _apiKeyName = 'google_cloud_api_key';

/// The person's Google Cloud API key, kept in the keychain on this device.
@Riverpod(keepAlive: true)
class GoogleCloudApiKey extends _$GoogleCloudApiKey {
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

/// What translates after Cloud Vision reads: 'nmt' (Cloud Translation,
/// also when unset), 'llm' (Translation LLM) or 'ai' (AI Translate).
@riverpod
class GoogleCloudTranslatorChoice extends _$GoogleCloudTranslatorChoice
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.googleCloudTranslator);
}

/// The Google Cloud project Translation LLM runs in.
@riverpod
class GoogleCloudProject extends _$GoogleCloudProject
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.googleCloudProject);
}

/// 'free' (Kuchie's free translation) or 'own' (the person's key, also
/// when unset).
@riverpod
class GoogleCloudKeySource extends _$GoogleCloudKeySource
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.googleCloudKeySource);
}

/// The last day of Kuchie's free translation, or null when it does not run.
/// Answers at once from what its server last said, and asks it again once
/// per launch in the background.
@Riverpod(keepAlive: true)
class KuchieFreeTranslation extends _$KuchieFreeTranslation {
  @override
  DateTime? build() {
    if (kuchieFreeTranslateUrl.isEmpty) return null;
    final prefs = ref.watch(sharedPreferencesProvider);
    unawaited(Future.microtask(refresh));
    return kuchieFreeActiveUntil(
      prefs.getString(DBKeys.kuchieFreeUntil.name),
      DateTime.now(),
    );
  }

  bool _asked = false;

  Future<void> refresh() async {
    if (_asked) return;
    _asked = true;
    final client = http.Client();
    try {
      final response = await client
          .get(Uri.parse('$kuchieFreeTranslateUrl/status'))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      final until = json is Map && json['active'] == true
          ? json['until']
          : null;
      final value = until is String ? until : '';
      await ref
          .read(sharedPreferencesProvider)
          .setString(DBKeys.kuchieFreeUntil.name, value);
      state = kuchieFreeActiveUntil(value, DateTime.now());
    } catch (_) {
      // Offline: what the server last said stands.
      _asked = false;
    } finally {
      client.close();
    }
  }
}

/// [until] (yyyy-mm-dd, the last free day) when [now] is on or before it.
DateTime? kuchieFreeActiveUntil(String? until, DateTime now) {
  final day = until == null || until.isEmpty ? null : DateTime.tryParse(until);
  if (day == null) return null;
  final today = DateTime(now.year, now.month, now.day);
  return today.isAfter(DateTime(day.year, day.month, day.day)) ? null : day;
}

/// This device's random id for the free server's daily limits; nothing
/// else about the person or device.
String kuchieFreeDevice(SharedPreferences prefs) {
  final saved = prefs.getString(DBKeys.kuchieFreeDevice.name);
  if (saved != null && RegExp(r'^[0-9a-f]{32}$').hasMatch(saved)) {
    return saved;
  }
  final random = math.Random.secure();
  final id = [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
  unawaited(prefs.setString(DBKeys.kuchieFreeDevice.name, id));
  return id;
}

/// Google Cloud as set up, or null without a key or free translation.
@riverpod
GoogleCloudConfig? googleCloudConfig(Ref ref) {
  final key = ref.watch(googleCloudApiKeyProvider).value;
  final hasKey = key != null && key.isNotEmpty;
  // After the free period, a saved key takes over.
  final llm = ref.watch(googleCloudTranslatorChoiceProvider) == 'llm';
  if (ref.watch(googleCloudKeySourceProvider) == 'free' &&
      ref.watch(kuchieFreeTranslationProvider) != null) {
    return GoogleCloudConfig.free(
      device: kuchieFreeDevice(ref.watch(sharedPreferencesProvider)),
      llm: llm,
    );
  }
  if (!hasKey) return null;
  return GoogleCloudConfig(
    apiKey: key,
    project: llm ? ref.watch(googleCloudProjectProvider) : null,
  );
}

/// Google Cloud when it is the chosen translator and set up.
@riverpod
GoogleCloudConfig? pageTranslationGoogle(Ref ref) =>
    ref.watch(pageTranslationEngineProvider) == 'google'
    ? ref.watch(googleCloudConfigProvider)
    : null;
