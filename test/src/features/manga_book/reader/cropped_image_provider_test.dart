// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kuchie/src/features/manga_book/presentation/reader/crop/crop_isolate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/crop/cropped_image_provider.dart';

/// A page of 300 x 420 with artwork inside white borders that differ on
/// every side.
img.Image _page({bool borders = true}) {
  final page = img.Image(width: 300, height: 420)
    ..clear(img.ColorRgb8(255, 255, 255));
  final (left, top, right, bottom) = borders
      ? (31, 47, 279, 401)
      : (0, 0, 300, 420);
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      page.setPixelRgb(x, y, x % 200, y % 180, (x + y) % 160);
    }
  }
  return page;
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('kuchie-crop-'));
  tearDown(() => folder.deleteSync(recursive: true));

  CroppedImageProvider provider(
    List<int> bytes, {
    int? targetWidth,
    int? targetHeight,
  }) {
    final file = File('${folder.path}/${folder.listSync().length}.page')
      ..writeAsBytesSync(bytes);
    return CroppedImageProvider(
      fetchUrl: file.uri.toString(),
      cacheKey: file.path,
      localPath: file.path,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
  }

  Future<ui.Image> shown(
    WidgetTester tester,
    CroppedImageProvider page,
  ) async => (await tester.runAsync(() => _firstImage(page)))!;

  Future<List<int>> pixels(WidgetTester tester, ui.Image image) async {
    final data = await tester.runAsync(image.toByteData);
    return data!.buffer.asUint8List();
  }

  testWidgets('a page is cropped to the same pixels as in Dart', (
    tester,
  ) async {
    final png = img.encodePng(_page());
    final expected = (await tester.runAsync(() => cropImageBytes(png)))!;
    expect((expected.width, expected.height), (248, 354));

    final image = await shown(tester, provider(png));
    expect((image.width, image.height), (248, 354));
    expect(await pixels(tester, image), expected.rgba);
  });

  testWidgets('a JPEG loses the same borders as in Dart', (tester) async {
    final jpeg = img.encodeJpg(_page(), quality: 80);
    final expected = (await tester.runAsync(() => cropImageBytes(jpeg)))!;
    final image = await shown(tester, provider(jpeg));
    expect(image.width, closeTo(expected.width, 2));
    expect(image.height, closeTo(expected.height, 2));
  });

  testWidgets('a page without borders keeps its size', (tester) async {
    final png = img.encodePng(_page(borders: false));
    final image = await shown(tester, provider(png));
    expect((image.width, image.height), (300, 420));
  });

  testWidgets('a page is made smaller for the strip, never larger', (
    tester,
  ) async {
    final cropped = img.encodePng(_page());
    final whole = img.encodePng(_page(borders: false));
    for (final (bytes, target, width, height) in [
      (cropped, 124, 124, 177),
      (whole, 150, 150, 210),
      (cropped, 900, 248, 354),
      (whole, 900, 300, 420),
    ]) {
      final image = await shown(tester, provider(bytes, targetWidth: target));
      expect(image.width, width);
      expect(image.height, closeTo(height, 2));
    }
    final flat = await shown(tester, provider(cropped, targetHeight: 177));
    expect((flat.width, flat.height), (124, 177));
  });

  testWidgets('a format only Dart reads is still cropped', (tester) async {
    final image = await shown(tester, provider(img.encodeTiff(_page())));
    expect((image.width, image.height), (248, 354));
  });

  testWidgets('pages are cropped one after another', (tester) async {
    final png = img.encodePng(_page());
    await tester.runAsync(() async {
      final hold = Completer<void>();
      final started = <int>[];
      Future<ui.Image> crop(int page) {
        final source = provider(png);
        return _firstOf(
          source.loadImage(source, (buffer, {getTargetSize}) async {
            started.add(page);
            if (page == 0) await hold.future;
            return ui.instantiateImageCodecWithSize(
              buffer,
              getTargetSize: getTargetSize,
            );
          }),
        );
      }

      final first = crop(0);
      while (started.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final others = [crop(1), crop(2)];
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(started, [0]);
      hold.complete();
      await Future.wait([first, ...others]);
      expect(started.toSet(), {0, 1, 2});
    });
  });

  testWidgets('a broken page fails and lets the next one through', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await expectLater(
        _firstImage(provider(List.filled(500, 7))),
        throwsA(anything),
      );
    });
    final image = await shown(tester, provider(img.encodePng(_page())));
    expect(image.width, 248);
  });
}

Future<ui.Image> _firstImage(ImageProvider provider) =>
    _firstOf(provider.resolve(ImageConfiguration.empty));

Future<ui.Image> _firstOf(Object source) {
  final done = Completer<ui.Image>();
  final listener = ImageStreamListener(
    (info, _) => done.complete(info.image.clone()),
    onError: (error, stack) => done.completeError(error, stack),
  );
  switch (source) {
    case ImageStream():
      source.addListener(listener);
    case ImageStreamCompleter():
      source.addListener(listener);
  }
  return done.future;
}
