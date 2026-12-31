// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/blurred_cover.dart';
import 'package:material_ui/material_ui.dart';

const _cover = AssetImage('assets/translation/clean-original.jpg');

void main() {
  /// What the header showed before: the blur as part of every frame.
  Widget everyFrame(ImageProvider image) => ClipRect(
    child: ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Image(
        image: image,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      ),
    ),
  );

  final key = GlobalKey();
  Future<GlobalKey> show(WidgetTester tester, Widget child, Size size) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: size,
            child: RepaintBoundary(key: key, child: child),
          ),
        ),
      ),
    );
    return key;
  }

  Future<Uint8List> pixels(WidgetTester tester, GlobalKey key) async =>
      (await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage();
        final folder = Platform.environment['BLUR_PICTURES'];
        if (folder != null) {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '$folder/blur-${key.hashCode}.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
        }
        final data = await image.toByteData();
        return data!.buffer.asUint8List();
      }))!;

  Future<void> load(WidgetTester tester, ImageProvider image) =>
      tester.runAsync(() async {
        final done = Completer<void>();
        image
            .resolve(ImageConfiguration.empty)
            .addListener(ImageStreamListener((_, _) => done.complete()));
        await done.future;
      });

  Finder picture() => find.descendant(
    of: find.byType(BlurredCover),
    matching: find.byType(RawImage),
  );

  testWidgets('looks like a blur drawn in every frame', (tester) async {
    const size = Size(390, 300);
    await load(tester, _cover);
    final before = await pixels(
      tester,
      await show(tester, everyFrame(_cover), size),
    );
    final small = ResizeImage(_cover, width: BlurredCover.decodeWidth);
    await load(tester, small);
    final after = await pixels(
      tester,
      await show(tester, BlurredCover(image: small), size),
    );
    expect(after.length, before.length);
    var sum = 0;
    var most = 0;
    for (var i = 0; i < after.length; i++) {
      final difference = (after[i] - before[i]).abs();
      sum += difference;
      if (difference > most) most = difference;
    }
    expect(sum / after.length, lessThan(1.5), reason: 'of 255, on average');
    expect(most, lessThan(16));
  });

  testWidgets('is drawn again only for another size or theme', (tester) async {
    await load(tester, _cover);
    await show(tester, const BlurredCover(image: _cover), const Size(390, 300));
    final first = tester.widget<RawImage>(picture()).image!;
    expect(first.width, lessThan(100));
    expect(tester.layers.whereType<ImageFilterLayer>(), isEmpty);

    await show(tester, const BlurredCover(image: _cover), const Size(390, 300));
    expect(tester.widget<RawImage>(picture()).image, same(first));

    await show(tester, const BlurredCover(image: _cover), const Size(700, 200));
    final wide = tester.widget<RawImage>(picture()).image!;
    expect(wide.width / wide.height, closeTo(3.5, .01));
    expect(first.debugDisposed, isTrue);

    await show(
      tester,
      const BlurredCover(image: _cover, grey: true),
      const Size(700, 200),
    );
    expect(tester.widget<RawImage>(picture()).image, isNot(same(wide)));
  });

  testWidgets('a cover that fails leaves the page as it is', (tester) async {
    await show(
      tester,
      const BlurredCover(image: AssetImage('assets/nothing.png')),
      const Size(390, 300),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(picture(), findsNothing);
  });
}
