// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/texture_limit.dart';

/// [provider] sharpened by [level], or [provider] itself when sharpening is
/// off. Only the page on screen is sharpened: text reading for translation
/// keeps the original. Auto is first turned into a level by [shownSharpen].
ImageProvider sharpenedPage(ImageProvider provider, PageSharpen level) =>
    level.amount <= 0 || kIsWeb
    ? provider
    : SharpenedImageProvider(provider, level.amount);

/// The level Auto gives a page drawn [scale] times its own pixel size on
/// screen. A page at about its own size or smaller stays as it is.
PageSharpen autoSharpenFor(double scale) => switch (scale) {
  < 1.2 => PageSharpen.off,
  < 1.6 => PageSharpen.low,
  < 2.3 => PageSharpen.medium,
  _ => PageSharpen.high,
};

/// The level a page is shown at: [level] itself, or for Auto the one
/// [scale] calls for. Before its size is known a page shows as it is.
PageSharpen shownSharpen(PageSharpen level, double? scale) =>
    level != PageSharpen.auto
    ? level
    : scale == null || !scale.isFinite
    ? PageSharpen.off
    : autoSharpenFor(scale);

/// Pixel sizes of pages shown lately, by image key: a page that comes back
/// on screen gets its Auto level at once instead of after decoding.
final _seenSizes = <Object, Size>{};
const _seenLimit = 300;

/// [page]'s cache key when it is known without waiting, as it is for the
/// reader's pages.
Object? pageKeyNow(ImageProvider page, ImageConfiguration configuration) {
  Object? key;
  page
      .obtainKey(configuration)
      .then<void>((value) => key = value, onError: (Object _) {});
  return key;
}

/// The pixel size [key]'s page was last seen at.
Size? seenPageSize(Object? key) => key == null ? null : _seenSizes[key];

void rememberPageSize(Object? key, Size size) {
  if (key == null) return;
  _seenSizes
    ..remove(key)
    ..[key] = size;
  if (_seenSizes.length > _seenLimit) _seenSizes.remove(_seenSizes.keys.first);
}

@visibleForTesting
void forgetSeenPageSizes() => _seenSizes.clear();

/// Sharpened pages, by image key, that show as they are because the device
/// could not sharpen them.
final _notSharpened = <Object>{};

/// Whether [page] was meant to be sharpened but shows as it is.
bool couldNotSharpen(ImageProvider page, BuildContext context) =>
    _notSharpened.isNotEmpty &&
    _notSharpened.contains(
      pageKeyNow(page, createLocalImageConfiguration(context)),
    );

/// Decodes [inner] as it would on its own, then runs the page through one
/// GPU pass of an unsharp mask. Done once per page; the result is what the
/// image cache keeps, so scrolling costs nothing extra.
@immutable
class SharpenedImageProvider extends ImageProvider<SharpenedImageKey> {
  const SharpenedImageProvider(this.inner, this.amount);

  final ImageProvider inner;
  final double amount;

  @override
  Future<SharpenedImageKey> obtainKey(ImageConfiguration configuration) =>
      // A SynchronousFuture stays synchronous through then.
      inner
          .obtainKey(configuration)
          .then((key) => SharpenedImageKey(key, amount));

