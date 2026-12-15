// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../auth/data/secure_credentials_provider.dart';
import 'ai_translate.dart';
import 'page_translation_text.dart';

part 'google_cloud_translate.g.dart';

/// Google Cloud with the person's own API key: Cloud Vision reads the page,
/// Cloud Translation (Basic, v2) translates its bubbles, with Google's
/// Translation LLM when [project] is set. The key is sent in a header,
/// never in an address.
class GoogleCloudConfig {
  const GoogleCloudConfig({required this.apiKey, this.project});

  final String apiKey;

  /// The Google Cloud project that runs Translation LLM; null translates
  /// with the standard model.
  final String? project;

  /// Translation LLM's full name, which Cloud Translation Basic takes as its
  /// model with an API key; null for the standard model.
  String? get llmModel {
    final id = project?.trim();
    if (id == null || id.isEmpty) return null;
    return 'projects/$id/locations/$googleCloudLlmLocation/models/general/'
        'translation-llm';
  }

  /// The same key with the standard model.
  GoogleCloudConfig get standard => GoogleCloudConfig(apiKey: apiKey);

  /// Names the translations this engine makes, for the cache. Never the key.
  String get cacheTag =>
      llmModel == null ? 'gcloud|vision1|translate2' : 'gcloud|vision1|llm1';

  Map<String, String> get headers => {
    'Content-Type': 'application/json; charset=utf-8',
    'X-Goog-Api-Key': apiKey,
    // A key limited to iOS apps only answers requests that name the app.
    'X-Ios-Bundle-Identifier': googleCloudBundleId,
  };
}

/// Kuchie's bundle id, for keys restricted to it in Google Cloud.
const googleCloudBundleId = 'app.kuchie.reader';

/// Where Translation LLM runs.
const googleCloudLlmLocation = 'us-central1';

final _visionUrl = Uri.parse(
  'https://vision.googleapis.com/v1/images:annotate',
);
final _translateUrl = Uri.parse(
  'https://translation.googleapis.com/language/translate/v2',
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
    final slices = <List<TextBlock>>[], spare = <TextBlock>[];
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
            .post(_visionUrl, headers: config.headers, body: body)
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
        slices.add(visionParagraphs(answer, page, tiles[i], spare: spare));
      }
    }
    final blocks = joinSliceSeams(slices);
    addSpareParagraphs(blocks, spare);
    final aspect = page.scaledWidth / math.max(1, page.scaledHeight);
    return GoogleCloudReading(
      blocks: rebuildCjkColumns(rejoinSplitLines(blocks, aspect), aspect),
      language: language,
    );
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
              .post(_translateUrl, headers: config.headers, body: body)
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
/// slice next to it. Whole ones there go to [spare]: the next slice may
/// group the same lines otherwise and leave a line on this side.
List<TextBlock> visionParagraphs(
  Map<Object?, Object?> answer,
  GoogleCloudTiles page,
  GoogleCloudTile tile, {
  List<TextBlock>? spare,
}) {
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
        final centre = tile.top + (box.top + box.bottom) / 2 * scaleY;
        final List<TextBlock> out;
        if (centre >= tile.coreTop && centre < tile.coreBottom) {
          out = blocks;
        } else {
          // Not cut by the slice's edge, where the page runs on.
          final cutTop = tile.top > 0 && box.top <= 2;
          final cutBottom =
              tile.top + tile.height < page.scaledHeight &&
              box.bottom >= pageHeight - 2;
          if (spare == null || cutTop || cutBottom) continue;
          out = spare;
        }
        ui.Rect normalized(ui.Rect r) => ui.Rect.fromLTRB(
          (r.left / pageWidth).clamp(0, 1),
          ((tile.top + r.top * scaleY) / page.scaledHeight).clamp(0, 1),
          (r.right / pageWidth).clamp(0, 1),
          ((tile.top + r.bottom * scaleY) / page.scaledHeight).clamp(0, 1),
        );
        final words = <ui.Rect>[];
        final symbols = <ui.Rect>[];
        final characters = <(String, ui.Rect)>[];
        for (final word in (paragraph['words'] as List?) ?? const []) {
          if (word is! Map) continue;
          if (_box(word['boundingBox']) case final wordBox?) {
            words.add(normalized(wordBox));
          }
          for (final symbol in (word['symbols'] as List?) ?? const []) {
            if (symbol is! Map) continue;
            if (_box(symbol['boundingBox']) case final symbolBox?) {
              symbols.add(symbolBox);
              if (symbol['text'] case final String char) {
                characters.add((char, normalized(symbolBox)));
              }
            }
          }
        }
        // One letter's size, as a share of the page's height: its height,
        // or for a column of CJK text its width.
        final vertical = symbols.length >= 2 && box.height > box.width * 1.8;
        double? letterSize(Iterable<ui.Rect> symbols) {
          final sizes = [
            for (final symbol in symbols)
              vertical
                  ? symbol.width / pageWidth * page.scaledWidth
                  : symbol.height * scaleY,
          ]..sort();
          return sizes.isEmpty
              ? null
              : sizes[sizes.length ~/ 2] / page.scaledHeight;
        }

        // A list (credits, a menu) read as one paragraph: each item keeps
        // its own place, or all of it is lettered as one block.
        final items = vertical ? null : _listItems(paragraph);
        if (items != null) {
          for (final item in items) {
            out.add(
              TextBlock(
                item.text,
                normalized(item.box),
                letters: [for (final w in item.words) normalized(w)],
                symbols: [
                  for (final (c, r) in item.symbols) (c, normalized(r)),
                ],
                letterSize: letterSize(item.symbols.map((s) => s.$2)),
              ),
            );
          }
          continue;
        }
        out.add(
          TextBlock(
            text,
            normalized(box),
            letters: words,
            symbols: characters,
            letterSize: letterSize(symbols),
          ),
        );
      }
    }
  }
  return blocks;
}

