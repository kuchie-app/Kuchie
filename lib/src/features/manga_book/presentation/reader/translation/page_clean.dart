// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../../utils/platform/device_channel.dart';
import '../../../../../utils/platform/platform_runtime.dart';
import 'ai_translate.dart';
import 'google_cloud_translate.dart';
import 'page_translation_service.dart';
import 'page_translation_settings.dart';
import 'page_translation_text.dart';
import 'qa_trace.dart';

part 'page_clean.g.dart';

/// The drawing models that redraw art behind erased text, converted to Core
/// ML, and from that to ONNX for Android (`tool/clean_model/to_onnx.py`). One
/// is downloaded when the reader chooses it; text on plain paper is
/// cleaned without either. QA builds point at a local copy, for example
/// `--dart-define=KUCHIE_CLEAN_MODEL_URL=http://localhost:8000/MIGAN.mlmodel`.
enum CleanModel {
  /// MI-GAN (MIT): small and quick on any device, but trained on photos, so
  /// it smudges lines and screentone.
  migan(
    id: 'migan',
    name: 'MI-GAN',
    sizeMb: 14,
    apple: (
      url: String.fromEnvironment(
        'KUCHIE_CLEAN_MODEL_URL',
        defaultValue:
            'https://github.com/kuchie-app/Kuchie/releases/download/'
            'clean-model-v1/MIGAN.mlmodel',
      ),
      sha256:
          '4e857999cf2380d63d6ca41b9eed7e918254c931dddf9835a174c50f266eef12',
    ),
    android: (
      url: String.fromEnvironment(
        'KUCHIE_CLEAN_MODEL_URL',
        defaultValue:
            'https://github.com/kuchie-app/Kuchie/releases/download/'
            'clean-model-v3/MIGAN.onnx',
      ),
      sha256:
          'dd19db409d9dc84a14052b79517850627271c49ad93e7e50f6af81b25761dc80',
    ),
  ),

  /// LaMa tuned on manga (MIT), 8-bit: carries lines and tone on neatly,
  /// about ten times slower than MI-GAN and needs ~650 MB with the Neural
  /// Engine (~1.9 GB without), so only devices with enough memory get it.
  lama(
    id: 'lama',
    name: 'LaMa',
    sizeMb: 52,
    apple: (
      url: String.fromEnvironment(
        'KUCHIE_LAMA_MODEL_URL',
        defaultValue:
            'https://github.com/kuchie-app/Kuchie/releases/download/'
            'clean-model-v2/LaMa-int8.mlmodel',
      ),
      sha256:
          'd17dec1c275831d1b5c0f490d07e4e502de6d4781778015e0cda76ba84519c35',
    ),
    android: (
      url: String.fromEnvironment(
        'KUCHIE_LAMA_MODEL_URL',
        defaultValue:
            'https://github.com/kuchie-app/Kuchie/releases/download/'
            'clean-model-v3/LaMa-int8.onnx',
      ),
      sha256:
          '0d625e94ee5d4903f77fa20a88d956b274523fd7627dcf8a9ccfeab1a4f2db88',
    ),
  );

  const CleanModel({
    required this.id,
    required this.name,
    required this.sizeMb,
    required this.apple,
    required this.android,
  });

  final String id;
  final String name;

  /// Shown before the download, in MB.
  final int sizeMb;

  /// The same model for iPhone (Core ML) and for Android (ONNX).
  final ({String url, String sha256}) apple;
  final ({String url, String sha256}) android;

  ({String url, String sha256}) get _file => isAndroidRuntime ? android : apple;
  String get url => _file.url;
  String get sha256 => _file.sha256;

  static CleanModel byId(String? id) =>
      values.firstWhere((m) => m.id == id, orElse: () => migan);

  /// Whether this device has memory enough for LaMa (like the page size
  /// limit, 3.5 GB); true off phones.
  static Future<bool> get lamaFits async => _lamaFits ??= await _askMemory();
  static bool? _lamaFits;

  static Future<bool> _askMemory() async {
    if (!isMobileRuntime) return true;
    try {
      final memory = await deviceChannel.invokeMethod<int>('physicalMemory');
      return memory == null || memory >= 3500 * 1000 * 1000;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }
}

/// How a translated bubble is lettered once the page is cleaned.
class BubbleStyle {
  const BubbleStyle({
    required this.flat,
    required this.ink,
    required this.rim,
    required this.paper,
    required this.erased,
    this.inside,
    this.wide,
    this.weight,
    this.onTone = false,
    this.rough = false,
  });

