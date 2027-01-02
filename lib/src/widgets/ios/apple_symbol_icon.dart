// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// One of the system's icons as the glass tab bar shows it, in the colour of
/// the icons around it. [fallback] stands in where the system has none.
class AppleSymbolIcon extends StatelessWidget {
  const AppleSymbolIcon(
    this.symbol, {
    super.key,
    required this.fallback,
    this.size = 22,
  });

  final String symbol;
  final IconData fallback;

  /// The height it takes, as an [Icon] of this size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: size,
    child: Image(
      image: _AppleSymbolImage(
        symbol,
        size: size,
        scale: MediaQuery.devicePixelRatioOf(context),
      ),
      color: IconTheme.of(context).color,
      fit: BoxFit.scaleDown,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => Icon(fallback, size: size),
    ),
  );
}

@immutable
class _AppleSymbolImage extends ImageProvider<_AppleSymbolImage> {
  const _AppleSymbolImage(this.name, {required this.size, required this.scale});

  final String name;
  final double size;
  final double scale;

  @override
  Future<_AppleSymbolImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _AppleSymbolImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: key.scale,
    debugLabel: key.name,
  );

  static Future<ui.Codec> _load(
    _AppleSymbolImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      final png = await const MethodChannel('kuchie/apple_liquid_glass')
          .invokeMethod<Uint8List>('symbolImage', {
            'name': key.name,
            'size': key.size,
            'scale': key.scale,
          });
      if (png == null) throw StateError('No symbol ${key.name}');
      return await decode(await ui.ImmutableBuffer.fromUint8List(png));
    } catch (_) {
      // Asked again the next time it shows.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _AppleSymbolImage &&
      other.name == name &&
      other.size == size &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(name, size, scale);
}