/// The blocks of a page's slices, top to bottom, with a bubble the seam
/// cut read once: slice A reads its upper lines and slice B the rest, the
/// lines both saw repeated. Overlapping blocks of neighbouring slices are
/// joined where one's text ends as the other's begins; one whose text the
/// other holds, or that the other covers nearly whole, is dropped.
List<TextBlock> joinSliceSeams(List<List<TextBlock>> slices) {
  final out = <TextBlock?>[];
  var previous = <int>[];
  for (final slice in slices) {
    final current = <int>[];
    for (final read in slice) {
      TextBlock? block = read;
      int? at;
      for (final i in previous) {
        final other = out[i];
        if (other == null || block == null) continue;
        if (!_overlaps(other.rect, block.rect)) continue;
        final joined = _joinSeam(other, block);
        if (joined == null) continue;
        out[i] = null;
        at ??= i;
        block = identical(joined, other) ? null : joined;
        if (block == null) {
          // The earlier block holds this one: it stays where it was.
          out[i] = other;
          at = null;
        }
      }
      if (block == null) continue;
      if (at != null) {
        out[at] = block;
        current.add(at);
      } else {
        out.add(block);
        current.add(out.length - 1);
      }
    }
    previous = current;
  }
  return [for (final block in out) ?block];
}

bool _overlaps(ui.Rect a, ui.Rect b) {
  final common = a.intersect(b);
  return common.width > 0 && common.height > 0;
}

/// [upper] and [lower] as one block, [upper] itself when it holds [lower],
/// or null when they are two texts.
TextBlock? _joinSeam(TextBlock upper, TextBlock lower) {
  final a = _seamTokens(upper.text), b = _seamTokens(lower.text);
  if (b.isNotEmpty && _holds(a, b)) return upper;
  if (a.isNotEmpty && _holds(b, a)) return lower;
  // The longest run that ends [upper] and begins [lower].
  for (var k = math.min(a.length, b.length); k > 0; k--) {
    var same = true, weight = 0;
    for (var j = 0; j < k && same; j++) {
      same = a[a.length - k + j].norm == b[j].norm;
      weight += a[a.length - k + j].weight;
    }
    if (!same || weight < 6) continue;
    final rest = lower.text.substring(b[k - 1].end).trimLeft();
    final cjk = rest.isNotEmpty && _cjk.hasMatch(rest[0]);
    return _merged(
      upper,
      lower,
      rest.isEmpty ? upper.text : '${upper.text}${cjk ? '' : ' '}$rest',
    );
  }
  // Read differently but the same place: the fuller text stays.
  final common = upper.rect.intersect(lower.rect);
  final smaller = math.min(
    upper.rect.width * upper.rect.height,
    lower.rect.width * lower.rect.height,
  );
  if (common.width * common.height > smaller * 0.6) {
    final weightA = a.fold(0, (sum, t) => sum + t.weight);
    final weightB = b.fold(0, (sum, t) => sum + t.weight);
    return weightA >= weightB ? upper : lower;
  }
  return null;
}

