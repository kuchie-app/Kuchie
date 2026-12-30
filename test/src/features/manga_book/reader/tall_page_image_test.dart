// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/infinity_continuous/tall_page_image.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _strips = MethodChannel('kuchie/page_strips');
const _width = 8;
const _height = 10000;

/// The colour of a row, so a strip shown in the wrong place is seen.
int _shade(int y) => y ~/ 50;

void main() {
  late Directory folder;
  late String path;
  late SharedPreferences preferences;
  final calls = <MethodCall>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    calls.clear();
    folder = Directory.systemTemp.createTempSync('kuchie-tall-');
    final page = img.Image(width: _width, height: _height);
    for (final pixel in page) {
      pixel.setRgb(_shade(pixel.y), 0, 0);
    }
    path = '${folder.path}/page.png';
    File(path).writeAsBytesSync(img.encodePng(page));
  });
  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    folder.deleteSync(recursive: true);
  });

  Uint8List strip(int top, int height) {
    final rgba = Uint8List(_width * height * 4);
    for (var i = 0; i < rgba.length; i += 4) {
      rgba[i] = _shade(top + i ~/ (_width * 4));
      rgba[i + 3] = 255;
    }
    return rgba;
  }

  /// Shows the page and gives the red of each shown strip's top row.
  Future<List<int>> show(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call) native,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_strips, (
      call,
    ) {
      calls.add(call);
      return native(call);
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _strips,
        null,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          home: SingleChildScrollView(
            child: TallPageImage(
              cacheKey: path,
              probe: () async =>
                  (path: path, size: const Size(_width * 1.0, _height * 1.0)),
              limit: 8192,
              crossAxisExtent: 4,
              horizontal: false,
              naturalSize: false,
              placeholder: const SizedBox(height: 600),
              stripLoading: const SizedBox(),
              onSize: (_) {},
              fallback: const Text('whole'),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    expect(find.text('whole'), findsNothing);
    final shades = <int>[];
    await tester.runAsync(() async {
      for (final raw in tester.widgetList<RawImage>(find.byType(RawImage))) {
        final image = raw.image;
        if (image == null) continue;
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        shades.add(data!.getUint8(0));
      }
    });
    return shades;
  }

  testWidgets('an iPhone gets the strips near the screen from the system', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final shades = await show(tester, (call) async {
        final arguments = call.arguments as Map;
        final height = arguments['height'] as int;
        return {
          'rgba': strip(arguments['top'] as int, height),
          'width': _width,
          'height': height,
        };
      });
      expect(shades.first, _shade(0));
      expect(calls, isNotEmpty);
      expect(calls.map((call) => call.method).toSet(), {'decodeStrip'});
      final first = calls.first.arguments as Map;
      expect((first['path'], first['top'], first['height']), (path, 0, 4096));
      // The last strip starts 4096 points down, far from the screen.
      expect(
        calls.map((call) => (call.arguments as Map)['top']),
        isNot(contains(8192)),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a page the system cannot cut is cut in Dart', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final shades = await show(
        tester,
        (_) async => throw PlatformException(code: 'strip_failed'),
      );
      expect(shades.first, _shade(0));
      // Asked once, then not again for this page.
      expect(calls, hasLength(1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
