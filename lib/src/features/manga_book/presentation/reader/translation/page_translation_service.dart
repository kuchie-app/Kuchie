// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../utils/page_cache_names.dart';
import '../../../../../utils/platform/device_channel.dart';
import '../../../../../utils/platform/platform_runtime.dart';
import 'ai_translate.dart';
import 'google_cloud_translate.dart';
import 'page_translation_bubbles.dart';
import 'page_translation_text.dart';
import 'qa_trace.dart';

part 'page_translation_service.g.dart';

/// What the device can do: read text (`ocr`: documents, text, legacy or
/// none) and translate on the device.
class PageTranslationCapabilities {
  const PageTranslationCapabilities({
    required this.ocr,
    required this.translate,
  });

  static const none = PageTranslationCapabilities(
    ocr: 'none',
    translate: false,
  );

  final String ocr;
  final bool translate;

  bool get available => ocr != 'none' && translate;

  /// iOS 16–17 cannot read vertical Japanese.
  bool get readsVertical => ocr == 'documents' || ocr == 'text';
}

class RecognizedPage {
  const RecognizedPage({
    required this.blocks,
    required this.language,
    required this.paragraphs,
    required this.size,
  });

  final List<TextBlock> blocks;
  final String? language;
  final bool paragraphs;

  /// The image read, in pixels.
  final ui.Size size;
}

/// What [start] gives for [key], or the work still running for it in
/// [running]: one that gave up waiting leaves the work to the next.
Future<V> joinRunning<K, V>(
  Map<K, Future<V>> running,
  K key,
  Future<V> Function() start,
) => running[key] ??= start().whenComplete(() {
  // Not `=> remove`: that hands back this very future to wait for.
  running.remove(key);
});

/// Work run one at a time, each after the one before has finished, or
/// after [wait] when that one never does. A reading on the device cannot be
/// stopped: one given up on goes on, and a second beside it only split the
/// device between them, so neither was done in time (three at once on a
/// tall webtoon in the Simulator).
class OneAtATime {
  OneAtATime({this.wait = const Duration(minutes: 5)});

  final Duration wait;
  Future<void> _last = Future.value();

  Future<T> run<T>(Future<T> Function() work) async {
    final before = _last;
    final done = Completer<void>();
    _last = done.future;
    try {
      await before.timeout(wait, onTimeout: () {});
      return await work();
    } finally {
      done.complete();
    }
  }
}

/// The page the device's own reader answered with. A long strip comes back in
/// slices, each block tagged with its own; a bubble two slices read in part
/// is joined into one. A block may carry its words' boxes ("g"), for clean
/// translation to erase around, and say that it is set in columns ("v").
@visibleForTesting
RecognizedPage recognizedPageOf(Map<String, Object?>? map) {
  final pageWidth = (map?['width'] as num? ?? 0).toDouble();
  final pageHeight = (map?['height'] as num? ?? 0).toDouble();
  final slices = <List<TextBlock>>[];
  int? lastSlice;
  for (final item in (map?['blocks'] as List?) ?? const []) {
    if (item is! Map) continue;
    final text = item['text'];
    final x = item['x'], y = item['y'], w = item['w'], h = item['h'];
    if (text is! String || x is! num || y is! num || w is! num || h is! num) {
      continue;
    }
    final slice = item['slice'] as int?;
    final letters = <ui.Rect>[
      for (final box in (item['g'] as List?) ?? const [])
        if (box case [final num x, final num y, final num w, final num h])
          ui.Rect.fromLTWH(
            x.toDouble(),
            y.toDouble(),
            w.toDouble(),
            h.toDouble(),
          ),
    ];
    if (slices.isEmpty || slice != lastSlice) slices.add([]);
    lastSlice = slice;
    slices.last.add(
      TextBlock(
        text,
        ui.Rect.fromLTWH(
          x.toDouble(),
          y.toDouble(),
          w.toDouble(),
          h.toDouble(),
        ),
        letters: letters,
        vertical: item['v'] as bool?,
        letterSize: wordLetterSize(
          letters,
          aspect: pageWidth > 0 && pageHeight > 0 ? pageWidth / pageHeight : 1,
        ),
      ),
    );
  }
  return RecognizedPage(
    blocks: slices.length < 2
        ? [for (final slice in slices) ...slice]
        : joinSliceSeams(slices),
    language: map?['language'] as String?,
    paragraphs: map?['paragraphs'] == true,
    size: ui.Size(pageWidth, pageHeight),
  );
}