  /// The text sat on plain paper (a speech bubble, a caption box).
  final bool flat;

  /// The original letters' colour and their outline's (ARGB).
  final int ink;
  final int rim;

  /// The paper behind the text (ARGB).
  final int paper;

  /// The original text is gone: the translation is lettered in its place.
  /// False when the art behind it could not be redrawn (no model yet).
  final bool erased;

  /// The empty inside of the bubble around flat text, normalized to the
  /// page: room for a translation longer than the original.
  final Rect? inside;

  /// A wider empty inside, in the shape of the original text: a tall oval
  /// around wide text has room for wide lines at its middle.
  final Rect? wide;

  /// The original letters' stroke width as a share of their height, so the
  /// translation is lettered as heavy; null when it was not measured.
  final double? weight;

  /// The letters sat on a patch of one colour on plain paper (a title over
  /// a splash): the patch was kept, and they read on it with no outline.
  final bool onTone;

  /// The letters were brushed, dry streaks through their strokes.
  final bool rough;

  static BubbleStyle? fromJson(Object? json) {
    if (json is! Map) return null;
    final flat = json['flat'], ink = json['ink'], rim = json['rim'];
    final paper = json['paper'], erased = json['erased'];
    if (flat is! bool || ink is! int || rim is! int || paper is! int) {
      return null;
    }
    Rect? box(Object? value) => switch (value) {
      [final num x, final num y, final num w, final num h] => Rect.fromLTWH(
        x.toDouble(),
        y.toDouble(),
        w.toDouble(),
        h.toDouble(),
      ),
      _ => null,
    };
    return BubbleStyle(
      flat: flat,
      ink: ink,
      rim: rim,
      paper: paper,
      erased: erased == true,
      inside: box(json['inside']),
      wide: box(json['wide']),
      weight: switch (json['weight']) {
        final num w when w > 0 => w.toDouble(),
        _ => null,
      },
      onTone: json['onTone'] == true,
      rough: json['rough'] == true,
    );
  }

  Map<String, Object> toJson() => {
    'flat': flat,
    'ink': ink,
    'rim': rim,
    'paper': paper,
    'erased': erased,
    if (inside case final r?) 'inside': [r.left, r.top, r.width, r.height],
    if (wide case final r?) 'wide': [r.left, r.top, r.width, r.height],
    'weight': ?weight,
    if (onTone) 'onTone': true,
    if (rough) 'rough': true,
  };
}

/// A cleaned piece of the page, drawn over it.
class CleanPatch {
  const CleanPatch({required this.rect, required this.path});

  /// Normalized to the page.
  final Rect rect;

  /// The PNG file.
  final String path;
}

/// A page with its original text erased: the patches to draw over it and a
/// style for each of the translation's bubbles, in order.
class CleanedPage {
  const CleanedPage({required this.patches, required this.styles, this.basis});

  final List<CleanPatch> patches;
  final List<BubbleStyle?> styles;

  /// The bubbles it was cleaned for ([cleanBasis]): another translation of
  /// the page (a language that skips a bubble) has other bubbles, and the
  /// styles, one per bubble, would land on the wrong ones.
  final String? basis;

  /// Cleaned for [translation]'s bubbles, so its styles are theirs.
  bool fits(PageTranslation translation) =>
      basis == cleanBasis(translation.bubbles);

  /// [json] as the native side answers, its files in [directory]; null when
  /// it is not one.
  static CleanedPage? fromJson(Object? json, String directory) {
    if (json is! Map) return null;
    final patches = json['patches'], blocks = json['blocks'];
    if (patches is! List || blocks is! List) return null;
    final basis = json['basis'];
    return CleanedPage(
      basis: basis is String ? basis : null,
      patches: [
        for (final patch in patches)
          if (patch case {
            'r': [final num x, final num y, final num w, final num h],
            'file': final String file,
          })
            CleanPatch(
              rect: Rect.fromLTWH(
                x.toDouble(),
                y.toDouble(),
                w.toDouble(),
                h.toDouble(),
              ),
              path: '$directory/$file',
            ),
      ],
      styles: [for (final block in blocks) BubbleStyle.fromJson(block)],
    );
  }
}

/// What cleaning a page depends on: where its bubbles' text is, in order.
/// The words do not count, so every language with the same bubbles shares
/// the same erased page.
String cleanBasis(List<TextBubble> bubbles) => [
  for (final b in bubbles)
    [
          b.rect.left,
          b.rect.top,
          b.rect.width,
          b.rect.height,
          b.letterSize ?? -1,
        ].map((v) => v.toStringAsFixed(4)).join(',') +
        (b.vertical ? 'v' : 'h'),
].join(';');

/// The native side: `ios/Runner/PageCleanBridge.swift`, and
/// `PageCleanBridge.kt` on Android.
class PageCleanChannel {
  const PageCleanChannel();