  @override
  ImageStreamCompleter loadImage(
    SharpenedImageKey key,
    ImageDecoderCallback decode,
  ) {
    // A page the cache already has or is decoding (the paged reader reads
    // its size, Auto measures it) is used as it is, not decoded again.
    // Otherwise it is loaded straight from the inner provider, not through
    // the cache, so the unsharpened copy is not kept beside the sharpened one.
    final cache = PaintingBinding.instance.imageCache;
    final shared = cache.statusForKey(key.inner).tracked
        ? cache.putIfAbsent(key.inner, () => inner.loadImage(key.inner, decode))
        : null;
    return OneFrameImageStreamCompleter(
      evictOnError(
        key,
        _load(shared ?? inner.loadImage(key.inner, decode), key, shared),
      ),
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Sharpened provider', inner),
      ],
    );
  }

  Future<ImageInfo> _load(
    ImageStreamCompleter source,
    SharpenedImageKey key,
    ImageStreamCompleter? shared,
  ) async {
    final info = await _firstFrame(source);
    if (shared != null) {
      final cache = PaintingBinding.instance.imageCache;
      // Nothing else shows the original any more: the sharpened page takes
      // its place instead of being kept beside it.
      if (!cache.statusForKey(key.inner).live) {
        cache.evict(key.inner, includeLive: false);
      }
    }
    final sharpened = await sharpenImage(info.image, amount);
    if (sharpened == null) {
      if (_notSharpened.length >= _seenLimit) _notSharpened.clear();
      _notSharpened.add(key);
      return info;
    }
    _notSharpened.remove(key);
    info.dispose();
    return ImageInfo(image: sharpened, scale: info.scale);
  }

  @override
  bool operator ==(Object other) =>
      other is SharpenedImageProvider &&
      other.inner == inner &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(inner, amount);

  @override
  String toString() => 'SharpenedImageProvider($inner, $amount)';
}

@immutable
class SharpenedImageKey {
  const SharpenedImageKey(this.inner, this.amount);

  final Object inner;
  final double amount;

  @override
  bool operator ==(Object other) =>
      other is SharpenedImageKey &&
      other.inner == inner &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(inner, amount);
}

/// [image], with [key] taken out of the image cache when it fails. The cache
/// would keep the failure otherwise, and the picture would stay broken when
/// it comes back on screen.
Future<ImageInfo> evictOnError(Object key, Future<ImageInfo> image) =>
    image.onError((error, stack) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      return Future<ImageInfo>.error(error!, stack);
    });

Future<ImageInfo> _firstFrame(ImageStreamCompleter source) {
  final done = Completer<ImageInfo>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      source.removeListener(listener);
      // Each listener gets its own handle to the image.
      if (!done.isCompleted) done.complete(info);
    },
    onError: (error, stack) {
      source.removeListener(listener);
      if (!done.isCompleted) {
        done.completeError(error, stack ?? StackTrace.empty);
      }
    },
  );
  source.addListener(listener);
  return done.future;
}

Future<ui.FragmentProgram?>? _program;

Future<ui.FragmentProgram?> _loadProgram() =>
    _program ??= ui.FragmentProgram.fromAsset(
      'shaders/page_sharpen.frag',
    ).then<ui.FragmentProgram?>((p) => p, onError: (Object _) => null);

/// The pass running now; the next one starts after it.
Future<void> _lastPass = Future<void>.value();

/// [image] sharpened by [amount], or null when it cannot be done here (no
/// shader support, or a page larger than the GPU takes): the page then shows
/// as it is. Passes run one after another, so changing the level or opening
/// a chapter never stacks several GPU passes into one frame.
@visibleForTesting
Future<ui.Image?> sharpenImage(ui.Image image, double amount) {
  final pass = _lastPass.then((_) => _sharpen(image, amount));
  _lastPass = pass.then<void>((_) {}, onError: (Object _) {});
  return pass;
}

Future<ui.Image?> _sharpen(ui.Image image, double amount) async {
  final program = await _loadProgram();
  if (program == null) return null;
  final width = image.width;
  final height = image.height;
  final limit = await deviceTextureLimit;
  if (width <= 0 ||
      height <= 0 ||
      (limit != null && (width > limit || height > limit))) {
    return null;
  }
  final shader = program.fragmentShader()
    ..setFloat(0, width.toDouble())
    ..setFloat(1, height.toDouble())
    ..setFloat(2, amount)
    ..setImageSampler(0, image);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..shader = shader,
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } catch (_) {
    return null;
  } finally {
    picture.dispose();
    shader.dispose();
  }
}