/// How tall one letter is (for columns, how wide) as a share of the page's
/// height, from the boxes of a block's words, or null without any. Clean
/// translation measures around the letters by it: guessed from the pixels
/// instead, text over a dark banner reads as one tall run of ink.
/// [aspect] is the page's width / height.
@visibleForTesting
double? wordLetterSize(List<ui.Rect> words, {required double aspect}) {
  if (words.isEmpty) return null;
  double median(Iterable<double> values) {
    final sorted = values.toList()..sort();
    return sorted[sorted.length ~/ 2];
  }

  // In real proportions: a box's width is in shares of the page's width.
  final height = median(words.map((w) => w.height));
  final width = median(words.map((w) => w.width * aspect));
  return height > width * 1.5 ? width : height;
}

/// The native side: `ios/Runner/PageTranslationBridge.swift`, and
/// `PageTranslationBridge.kt` on Android.
class PageTranslationChannel {
  const PageTranslationChannel();

  static const _channel = MethodChannel('kuchie/page_translation');

  /// QA builds only (`--dart-define=KUCHIE_QA_FAKE_TRANSLATION=true`): Apple
  /// Translation does not run in the Simulator, so a stand-in text of about
  /// the length of a real translation shows how the boxes are laid out.
  static const qaFakeTranslation = bool.fromEnvironment(
    'KUCHIE_QA_FAKE_TRANSLATION',
  );

  Future<PageTranslationCapabilities> capabilities() async {
    if (!isMobileRuntime) return PageTranslationCapabilities.none;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(
        'capabilities',
      );
      return PageTranslationCapabilities(
        ocr: map?['ocr'] as String? ?? 'none',
        translate: qaFakeTranslation || map?['translate'] == true,
      );
    } on MissingPluginException {
      return PageTranslationCapabilities.none;
    }
  }

  Future<RecognizedPage> recognize(
    Uint8List rgba, {
    required int width,
    required int height,
    String? language,
  }) => _reading.run(() async {
    final map = await _channel.invokeMapMethod<String, Object?>('recognize', {
      'rgba': rgba,
      'width': width,
      'height': height,
      'language': ?language,
    });
    return recognizedPageOf(map);
  });

  /// Reads the image file at [path] (pages drawn in strips). A reading of
  /// the same file still running is joined, not started again: a tall page
  /// on a slow device outlasts a try, and each try again began a new
  /// reading beside the old one, so the page on screen was never done.
  ///
  /// [language] is what the page is most likely in. Android reads one script
  /// at a time and starts with that one's; iOS reads them all.
  Future<RecognizedPage> recognizeFile(String path, {String? language}) =>
      joinRunning(
        _readingFiles,
        path,
        () => _reading.run(() => _recognizeFile(path, language)),
      );

  static final _readingFiles = <String, Future<RecognizedPage>>{};

  /// Readings on the device, one at a time.
  static final _reading = OneAtATime();

  /// The bytes of the page file at [path].
  Future<Uint8List> readFile(String path) => File(path).readAsBytes();

  Future<RecognizedPage> _recognizeFile(String path, String? language) async =>
      recognizedPageOf(
        await _channel.invokeMapMethod<String, Object?>('recognizeFile', {
          'path': path,
          'language': ?language,
        }),
      );

  /// The language [text] is written in, or null when unsure. Android only: on
  /// iOS the web view tells it with the page's texts.
  Future<String?> languageOf(String text) =>
      _channel.invokeMethod<String>('identifyLanguage', text);

  Future<List<String>> translate(
    List<String> texts, {
    required String? source,
    required String target,
  }) async {
    if (qaFakeTranslation) {
      return [
        for (final text in texts) text.split('\n').map(_qaFake).join('\n'),
      ];
    }
    final result = await _channel.invokeListMethod<String>('translate', {
      'texts': texts,
      'source': source,
      'target': target,
    });
    return result ?? texts;
  }
}

/// About 1.3 times as many words as [text], in sentence case, like an
/// Indonesian translation of English lettering.
String _qaFake(String text) {
  if (text.trim().isEmpty) return text;
  const words = [
    'kenapa',
    'kamu',
    'masih',
    'di',
    'sini',
    'aku',
    'sudah',
    'bilang',
    'jangan',
    'kembali',
    'tempat',
    'ini',
    'tidak',
    'aman',
    'lagi',
    'tunggu',
    'siapa',
    'sebenarnya',
    'orang',
    'yang',
    'tinggal',
    'menyukai',
    'asing',
  ];
  final count = (text.split(RegExp(r'\s+')).length * 1.3).ceil().clamp(1, 60);
  final out = [
    for (var i = 0; i < count; i++)
      words[(text.length * 7 + i * 5) % words.length],
  ].join(' ');
  final end = text.trimRight().endsWith('?') ? '?' : '.';
  return '${out[0].toUpperCase()}${out.substring(1)}$end';
}