  static const _channel = MethodChannel('kuchie/page_clean');

  static bool get _here => isMobileRuntime;

  /// The model pages are cleaned with, as the reader chose it.
  static CleanModel inUse = CleanModel.migan;

  Future<bool> modelReady(CleanModel model) async {
    if (!_here) return false;
    try {
      return await _channel.invokeMethod<String>('modelStatus', {
            'model': model.id,
          }) ==
          'ready';
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// How much of the model has arrived, 0 to 1, while it downloads.
  static final downloaded = ValueNotifier<double>(0);

  /// Downloads, checks and compiles the model; throws when it fails, with
  /// the code `cancelled` after [cancelModel].
  Future<void> prepareModel(CleanModel model) async {
    if (!_here) throw PlatformException(code: 'unsupported');
    downloaded.value = 0;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'modelProgress') {
        downloaded.value = (call.arguments as num).toDouble();
      }
    });
    await _channel.invokeMethod<String>('prepareModel', {
      'model': model.id,
      'url': model.url,
      'sha256': model.sha256,
      'bytes': model.sizeMb * 1000 * 1000,
    });
  }

  /// Stops the download [prepareModel] is waiting for.
  Future<void> cancelModel() async {
    if (!_here) return;
    await _channel.invokeMethod<void>('cancelModel');
  }

  Future<void> deleteModel(CleanModel model) async {
    if (!_here) return;
    await _channel.invokeMethod<void>('deleteModel', {'model': model.id});
  }

  /// Erases [bubbles]' text on the page ([rgba] pixels, or the file at
  /// [path]) and writes the cleaned parts into [directory].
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
    List<double> rect(Rect r) => [r.left, r.top, r.width, r.height];
    return _channel.invokeMethod<Object?>('clean', {
      'rgba': ?rgba,
      'width': width,
      'height': height,
      'path': ?path,
      'maxPixels': maxPixels,
      'dir': directory,
      'inpaint': inpaint,
      'model': inUse.id,
      'blocks': [
        for (final bubble in bubbles)
          {
            'r': rect(bubble.rect),
            's': ?bubble.letterSize,
            'v': bubble.vertical,
            'g': [for (final l in bubble.letters) rect(l)],
          },
      ],
    });
  }
}

/// One page at a time, the one nearest the screen first, skipping pages
/// scrolled away before their turn.
class _Lane<T> {
  final _waiting =
      <(PageTranslationRequest, Future<T?> Function(), Completer<T?>)>[];
  bool _busy = false;

  Future<T?> add(PageTranslationRequest request, Future<T?> Function() work) {
    final done = Completer<T?>();
    _waiting.add((request, work, done));
    unawaited(_next());
    return done.future;
  }

  Future<void> _next() async {
    if (_busy) return;
    _busy = true;
    try {
      while (_waiting.isNotEmpty) {
        final job = nearestPage(
          _waiting,
          (job) => job.$1.cancelled
              ? double.negativeInfinity
              : (job.$1.distance?.call() ?? 0),
        );
        _waiting.remove(job);
        final (request, work, done) = job;
        if (request.cancelled) {
          done.complete(null);
          continue;
        }
        try {
          done.complete(await work());
        } catch (_) {
          done.complete(null);
        }
      }
    } finally {
      _busy = false;
    }
  }
}

/// Cleans pages nearest the screen first. Text on plain paper is erased
/// first on every page; art behind text, which takes the model seconds, is
/// redrawn after in a line of its own, so a cover never holds up the
/// dialogue pages behind it. Results stay in memory for recent pages and on
/// disk next to the translations.
class PageCleanService {
  PageCleanService(this._translations, {PageCleanChannel? channel})
    : _channel = channel ?? const PageCleanChannel();

  final PageTranslationService _translations;
  final PageCleanChannel _channel;
  final _memory = <String, CleanedPage>{};
  final _plain = _Lane<(CleanedPage, {bool whole})>();
  final _art = _Lane<CleanedPage>();

  static const _memoryPages = 30;