/// Whether [tokens] runs, whole and in order, inside [outer].
bool _holds(
  List<({String norm, int end, int weight})> outer,
  List<({String norm, int end, int weight})> tokens,
) {
  for (var start = 0; start + tokens.length <= outer.length; start++) {
    var same = true;
    for (var j = 0; j < tokens.length && same; j++) {
      same = outer[start + j].norm == tokens[j].norm;
    }
    if (same) return true;
  }
  return false;
}

TextBlock _merged(TextBlock upper, TextBlock lower, String text) {
  bool repeated(ui.Rect r, Iterable<ui.Rect> kept) => kept.any((k) {
    final common = k.intersect(r);
    return common.width > 0 &&
        common.height > 0 &&
        common.width * common.height > r.width * r.height * 0.5;
  });
  return TextBlock(
    text,
    upper.rect.expandToInclude(lower.rect),
    letters: [
      ...upper.letters,
      for (final r in lower.letters)
        if (!repeated(r, upper.letters)) r,
    ],
    symbols: [
      ...upper.symbols,
      for (final (c, r) in lower.symbols)
        if (!repeated(r, upper.symbols.map((s) => s.$2))) (c, r),
    ],
    letterSize: upper.letterSize ?? lower.letterSize,
    vertical: upper.vertical ?? lower.vertical,
  );
}

final _cjk = RegExp(r'[぀-ヿ㐀-鿿豈-﫿가-힯]');
final _seamToken = RegExp(
  r'[぀-ヿ㐀-鿿豈-﫿가-힯]|'
  r'[^\s぀-ヿ㐀-鿿豈-﫿가-힯]+',
);
final _notLetter = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// [text]'s words (each CJK character one), lower case without marks, with
/// where each ends in [text]; a CJK character weighs as two letters.
List<({String norm, int end, int weight})> _seamTokens(String text) => [
  for (final match in _seamToken.allMatches(text))
    if (match.group(0)!.toLowerCase().replaceAll(_notLetter, '') case final norm
        when norm.isNotEmpty)
      (
        norm: norm,
        end: match.end,
        weight: _cjk.hasMatch(norm) ? 2 : norm.length,
      ),
];