/// A translated page: its bubbles and the size of the image they were read
/// from. [bubbles] is empty when the page needs no translating.
class PageTranslation {
  const PageTranslation({required this.size, required this.bubbles});

  final ui.Size size;
  final List<TextBubble> bubbles;

  Map<String, Object> toJson() => {
    'w': size.width,
    'h': size.height,
    'b': [for (final b in bubbles) b.toJson()],
  };

  static PageTranslation? fromJson(Object? json) {
    if (json is! Map) return null;
    final w = json['w'], h = json['h'], b = json['b'];
    if (w is! num || h is! num || b is! List) return null;
    return PageTranslation(
      size: ui.Size(w.toDouble(), h.toDouble()),
      bubbles: [for (final item in b) ?TextBubble.fromJson(item)],
    );
  }
}

/// Translating from one language to another failed earlier in this session.
class PageTranslationException implements Exception {
  const PageTranslationException(this.pair);

  final String pair;

  @override
  String toString() => 'Translation $pair is unavailable';
}

class PageTranslationRequest {
  PageTranslationRequest({
    required this.key,
    this.image,
    this.filePath,
    required this.target,
    required this.seriesLanguage,
    this.source,
    this.ai,
    this.google,
    this.keepPixels = false,
  });

  /// Clean translation will look at the page next: the pixels read are kept
  /// for it instead of decoding the page twice.
  final bool keepPixels;

  /// The page's address; with [target] it names the cached result.
  final String key;

  /// The decoded page as drawn, or for pages drawn in strips its file.
  final ImageProvider? image;
  final String? filePath;
  final String target;
  final String? seriesLanguage;

  /// The language the person said pages are in; null detects it.
  final String? source;

  /// AI Translate's connection, or null for Apple Translation.
  final AiTranslateConfig? ai;

  /// Google Cloud Vision and Translation, which read the page as well.
  final GoogleCloudConfig? google;

  /// Names the engine in the cache; Apple Translation has none.
  String? get engineTag => tagFor(google: google, ai: ai);

  /// Names the translator for the cache: Google Cloud, AI Translate, or
  /// Google Cloud Vision reading for AI Translate.
  static String? tagFor({GoogleCloudConfig? google, AiTranslateConfig? ai}) =>
      switch ((google, ai)) {
        (final google?, final ai?) => '${google.cacheTag}+${ai.cacheTag}',
        (final google?, null) => google.cacheTag,
        (null, final ai?) => ai.cacheTag,
        _ => null,
      };
  bool cancelled = false;

  /// How far the page is from the screen right now; below 0 while it
  /// shows, the lower the more of the screen it fills. The nearest waiting
  /// page goes first. Null counts as 0, at the screen's edge.
  double Function()? distance;
}

/// The one of [pages] nearest the screen; the first asked among equals.
T nearestPage<T>(Iterable<T> pages, double Function(T) distance) {
  late T best;
  var bestDistance = double.infinity;
  var first = true;
  for (final page in pages) {
    final d = distance(page);
    if (first || d < bestDistance) {
      best = page;
      bestDistance = d;
      first = false;
    }
  }
  return best;
}

/// Reads and translates pages, the one nearest the screen first, skipping
/// pages scrolled away before their turn. Google Cloud pages go a few at a
/// time (most of their time is waiting on the network); the others one at a
/// time. Results stay in memory for the recent pages and on disk for later
/// visits.
class PageTranslationService {
  PageTranslationService({
    PageTranslationChannel channel = const PageTranslationChannel(),
    Future<Directory?> Function()? cacheDirectory,
    this.retryDelay = const Duration(seconds: 2),
    this.offScreenWait = const Duration(seconds: 2),
    AiTranslator? ai,
    GoogleCloudTranslator? google,
  }) : _channel = channel,
       _ai = ai ?? AiTranslator(),
       _google = google ?? GoogleCloudTranslator(),
       _cacheDirectory = cacheDirectory ?? _defaultCacheDirectory;

  final AiTranslator _ai;
  final GoogleCloudTranslator _google;

  /// The last page AI Translate read, as context for the next: a sentence
  /// often runs on from the page before.
  (DateTime, List<String>)? _previousPage;

  /// Only a page read this recently is the page before.
  static const _previousPageWindow = Duration(minutes: 10);

  /// How long a page that could not reach the translator waits before it
  /// asks once more.
  final Duration retryDelay;

  /// How long a page off the screen waits before it is read, so that the
  /// page on the screen goes first even when it asks a moment later: a
  /// chapter opened in the middle has the page above ready before the one
  /// it shows, and with one reading at a time the page shown waited for
  /// it (2 minutes for a tall webtoon page in the Simulator). A page on the
  /// screen never waits.
  final Duration offScreenWait;
  Timer? _wake;

