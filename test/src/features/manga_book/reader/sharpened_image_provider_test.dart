// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/sharpened_image_provider.dart';

const _size = 16;

/// A grey page with one soft vertical edge, as a blurry scan has: dark grey
/// (80) on the left, light grey (170) on the right, three pixels of blur in
/// between. Flat everywhere else, apart from [bump], one pixel slightly
/// lighter than the flat around it (as JPEG noise is).
Future<ui.Image> _softEdgeImage({int bump = 0}) {
  const ramp = {6: 90, 7: 125, 8: 160};
  final pixels = Uint8List(_size * _size * 4);
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      final i = (y * _size + x) * 4;
      var v = ramp[x] ?? (x < 6 ? 80 : 170);
      if (x == 2 && y == 2) v += bump;
      pixels
        ..[i] = v
        ..[i + 1] = v
        ..[i + 2] = v
        ..[i + 3] = 255;
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    _size,
    _size,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

Future<int> _grey(ui.Image image, int x, int y) async {
  final data = await image.toByteData();
  return data!.getUint8((y * image.width + x) * 4);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sharpenedPage', () {
    final page = MemoryImage(Uint8List(1));

    test('off keeps the page provider itself', () {
      expect(sharpenedPage(page, PageSharpen.off), same(page));
    });

    test('a level wraps it, and equal settings give equal keys', () async {
      final low = sharpenedPage(page, PageSharpen.low);
      expect(low, isA<SharpenedImageProvider>());
      expect(low, sharpenedPage(page, PageSharpen.low));
      expect(low, isNot(sharpenedPage(page, PageSharpen.high)));

      final config = ImageConfiguration.empty;
      expect(
        await low.obtainKey(config),
        await sharpenedPage(page, PageSharpen.low).obtainKey(config),
      );
      expect(
        await low.obtainKey(config),
        isNot(await sharpenedPage(page, PageSharpen.high).obtainKey(config)),
      );
    });
  });

  group('sharpenImage', () {
    const row = _size ~/ 2;

    test('makes a soft edge steeper and leaves flat areas alone', () async {
      final sharp = await sharpenImage(
        await _softEdgeImage(),
        PageSharpen.high.amount,
      );
      expect(sharp, isNotNull);
      expect(sharp!.width, _size);
      expect(sharp.height, _size);

      // Either side of the blur: the dark side darker, the light side
      // lighter.
      expect(await _grey(sharp, 6, row), lessThan(90));
      expect(await _grey(sharp, 8, row), greaterThan(160));
      // Away from it nothing changes.
      expect(await _grey(sharp, 2, row), 80);
      expect(await _grey(sharp, _size - 3, row), 170);
    });

    test(
      'never goes past the colours around it, so lines get no halo',
      () async {
        final sharp = await sharpenImage(
          await _softEdgeImage(),
          PageSharpen.high.amount,
        );
        for (var x = 0; x < _size; x++) {
          final v = await _grey(sharp!, x, row);
          expect(v, inInclusiveRange(80, 170), reason: 'pixel $x');
        }
      },
    );

    test('leaves small noise alone', () async {
      final sharp = await sharpenImage(
        await _softEdgeImage(bump: 3),
        PageSharpen.high.amount,
      );
      expect(await _grey(sharp!, 2, 2), 83);
      expect(await _grey(sharp, 3, 2), 80);
    });

    test('a stronger level sharpens more', () async {
      final source = await _softEdgeImage();
      final low = await sharpenImage(source, PageSharpen.low.amount);
      final high = await sharpenImage(source, PageSharpen.high.amount);
      expect(await _grey(high!, 6, row), lessThan(await _grey(low!, 6, row)));
    });
  });
}
