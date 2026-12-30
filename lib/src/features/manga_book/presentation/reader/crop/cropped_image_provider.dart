// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../../../../../utils/avif/avif_codec.dart';
import '../../../../../utils/page_decode_cap.dart';
import '../../../../../utils/texture_limit.dart';
import '../../../../../widgets/cover_cache/server_page_cache_manager.dart';
import 'crop_isolate.dart';

/// Shares ServerImage byte-cache identity and crops off-thread; uncropped images decode unchanged.
@immutable
class CroppedImageProvider extends ImageProvider<CroppedImageProvider> {
  const CroppedImageProvider({
    required this.fetchUrl,
    required this.cacheKey,
    this.headers,
    this.cacheManager,
    this.localPath,
    this.threshold = 20,
    this.scale = 1.0,
    this.targetWidth,
    this.targetHeight,
    this.decodeCap,
  });

  /// Token-appended fetch URL; ignored for [localPath] pages.
  final String fetchUrl;

  /// Token-free cache key shared with ServerImage and DefaultCacheManager.
  final String cacheKey;
  final Map<String, String>? headers;
  final CacheManager? cacheManager;

  /// Offline page: bytes come straight off disk, no network.
  final String? localPath;
  final int threshold;
  final double scale;

  /// The size the page is shown at, once its borders are gone: ResizeImage
  /// cannot resize a cropped page.
  final int? targetWidth;
  final int? targetHeight;

  /// Limits the page, borders included, when no target size does.
  final PageDecodeCap? decodeCap;

  @override
  Future<CroppedImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<CroppedImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    CroppedImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      key._load(decode),
      informationCollector: () => <DiagnosticsNode>[
        ErrorDescription('Crop source: ${key.cacheKey}'),
      ],
    );
  }

  /// The page being cropped now; the next one starts after it. The reader
  /// asks for the pages either side as well, and each takes several copies of
  /// its pixels while its borders are found.
  static Future<void> _lastCrop = Future<void>.value();

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    final bytes = await _fetchBytes();
    final crop = _lastCrop.then((_) => _crop(bytes, decode));
    _lastCrop = crop.then<void>((_) {}, onError: (Object _) {});
    return ImageInfo(image: await crop, scale: scale);
  }

  Future<ui.Image> _crop(Uint8List bytes, ImageDecoderCallback decode) async {
    try {
      return await _cropDecoded(bytes, decode);
    } catch (_) {
      // A format only Dart reads, or pixels the GPU does not give back.
      final cropped = await cropImageBytes(
        bytes,
        threshold: threshold,
        textureLimit: await deviceTextureLimit,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      return cropped != null
          ? await _decodeRgba(cropped)
          : await _decodeEncoded(bytes, decode);
    }
  }

  Future<ui.Image> _cropDecoded(
    Uint8List bytes,
    ImageDecoderCallback decode,
  ) async {
    // Borders rarely take half of a page, so twice the size it is shown at
    // leaves enough once they are gone.
    final page = await _decodeEncoded(bytes, decode, spare: 2);
    var keep = false;
    try {
      final pixels = await page.toByteData();
      if (pixels == null) throw StateError('The page has no pixels');
      final cropped = await cropPixels(
        pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
        page.width,
        page.height,
        threshold: threshold,
      );
      if (cropped != null) return await _decodeRgba(cropped);
      keep = _sizeFor(page.width, page.height) == null;
      return keep ? page : await _decodeEncoded(bytes, decode);
    } finally {
      if (!keep) page.dispose();
    }
  }

  /// The size to show a page of [width] x [height] at, times [spare]; null for
  /// its own. A page is never enlarged.
  ui.TargetImageSize? _sizeFor(int width, int height, {double spare = 1}) {
    if (targetWidth == null && targetHeight == null) {
      return decodeCap?.sizeFor(width, height);
    }
    final scale =
        spare *
        math.min(
          (targetWidth ?? width) / width,
          (targetHeight ?? height) / height,
        );
    if (scale >= 1) return null;
    return ui.TargetImageSize(
      width: math.max(1, (width * scale).round()),
      height: math.max(1, (height * scale).round()),
    );
  }

  Future<Uint8List> _fetchBytes() async {
    if (localPath != null) {
      return normalizeAvifBytes(await File(localPath!).readAsBytes());
    }
    final manager = cacheManager ?? createServerPageCacheManager();
    final file = await manager.getSingleFile(
      fetchUrl,
      key: cacheKey,
      headers: headers ?? const <String, String>{},
    );
    return normalizeAvifBytes(await file.readAsBytes());
  }

  Future<ui.Image> _decodeRgba(CroppedImageData data) async {
    final capped = _sizeFor(data.width, data.height);
    final target =
        textureLimitedSize(
          capped?.width ?? data.width,
          capped?.height ?? data.height,
          await deviceTextureLimit,
        ) ??
        capped;
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      data.rgba,
      data.width,
      data.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
      targetWidth: target?.width,
      targetHeight: target?.height,
    );
    return completer.future;
  }

  /// The page with its borders, decoded by the system within [_sizeFor].
  Future<ui.Image> _decodeEncoded(
    Uint8List bytes,
    ImageDecoderCallback decode, {
    double spare = 1,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await decodeWithinTextureLimit(
      buffer,
      decode,
      getTargetSize: (width, height) =>
          _sizeFor(width, height, spare: spare) ?? const ui.TargetImageSize(),
    );
    final frame = await codec.getNextFrame().whenComplete(codec.dispose);
    return frame.image;
  }

  @override
  bool operator ==(Object other) =>
      other is CroppedImageProvider &&
      other.cacheKey == cacheKey &&
      other.localPath == localPath &&
      other.threshold == threshold &&
      other.scale == scale &&
      other.targetWidth == targetWidth &&
      other.targetHeight == targetHeight &&
      other.decodeCap == decodeCap;

  @override
  int get hashCode => Object.hash(
    cacheKey,
    localPath,
    threshold,
    scale,
    targetWidth,
    targetHeight,
    decodeCap,
  );

  @override
  String toString() => 'CroppedImageProvider($cacheKey, t:$threshold)';
}