  final PageTranslationChannel _channel;
  final Future<Directory?> Function() _cacheDirectory;
  // Insertion order: the first entry is the one used longest ago.
  final _memory = <String, PageTranslation>{};
  final _queue = <_Job>[];
  // Asked and not done yet, by cache key: a page asked twice is read once.
  final _jobs = <String, _Job>{};
  int _active = 0;
  // Language pairs that just failed (download declined, pair unsupported)
  // rest for [failureCooldown], so the prompt does not return on every page;
  // after that, or when the settings change, they are asked again. Never
  // for good: one bad moment must not leave every later page untranslated.
  final _failedPairs = <String, DateTime>{};

  /// How long a failed language pair rests.
  static const failureCooldown = Duration(seconds: 30);

  /// Reading a page's pixels or text never holds up the pages after it for
  /// longer than this.
  static const stepTimeout = Duration(seconds: 30);

  /// The device's own reading of a page's text: a tall webtoon page is many
  /// slices, slow on an old device. Given up sooner, the reading went on
  /// natively while the next page's began beside it; they piled up and the
  /// page on screen never got done. Only a reading that hangs waits this
  /// long.
  static const readTimeout = Duration(minutes: 2);

  bool _resting(String pair) {
    final since = _failedPairs[pair];
    if (since == null) return false;
    if (DateTime.now().difference(since) < failureCooldown) return true;
    _failedPairs.remove(pair);
    return false;
  }

  Future<PageTranslationCapabilities>? _capabilities;

  /// Pages kept in memory; each is a few hundred bytes of text.
  static const _memoryPages = 60;

  /// Larger pages are not read: their pixels alone would take too much
  /// memory on small devices.
  static const _maxPixels = 24 * 1000 * 1000;

  /// Pixels a page is looked at with on a device with 2 or 3 GB: a larger
  /// page is scaled down to this, not left untranslated.
  static const _smallDevicePixels = 8 * 1000 * 1000;

  /// Devices below this much memory get [_smallDevicePixels].
  static const _smallDeviceMemory = 3500 * 1000 * 1000;

  Future<int>? _pixelBudget;

  /// The most pixels a page is looked at with on this device.
  Future<int> get pixelBudget => _pixelBudget ??= () async {
    try {
      final memory = await deviceChannel.invokeMethod<int>('physicalMemory');
      if (memory != null && memory < _smallDeviceMemory) {
        return _smallDevicePixels;
      }
    } on MissingPluginException {
      // Not on a phone: the usual size.
    } on PlatformException {
      // The usual size.
    }
    return _maxPixels;
  }();

  Future<PageTranslationCapabilities> get capabilities =>
      _capabilities ??= _channel.capabilities();

  /// The pages last read for clean translation, by cache key: as many as
  /// are read at once, the oldest dropped first.
  final _keptPixels = <String, (Uint8List, int, int)>{};

  /// Google Cloud pages read at once: fewer on a 2 or 3 GB device, each
  /// holds its pixels until it is cleaned.
  Future<int> get _lanes async =>
      await pixelBudget == _smallDevicePixels ? 2 : 3;

  /// Names [request]'s result, in memory and on disk.
  String cacheKeyOf(PageTranslationRequest request) =>
      _cacheKey(request.key, request.target, request.source, request.engineTag);

  /// Where results are kept on disk; null when there is no such place.
  Future<Directory?> get cacheDirectory => _cacheDirectory();

