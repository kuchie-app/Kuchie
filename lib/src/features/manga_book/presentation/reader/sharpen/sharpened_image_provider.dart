// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/texture_limit.dart';

/// [provider] sharpened by [level], or [provider] itself when sharpening is
/// off. Only the page on screen is sharpened: text reading for translation
/// keeps the original.
ImageProvider sharpenedPage(ImageProvider provider, PageSharpen level) =>
    level == PageSharpen.off || kIsWeb
    ? provider
    : SharpenedImageProvider(provider, level.amount);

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
    // Loaded straight from the inner provider, not through the cache, so
    // the unsharpened copy is not kept beside the sharpened one.
    final source = inner.loadImage(key.inner, decode);
    return OneFrameImageStreamCompleter(
      _load(source),
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Sharpened provider', inner),
      ],
    );
  }

  Future<ImageInfo> _load(ImageStreamCompleter source) async {
    final info = await _firstFrame(source);
    final sharpened = await sharpenImage(info.image, amount);
    if (sharpened == null) return info;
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

/// [image] sharpened by [amount], or null when it cannot be done here (no
/// shader support, or a page larger than the GPU takes): the page then shows
/// as it is.
@visibleForTesting
Future<ui.Image?> sharpenImage(ui.Image image, double amount) async {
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