/// Adds to [blocks] the [spare] paragraphs of slice overlaps that no block
/// covers yet, in place by their top: a line one slice grouped with the
/// next and the other slice read on its own is kept, a repeat is not.
void addSpareParagraphs(List<TextBlock> blocks, List<TextBlock> spare) {
  for (final extra in spare) {
    final r = extra.rect;
    final covered = blocks.any((b) {
      final common = b.rect.intersect(r);
      if (common.width <= 0 || common.height <= 0) return false;
      final smaller = math.min(
        b.rect.width * b.rect.height,
        r.width * r.height,
      );
      return common.width * common.height > smaller * 0.2;
    });
    if (covered) continue;
    final at = blocks.indexWhere((b) => b.rect.top > r.top);
    blocks.insert(at < 0 ? blocks.length : at, extra);
  }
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

/// Part of a paragraph: its text, box, words' boxes and characters, in the
/// image's pixels.
class _Piece {
  _Piece(this.row);

  final int row;
  final text = StringBuffer();
  final words = <ui.Rect>[];
  final symbols = <(String, ui.Rect)>[];

  ui.Rect get box => words.reduce((a, b) => a.expandToInclude(b));

  /// A letter's height: the middle one.
  double get size {
    final heights = [for (final (_, r) in symbols) r.height]..sort();
    if (heights.isEmpty) return box.height * 0.7;
    return heights[heights.length ~/ 2];
  }
}

/// The items of a [paragraph] laid out as a list or table, each to be
/// translated and lettered in its own place; null for one text (most
/// paragraphs). Items are parts of lines far apart from the rest of the line
/// (a name across from its title) and runs of lines with a gap of more than
/// a letter, or letters of quite another size, between them.
List<
  ({
    String text,
    ui.Rect box,
    List<ui.Rect> words,
    List<(String, ui.Rect)> symbols,
  })
>?
_listItems(Map<Object?, Object?> paragraph) {
  // Lines, as Vision broke them; each word with its box.
  final lines = <List<(_Piece, String)>>[[]];
  for (final word in (paragraph['words'] as List?) ?? const []) {
    if (word is! Map) continue;
    final box = _box(word['boundingBox']);
    if (box == null) return null;
    final piece = _Piece(lines.length - 1)..words.add(box);
    var after = '';
    for (final symbol in (word['symbols'] as List?) ?? const []) {
      if (symbol is! Map) continue;
      final char = symbol['text'];
      if (char is! String) continue;
      piece.text.write(char);
      if (_box(symbol['boundingBox']) case final r?) {
        piece.symbols.add((char, r));
      }
      final property = symbol['property'];
      final detected = property is Map ? property['detectedBreak'] : null;
      after = switch (detected is Map ? detected['type'] : null) {
        'SPACE' || 'SURE_SPACE' => ' ',
        'EOL_SURE_SPACE' || 'LINE_BREAK' || 'HYPHEN' => '\n',
        _ => '',
      };
    }
    if (piece.text.isEmpty) continue;
    lines.last.add((piece, after));
    if (after == '\n') lines.add([]);
  }
  // Each line cut where its words are far apart. [row] numbers the rows
  // pieces sit on: pieces of one row are never one item.
  final pieces = <_Piece>[];
  var row = -1;
  for (var l = 0; l < lines.length; l++) {
    final line = lines[l];
    if (line.isEmpty) continue;
    final heights = [for (final (w, _) in line) w.size]..sort();
    final letter = heights[heights.length ~/ 2];
    // The line's narrowest space between words: a gap many times wider is
    // a gutter between two columns Vision read as one line.
    var narrowest = double.infinity;
    for (var k = 1; k < line.length; k++) {
      final gap =
          line[k].$1.words.single.left - line[k - 1].$1.words.single.right;
      if (gap >= 0 && gap < narrowest) narrowest = gap;
    }
    _Piece? current;
    ui.Rect? last;
    row++;
    // What Vision put after the last word: a space, or nothing.
    var space = '';
    for (final (word, after) in line) {
      final box = word.words.single;
      final gap = last == null ? 0.0 : box.left - last.right;
      // Vision may run on past a line's end, into the next bubble's text
      // or its own next line: a word back to the left, or on another row,
      // starts a row of its own.
      final turned =
          last != null &&
          (box.left < last.left ||
              (box.center.dy - last.center.dy).abs() > letter);
      if (turned) row++;
      if (current == null ||
          last == null ||
          turned ||
          gap > letter * 2 ||
          (gap > letter * 0.8 && gap > math.max(narrowest, 1) * 4)) {
        current = _Piece(row);
        pieces.add(current);
      } else {
        current.text.write(space);
      }
      current.text.write(word.text.toString());
      current.words.add(box);
      current.symbols.addAll(word.symbols);
      last = box;
      space = after == '' ? '' : ' ';
    }
  }
  if (pieces.length < 2) return null;
  // Pieces stacked close, at about one size, are one item.
  final parent = List<int>.generate(pieces.length, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (var i = 0; i < pieces.length; i++) {
    for (var j = i + 1; j < pieces.length; j++) {
      final a = pieces[i], b = pieces[j];
      if (a.row == b.row) continue;
      final ra = a.box, rb = b.box;
      final small = math.min(a.size, b.size);
      final overlap = math.min(ra.right, rb.right) - math.max(ra.left, rb.left);
      final gap = math.max(ra.top, rb.top) - math.min(ra.bottom, rb.bottom);
      if (overlap > 0.15 * math.min(ra.width, rb.width) &&
          gap < small &&
          math.max(a.size, b.size) < small * 1.8) {
        parent[find(i)] = find(j);
      }
    }
  }
  final groups = <int, List<_Piece>>{};
  for (var i = 0; i < pieces.length; i++) {
    (groups[find(i)] ??= []).add(pieces[i]);
  }
  if (groups.length < 2) return null;
  return [
    for (final group in groups.values)
      (
        text: group.map((p) => p.text.toString().trim()).join('\n'),
        box: group.map((p) => p.box).reduce((a, b) => a.expandToInclude(b)),
        words: [for (final p in group) ...p.words],
        symbols: [for (final p in group) ...p.symbols],
      ),
  ];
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

/// Google Cloud as set up, or null without a key.
@riverpod
GoogleCloudConfig? googleCloudConfig(Ref ref) {
  final key = ref.watch(googleCloudApiKeyProvider).value;
  if (key == null || key.isEmpty) return null;
  final llm = ref.watch(googleCloudTranslatorChoiceProvider) == 'llm';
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