  /// The page file at [path] decoded; null when it cannot be.
  Future<(Uint8List, int, int)?> _filePixels(String path) async {
    try {
      final bytes = await _channel.readFile(path).timeout(stepTimeout);
      return await _decodeScaled(
        bytes,
      ).timeout(stepTimeout, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  /// The pixels of [request]'s page, as read for its translation when they
  /// were kept, otherwise decoded again. Null when the page cannot be read.
  Future<(Uint8List, int, int)?> pixelsOf(
    PageTranslationRequest request,
  ) async {
    if (_keptPixels.remove(cacheKeyOf(request)) case final pixels?) {
      return pixels;
    }
    if (request.filePath case final path?) {
      final bytes = await File(path).readAsBytes().timeout(stepTimeout);
      return _decodeScaled(bytes).timeout(stepTimeout, onTimeout: () => null);
    }
    if (request.image case final image?) {
      return _pixels(image).timeout(stepTimeout, onTimeout: () => null);
    }
    return null;
  }

  /// Asks again for the language pairs that failed.
  void resetFailures() => _failedPairs.clear();

  PageTranslation? cached(
    String key,
    String target, {
    String? source,
    String? engineTag,
  }) => _memory[_cacheKey(key, target, source, engineTag)];

  Future<PageTranslation?> translate(PageTranslationRequest request) {
    final hit = cached(
      request.key,
      request.target,
      source: request.source,
      engineTag: request.engineTag,
    );
    if (hit != null) return SynchronousFuture(hit);
    final key = cacheKeyOf(request);
    final asked = _jobs[key];
    if (asked != null) {
      asked.requests.add(request);
      return asked.completer.future;
    }
    final job = _jobs[key] = _Job(request);
    _queue.add(job);
    unawaited(_drain());
    return job.completer.future;
  }

  Future<void> _drain() async {
    // Pages asked for while a frame is built are laid out by the time this
    // goes on: all of them are known, and where they are.
    await Future<void>.value();
    while (_queue.isNotEmpty) {
      for (final job in _queue.where((job) => job.cancelled).toList()) {
        _queue.remove(job);
        _finish(job, null);
      }
      if (_queue.isEmpty) return;
      final job = nearestPage(_queue, (job) => job.distance);
      // AI Translate sends the page before as context, and Apple's reader
      // and translator take one page at a time: those go alone.
      final request = job.request;
      final together = request.google != null && request.ai == null;
      final lanes = together ? await _lanes : 1;
      if (_active >= lanes || (!together && _active > 0)) return;
      if (!_queue.contains(job) || job.cancelled) continue;
      if (job.distance > 0) {
        final left = offScreenWait - job.waiting.elapsed;
        if (left > Duration.zero) {
          _wake?.cancel();
          _wake = Timer(left, () => unawaited(_drain()));
          return;
        }
      }
      _queue.remove(job);
      _active++;
      unawaited(
        _run(request, () => job.cancelled)
            .then(
              (value) => _finish(job, value),
              onError: (Object error, StackTrace stack) =>
                  _finish(job, null, error, stack),
            )
            .whenComplete(() {
              _active--;
              unawaited(_drain());
            }),
      );
    }
  }

  void _finish(
    _Job job,
    PageTranslation? value, [
    Object? error,
    StackTrace? stack,
  ]) {
    if (identical(_jobs[cacheKeyOf(job.request)], job)) {
      _jobs.remove(cacheKeyOf(job.request));
    }
    if (error != null) {
      job.completer.completeError(error, stack);
    } else {
      job.completer.complete(value);
    }
  }

  Future<PageTranslation?> _run(
    PageTranslationRequest request,
    bool Function() cancelled,
  ) async {
    final ai = request.ai;
    final google = request.google;
    final key = _cacheKey(
      request.key,
      request.target,
      request.source,
      request.engineTag,
    );
    final hit = _memory[key] ?? await _readDisk(key);
    if (hit != null) return _remember(key, hit);
    final engine = request.engineTag ?? 'apple';
    final clock = Stopwatch()..start();
    qaTraceEvent('start', {'key': key, 'page': request.key, 'engine': engine});

    final RecognizedPage page;
    final written = request.source ?? request.seriesLanguage;
    (Uint8List, int, int)? pixels;
    if (google != null) {
      // Google Cloud reads the page itself: no reading on the device.
      final read = await _readWithGoogle(google, request, cancelled);
      if (read == null) return null;
      (page, pixels) = read;
    } else if (!await _canTranslateHere(ai != null)) {
      return null;
    } else if (request.filePath case final path?) {
      page = await _channel
          .recognizeFile(path, language: written)
          .timeout(readTimeout);
      // The pixels show each bubble's inside, as for a page in memory:
      // lines of one bubble that Vision gave as paragraphs become one
      // ("I'LL GIVE" / "YOU A LITTLE" / "TASTE OF IT." were translated
      // apart). Clean translation takes them over.
      if (!cancelled()) pixels = await _filePixels(path);
    } else if (request.image case final image?) {
      pixels = await _pixels(image).timeout(stepTimeout, onTimeout: () => null);
      if (pixels == null || cancelled()) return null;
      final (rgba, width, height) = pixels;
      page = await _channel
          .recognize(rgba, width: width, height: height, language: written)
          .timeout(readTimeout);
    } else {
      return null;
    }
    final size = page.size;
    if (size.isEmpty) return null;
    qaTraceEvent('read', {
      'key': key,
      'took': clock.elapsedMilliseconds,
      'blocks': page.blocks.length,
    });
    var bubbles = groupBubbles(
      page.blocks,
      aspect: size.width / size.height,
      paragraphs: page.paragraphs,
    );
    // The pixels show how far each bubble reaches and its colour.
    if (pixels case (final rgba, final width, final height)) {
      bubbles = fitBubblesToPage(bubbles, rgba, width, height);
      if (request.keepPixels) {
        _keptPixels.remove(key);
        _keptPixels[key] = (rgba, width, height);
        final lanes = await _lanes;
        while (_keptPixels.length > lanes) {
          _keptPixels.remove(_keptPixels.keys.first);
        }
      }
    }
    pixels = null;
    bubbles = leaveSoundEffects(bubbles);
    var language = pageLanguage(
      bubbles.map((b) => b.text).join('\n'),
      page.language,
    );
    // Readers take close languages for each other (Indonesian for Malay):
    // the series' own language names the same language better.
    if (request.seriesLanguage case final series?
        when language != null && !needsTranslation(language, series)) {
      language = series;
    }
    final target = request.target;
    // The series' language decides when the page's own text is unclear.
    // A language the person chose wins over the guess, but a page already
    // in the target language is still left alone.
    final source = request.source ?? language ?? request.seriesLanguage;
    qaTraceEvent('texts', {
      'key': key,
      'took': clock.elapsedMilliseconds,
      'language': language,
      'source': source,
      'texts': [for (final b in bubbles) b.text],
    });
    if (bubbles.isEmpty || !needsTranslation(language ?? source, target)) {
      return _store(key, PageTranslation(size: size, bubbles: const []));
    }
    if (cancelled()) return null;
    if (google != null && ai == null) {
      final translated = await _translateWithGoogle(
        google,
        [for (final b in bubbles) b.text],
        source: source,
        chosen: request.source != null,
        target: target,
      );
      qaTraceEvent('aligned', {'key': key, 'out': translated});
      return _store(key, _withTranslations(size, bubbles, translated));
    }
    if (ai != null) {
      return _store(
        key,
        await _translateWithAi(
          ai,
          bubbles,
          size,
          source: source,
          target: target,
          key: key,
        ),
      );
    }
    final from = source == null ? null : translationLanguage(source);
    final to = translationLanguage(target);
    final pair = '$from>$to';
    if (_resting(pair)) {
      throw PageTranslationException(pair);
    }
    List<String> translated;
    var attempt = 0;
    while (true) {
      try {
        translated = await _translateInContext(
          [for (final b in bubbles) b.text],
          source: from,
          target: to,
        );
        break;
      } on PlatformException catch (error) {
        // The native side could not reach Apple Translation this time (no
        // window, its view went away). That says nothing about the pair: a
        // page still on screen asks once more, others when seen again.
        if (error.code != 'translate_retry') {
          _failedPairs[pair] = DateTime.now();
          rethrow;
        }
        if (attempt++ > 0 || cancelled()) rethrow;
        await Future<void>.delayed(retryDelay);
        if (cancelled()) return null;
      } on TimeoutException {
        // Nobody answered the download prompt: not the pair's fault.
        rethrow;
      } catch (_) {
        _failedPairs[pair] = DateTime.now();
        rethrow;
      }
    }
    qaTraceEvent('aligned', {'key': key, 'out': translated});
    final result = PageTranslation(
      size: size,
      bubbles: [
        for (var i = 0; i < bubbles.length; i++)
          if (i < translated.length &&
              translated[i].trim().isNotEmpty &&
              translated[i].trim() != bubbles[i].text.trim())
            bubbles[i].translated(translated[i].trim()),
      ],
    );
    return _store(key, result);
  }

  /// AI Translate needs only the device's reading; Apple Translation also
  /// needs iOS 18.
  Future<bool> _canTranslateHere(bool ai) async {
    final can = await capabilities;
    return can.ocr != 'none' && (ai || can.translate);
  }

  /// The page sent to Cloud Vision, in slices for long strips, and its
  /// pixels when the page was decoded here (they show each bubble's reach).
  Future<(RecognizedPage, (Uint8List, int, int)?)?> _readWithGoogle(
    GoogleCloudConfig google,
    PageTranslationRequest request,
    bool Function() cancelled,
  ) async {
    (Uint8List, int, int)? pixels;
    final GoogleCloudImage input;
    if (request.filePath case final path?) {
      final bytes = await File(path).readAsBytes().timeout(stepTimeout);
      // Decoded by the system, already scaled: faster and lighter than in
      // Dart, and its pixels show each bubble's reach.
      pixels = await _decodeScaled(
        bytes,
      ).timeout(stepTimeout, onTimeout: () => null);
      if (pixels case (final rgba, final width, final height)) {
        input = GoogleCloudImage.pixels(
          rgba,
          width: width,
          height: height,
          maxPixels: _maxPixels,
        );
      } else {
        input = GoogleCloudImage.encoded(bytes, maxPixels: await pixelBudget);
      }
    } else if (request.image case final image?) {
      pixels = await _pixels(image).timeout(stepTimeout, onTimeout: () => null);
      if (pixels == null) return null;
      final (rgba, width, height) = pixels;
      input = GoogleCloudImage.pixels(
        rgba,
        width: width,
        height: height,
        maxPixels: _maxPixels,
      );
    } else {
      return null;
    }
    if (cancelled()) return null;
    final tiles = await compute(prepareGoogleCloudTiles, input);
    if (tiles == null || cancelled()) return null;
    final reading = await _google.read(
      tiles,
      config: google,
      languageHint: request.source,
    );
    return (
      RecognizedPage(
        blocks: reading.blocks,
        language: reading.language,
        paragraphs: true,
        size: ui.Size(tiles.width.toDouble(), tiles.height.toDouble()),
      ),
      pixels,
    );
  }

  /// [bubbles] with their translations; one left as it was is dropped.
  static PageTranslation _withTranslations(
    ui.Size size,
    List<TextBubble> bubbles,
    List<String> translated,
  ) => PageTranslation(
    size: size,
    bubbles: [
      for (var i = 0; i < bubbles.length; i++)
        if (i < translated.length &&
            translated[i].trim().isNotEmpty &&
            translated[i].trim() != bubbles[i].text.trim())
          bubbles[i].translated(translated[i].trim()),
    ],
  );

  Future<PageTranslation> _translateWithAi(
    AiTranslateConfig ai,
    List<TextBubble> bubbles,
    ui.Size size, {
    required String? source,
    required String target,
    required String key,
  }) async {
    final texts = [for (final b in bubbles) b.text];
    final previous = switch (_previousPage) {
      (final at, final lines)
          when DateTime.now().difference(at) < _previousPageWindow =>
        lines,
      _ => const <String>[],
    };
    final translated = await _ai.translate(
      texts,
      config: ai,
      source: source,
      target: target,
      previous: previous,
    );
    _previousPage = (DateTime.now(), texts);
    qaTraceEvent('aligned', {'key': key, 'out': translated});
    return PageTranslation(
      size: size,
      bubbles: [
        for (var i = 0; i < bubbles.length; i++)
          if (translated[i].trim().isNotEmpty &&
              translated[i].trim() != bubbles[i].text.trim())
            bubbles[i].translated(translated[i].trim()),
      ],
    );
  }

  /// The page's texts translated together, one paragraph per bubble in
  /// reading order, so each sentence is read with the ones around it: who
  /// speaks, what came before. When the translation does not come back as
  /// one paragraph per bubble, each bubble is translated on its own.
  Future<List<String>> _translateInContext(
    List<String> texts, {
    required String? source,
    required String target,
  }) async {
    // The first page of a new language waits for the person to allow the
    // download.
    const wait = Duration(minutes: 3);
    Future<List<String>> apart() =>
        _channel.translate(texts, source: source, target: target).timeout(wait);
    if (texts.length < 2) return apart();
    final page = texts
        .map((text) => text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim())
        .join('\n\n');
    final together = await _channel
        .translate([page], source: source, target: target)
        .timeout(wait);
    final paragraphs = together.isEmpty
        ? const <String>[]
        : [
            for (final line in together.first.split('\n'))
              if (line.trim().isNotEmpty) line.trim(),
          ];
    if (paragraphs.length == texts.length) return paragraphs;
    return apart();
  }

  Future<(Uint8List, int, int)?> _pixels(ImageProvider provider) async {
    final completer = Completer<ImageInfo?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) completer.complete(info);
      },
      onError: (_, _) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    stream.addListener(listener);
    final info = await completer.future;
    stream.removeListener(listener);
    if (info == null) return null;
    try {
      final image = info.image;
      final budget = await pixelBudget;
      if (image.width * image.height <= budget) {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) return null;
        return (data.buffer.asUint8List(), image.width, image.height);
      }
      // Too large for this device: a smaller copy, drawn by the GPU.
      final scale = math.sqrt(budget / (image.width * image.height));
      final width = math.max(1, (image.width * scale).floor());
      final height = math.max(1, (image.height * scale).floor());
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final small = await picture.toImage(width, height);
      picture.dispose();
      try {
        final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) return null;
        return (data.buffer.asUint8List(), width, height);
      } finally {
        small.dispose();
      }
    } finally {
      info.dispose();
    }
  }

  /// [bytes] decoded by the system at no more than Cloud Vision's width and
  /// this device's [pixelBudget]; null when the system cannot read them.
  Future<(Uint8List, int, int)?> _decodeScaled(Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width, h = descriptor.height;
      if (w <= 0 || h <= 0) return null;
      var scale = math.min(1.0, GoogleCloudTiles.maxWidth / w);
      final budget = await pixelBudget;
      if (w * h * scale * scale > budget) {
        scale = math.sqrt(budget / (w * h));
      }
      final width = math.max(1, (w * scale).floor());
      final height = math.max(1, (h * scale).floor());
      codec = await descriptor.instantiateCodec(
        targetWidth: width,
        targetHeight: height,
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      return (data.buffer.asUint8List(), image.width, image.height);
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  PageTranslation _remember(String key, PageTranslation value) {
    _memory.remove(key);
    _memory[key] = value;
    while (_memory.length > _memoryPages) {
      _memory.remove(_memory.keys.first);
    }
    return value;
  }

  PageTranslation _store(String key, PageTranslation value) {
    qaTraceEvent('translated', {
      'key': key,
      'out': [for (final b in value.bubbles) b.text],
    });
    unawaited(_writeDisk(key, value));
    return _remember(key, value);
  }

  Future<PageTranslation?> _readDisk(String key) async {
    try {
      final file = await _file(key);
      if (file == null || !file.existsSync()) return null;
      return PageTranslation.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(String key, PageTranslation value) async {
    try {
      final file = await _file(key);
      if (file == null) return;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(value.toJson()));
    } catch (_) {
      // A cache that cannot be written only costs a second read later.
    }
  }

  Future<File?> _file(String key) async {
    final directory = await _cacheDirectory();
    if (directory == null) return null;
    return File('${directory.path}/page_translations_v2/$key.json');
  }

  static Future<Directory?> _defaultCacheDirectory() async {
    try {
      return await getApplicationCacheDirectory();
    } catch (_) {
      return null;
    }
  }

  /// Translates [texts] with Cloud Translation. Lines in the page's script
  /// go with the page's language [source], not a guess per line: a short
  /// line such as "Ha..." or "Oke" alone is easily taken for another
  /// language. Lines in another script (a sound effect in kana on an
  /// English page) are left for Google to detect, unless the person
  /// [chosen] the language.
  Future<List<String>> _translateWithGoogle(
    GoogleCloudConfig config,
    List<String> texts, {
    required String? source,
    required bool chosen,
    required String target,
  }) async {
    if (source == null || chosen) {
      return _google.translate(
        texts,
        config: config,
        source: source,
        target: target,
      );
    }
    final cjkPage = const {'ja', 'ko', 'zh'}.contains(baseLanguage(source));
    final same = [
      for (var i = 0; i < texts.length; i++)
        if (isCjk(texts[i]) == cjkPage) i,
    ];
    final other = [
      for (var i = 0; i < texts.length; i++)
        if (isCjk(texts[i]) != cjkPage) i,
    ];
    final out = List.filled(texts.length, '');
    for (final (indices, from) in [(same, source), (other, null)]) {
      if (indices.isEmpty) continue;
      final translated = await _google.translate(
        [for (final i in indices) texts[i]],
        config: config,
        source: from,
        target: target,
      );
      for (var k = 0; k < indices.length; k++) {
        out[indices[k]] = translated[k];
      }
    }
    return out;
  }

  /// A stable file name for a page and target language (FNV-1a, 64 bit).
  /// AI Translate's and Google Cloud's results are kept apart per engine
  /// (and model); Apple Translation's keep their old names.
  static String _cacheKey(
    String page,
    String target,
    String? source, [
    String? engineTag,
  ]) {
    var hash = 0xcbf29ce484222325;
    final engine = engineTag == null ? '' : '$engineTag#';
    final name = pageCacheName(page);
    for (final byte in utf8.encode('$engine${source ?? ''}>$target|$name')) {
      hash ^= byte;
      // Wraps at 64 bits on the device.
      hash *= 0x100000001b3;
    }
    return '${hash.toRadixString(16).replaceAll('-', 'n')}-$target';
  }
}

@Riverpod(keepAlive: true)
PageTranslationService pageTranslationService(Ref ref) =>
    PageTranslationService();

@Riverpod(keepAlive: true)
Future<PageTranslationCapabilities> pageTranslationCapabilities(Ref ref) =>
    ref.watch(pageTranslationServiceProvider).capabilities;

/// A page being read and translated, for everyone who asked for it.
class _Job {
  _Job(this.request) : requests = [request];

  final PageTranslationRequest request;
  final List<PageTranslationRequest> requests;
  final completer = Completer<PageTranslation?>();

  /// Since it was asked for.
  final waiting = Stopwatch()..start();

  /// Scrolled away from by everyone who asked.
  bool get cancelled => requests.every((r) => r.cancelled);

  /// The nearest to the screen of the views still asking.
  double get distance => requests
      .where((r) => !r.cancelled)
      .fold(double.infinity, (d, r) => math.min(d, r.distance?.call() ?? 0));
}
