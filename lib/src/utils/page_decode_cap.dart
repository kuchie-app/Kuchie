// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'platform/image_memory.dart';

/// The widest a paged reader's page is decoded on a device with little
/// memory. A 4000 x 5600 scan takes 90 MB at its own size, and the reader
/// holds the pages either side as well. Capped by the screen it takes 18 MB
/// on an iPhone XR and stays sharp up to twice its size.
@immutable
class PageDecodeCap {
  const PageDecodeCap({required this.width, required this.wideWidth});

  /// The cap for a screen of [pixels]. It is the same whichever way the
  /// screen is held, so turning it does not decode the pages again.
  factory PageDecodeCap.forScreen(Size pixels) => PageDecodeCap(
    width: math.max(pixels.longestSide, pixels.shortestSide * 1.5).round(),
    wideWidth: math.max(pixels.longestSide, pixels.shortestSide * 2.5).round(),
  );

  /// Null on a device with memory to spare: pages keep their own size there.
  static PageDecodeCap? of(BuildContext context) {
    if (!hasLittleMemory) return null;
    final pixels =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    return pixels.isEmpty ? null : PageDecodeCap.forScreen(pixels);
  }

  final int width;

  /// For a page wider than it is tall, which may be shown as two halves that
  /// each fill the screen.
  final int wideWidth;

  /// The size to decode a page of [width] x [height] at; null for its own.
  ui.TargetImageSize? sizeFor(int width, int height) {
    final most = width > height ? wideWidth : this.width;
    if (width <= most) return null;
    return ui.TargetImageSize(
      width: most,
      height: math.max(1, (height * most / width).round()),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PageDecodeCap &&
      other.width == width &&
      other.wideWidth == wideWidth;

  @override
  int get hashCode => Object.hash(width, wideWidth);
}

/// [page] decoded within [cap]. The image cache keeps it apart from the same
/// page at its own size, which the reader's Original size shows.
class CappedPageImageProvider
    extends ImageProvider<({Object page, PageDecodeCap cap})> {
  const CappedPageImageProvider(this.page, this.cap);

  final ImageProvider page;
  final PageDecodeCap cap;

  @override
  Future<({Object page, PageDecodeCap cap})> obtainKey(
    ImageConfiguration configuration,
  ) =>
      // A SynchronousFuture stays synchronous through then.
      page.obtainKey(configuration).then((key) => (page: key, cap: cap));

  @override
  ImageStreamCompleter loadImage(
    ({Object page, PageDecodeCap cap}) key,
    ImageDecoderCallback decode,
  ) => page.loadImage(
    key.page,
    (buffer, {getTargetSize}) => decode(
      buffer,
      getTargetSize: (width, height) =>
          key.cap.sizeFor(width, height) ??
          getTargetSize?.call(width, height) ??
          const ui.TargetImageSize(),
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is CappedPageImageProvider &&
      other.page == page &&
      other.cap == cap;

  @override
  int get hashCode => Object.hash(page, cap);
}