  String _key(PageTranslationRequest request, bool inpaint) =>
      '${_translations.cacheKeyOf(request)}-${inpaint ? _artName : 'flat'}';

  // MI-GAN's pages keep the name they had before LaMa came.
  static String get _artName => PageCleanChannel.inUse == CleanModel.migan
      ? 'art'
      : 'art-${PageCleanChannel.inUse.id}';

  CleanedPage? cached(
    PageTranslationRequest request, {
    required bool inpaint,
  }) => _memory[_key(request, inpaint)];

  /// [translation] of [request]'s page with the original text erased; null
  /// when the page could not be cleaned (the translation then shows as
  /// usual). [inpaint] redraws art behind text with the model; until it has,
  /// [onDraft] gets the page with only its plain-paper text erased.
  Future<CleanedPage?> clean(
    PageTranslationRequest request,
    PageTranslation translation, {
    required bool inpaint,
    ValueChanged<CleanedPage>? onDraft,
  }) {
    final key = _key(request, inpaint);
    final basis = cleanBasis(translation.bubbles);
    final hit = _memory[key];
    if (hit != null && hit.basis == basis) return SynchronousFuture(hit);
    return _clean(request, translation, key, basis, inpaint, onDraft);
  }

  Future<CleanedPage?> _clean(
    PageTranslationRequest request,
    PageTranslation translation,
    String key,
    String basis,
    bool inpaint,
    ValueChanged<CleanedPage>? onDraft,
  ) async {
    final first = await _plain.add(request, () async {
      if (inpaint) {
        final saved = await _saved(key, basis);
        if (saved != null) return (saved, whole: true);
      }
      final page = await _run(
        _key(request, false),
        request,
        translation,
        basis,
        false,
      );
      return page == null ? null : (page, whole: !inpaint);
    });
    if (first == null) return null;
    final (plain, :whole) = first;
    if (whole) return plain;
    // No text over art: the plain pass is the whole page.
    if (!plain.styles.any((style) => style != null && !style.flat)) {
      return _remember(key, plain);
    }
    onDraft?.call(plain);
    final art = await _art.add(
      request,
      () => _run(key, request, translation, basis, true),
    );
    // Art that could not be redrawn keeps its label over the plain pass.
    return art ?? plain;
  }

  /// [key]'s cleaned page kept for these bubbles, if any.
  Future<CleanedPage?> _saved(String key, String basis) async {
    final hit = _memory[key];
    if (hit != null && hit.basis == basis) return hit;
    final base = await _translations.cacheDirectory;
    if (base == null) return null;
    final directory = '${base.path}/page_clean_v2/$key';
    final saved = File('$directory/clean.json');
    if (!saved.existsSync()) return null;
    final page = CleanedPage.fromJson(
      jsonDecode(await saved.readAsString()),
      directory,
    );
    return page != null && page.basis == basis ? _remember(key, page) : null;
  }

  Future<CleanedPage?> _run(
    String key,
    PageTranslationRequest request,
    PageTranslation translation,
    String basis,
    bool inpaint,
  ) async {
    if (await _saved(key, basis) case final page?) return page;
    final base = await _translations.cacheDirectory;
    if (base == null) return null;
    final directory = '${base.path}/page_clean_v2/$key';
    final saved = File('$directory/clean.json');
    final clock = Stopwatch()..start();
    final pixels = await _translations.pixelsOf(request);
    if (request.cancelled) return null;
    final Object? answer;
    if (pixels case (final rgba, final width, final height)) {
      answer = await _channel.clean(
        rgba: rgba,
        width: width,
        height: height,
        maxPixels: await _translations.pixelBudget,
        bubbles: translation.bubbles,
        directory: directory,
        inpaint: inpaint,
      );
    } else if (request.filePath case final path?) {
      answer = await _channel.clean(
        path: path,
        maxPixels: await _translations.pixelBudget,
        bubbles: translation.bubbles,
        directory: directory,
        inpaint: inpaint,
      );
    } else {
      return null;
    }
    qaTraceEvent('cleaned', {
      'key': key,
      'took': clock.elapsedMilliseconds,
      'windows': answer is Map ? answer['windows'] : null,
    });
    if (answer is! Map) return null;
    final json = {...answer, 'basis': basis};
    final page = CleanedPage.fromJson(json, directory);
    if (page == null || page.styles.length != translation.bubbles.length) {
      return null;
    }
    try {
      await saved.writeAsString(jsonEncode(json));
    } catch (_) {
      // A result that cannot be saved is cleaned again next time.
    }
    return _remember(key, page);
  }

  CleanedPage _remember(String key, CleanedPage page) {
    _memory.remove(key);
    _memory[key] = page;
    while (_memory.length > _memoryPages) {
      _memory.remove(_memory.keys.first);
    }
    return page;
  }
}

@Riverpod(keepAlive: true)
PageCleanService pageCleanService(Ref ref) =>
    PageCleanService(ref.watch(pageTranslationServiceProvider));

/// Settings › Translation › Clean translation.
@riverpod
class PageCleanEnabled extends _$PageCleanEnabled
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.pageTranslationClean);
}

/// Clean translation can run: Google Cloud or AI Translate is the
/// translator (Apple's on-device reading gives no letter boxes worth it).
/// QA builds with a stand-in translation try it on Apple's reading too.
@riverpod
bool pageCleanPossible(Ref ref) =>
    PageTranslationChannel.qaFakeTranslation ||
    ref.watch(pageTranslationGoogleProvider) != null ||
    ref.watch(pageTranslationAiProvider) != null;

/// Clean translation is on for the pages being translated.
@riverpod
bool pageCleanActive(Ref ref) =>
    ref.watch(pageTranslationActiveProvider) &&
    (ref.watch(pageCleanEnabledProvider) ?? false) &&
    ref.watch(pageCleanPossibleProvider);

enum CleanModelState { checking, missing, downloading, ready, failed }

/// The drawing model on this device. Downloaded once clean translation is
/// on; text over art is cleaned once it is ready.
@Riverpod(keepAlive: true)
class PageCleanModel extends _$PageCleanModel {
  PageCleanChannel get _channel => const PageCleanChannel();

  @override
  CleanModelState build() {
    _kind = CleanModel.byId(
      ref
          .read(sharedPreferencesProvider)
          .getString(DBKeys.pageTranslationCleanModel.name),
    );
    PageCleanChannel.inUse = _kind;
    unawaited(_check());
    return CleanModelState.checking;
  }

  /// The model the reader chose; a change of it comes with a change of
  /// [state], so watching the state is enough.
  CleanModel get kind => _kind;
  CleanModel _kind = CleanModel.migan;

  // A model that is missing is only downloaded when the reader asks: it
  // may have been deleted on purpose.
  Future<void> _check() async {
    final kind = _kind;
    final ready = await _channel.modelReady(kind);
    if (state != CleanModelState.checking || kind != _kind) return;
    state = ready ? CleanModelState.ready : CleanModelState.missing;
  }

  /// Uses [model] from now on, downloading it when [download] and it is
  /// not here. Once it is ready the other model is deleted: one on the
  /// device at a time.
  Future<void> choose(CleanModel model, {bool download = true}) async {
    if (model != _kind) {
      if (state == CleanModelState.downloading) await _channel.cancelModel();
      _kind = model;
      PageCleanChannel.inUse = model;
      await ref
          .read(sharedPreferencesProvider)
          .setString(DBKeys.pageTranslationCleanModel.name, model.id);
      state = CleanModelState.checking;
      final ready = await _channel.modelReady(model);
      if (_kind != model) return;
      state = ready ? CleanModelState.ready : CleanModelState.missing;
    }
    if (download) await this.download();
  }

  /// Downloads the model unless it is here or on its way.
  Future<void> download() async {
    if (state == CleanModelState.ready ||
        state == CleanModelState.downloading) {
      return;
    }
    final kind = _kind;
    state = CleanModelState.downloading;
    try {
      await _channel.prepareModel(kind);
      if (kind != _kind) return;
      state = CleanModelState.ready;
      for (final other in CleanModel.values) {
        if (other != kind) unawaited(_channel.deleteModel(other));
      }
    } on PlatformException catch (error) {
      if (kind != _kind) return;
      state = error.code == 'cancelled'
          ? CleanModelState.missing
          : CleanModelState.failed;
    } catch (_) {
      if (kind == _kind) state = CleanModelState.failed;
    }
  }

  /// Stops a download on its way; the model is then missing.
  Future<void> cancel() async {
    if (state == CleanModelState.downloading) await _channel.cancelModel();
  }

  /// Removes the model from this device. Text over art is left as it is
  /// until it is downloaded again; plain bubbles are still cleaned.
  Future<void> delete() async {
    if (state != CleanModelState.ready) return;
    await _channel.deleteModel(_kind);
    state = CleanModelState.missing;
  }
}
