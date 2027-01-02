// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_overlay.dart';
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

  /// Lets decoding, which runs outside the test's clock, go on.
  Future<void> settle(WidgetTester tester, [int rounds = 40]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump();
    }
  }

  /// The red of each shown strip's top row.
  Future<List<int>> shownShades(WidgetTester tester) async {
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

  /// The shades [shownShades] gives for the strips from [first] to [last].
  List<int> strips(int first, int last) => [
    for (var i = first; i <= last; i++) _shade(i * 1024),
  ];

  Future<Object?> cut(MethodCall call) async {
    final arguments = call.arguments as Map;
    final height = arguments['height'] as int;
    return {
      'rgba': strip(arguments['top'] as int, height),
      'width': _width,
      'height': height,
    };
  }

  /// The first row of each strip asked from the system.
  List<Object?> tops() => [
    for (final call in calls)
      if (call.method == 'decodeStrip') (call.arguments as Map)['top'],
  ];

  Future<void> pumpPage(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call) native, {
    int limit = 8192,
    bool splitLongPages = false,
    double crossAxisExtent = 4,
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_strips, (
      call,
    ) {
      calls.add(call);
      return call.method == 'release' ? null : native(call);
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
              pageUrl: 'page-address',
              probe: () async =>
                  (path: path, size: const Size(_width * 1.0, _height * 1.0)),
              limit: limit,
              splitLongPages: splitLongPages,
              crossAxisExtent: crossAxisExtent,
              horizontal: false,
              naturalSize: false,
              placeholder: const SizedBox(height: 600),
              stripLoading: const Text('loading'),
              onSize: (_) {},
              fallback: const Text('whole'),
            ),
          ),
        ),
      ),
    );
  }

  /// Shows a page the GPU cannot take whole and gives its [shownShades].
  Future<List<int>> show(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call) native,
  ) async {
    await pumpPage(tester, native);
    await settle(tester);
    expect(find.text('whole'), findsNothing);
    return shownShades(tester);
  }

  ScrollPosition scroll(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable)).position;

  testWidgets('an iPhone gets the strips near the screen from the system', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final shades = await show(tester, cut);
      expect(shades, strips(0, 2));
      // The other strips are far from the screen.
      expect(tops(), [0, 1024, 2048]);
      final first = calls.first.arguments as Map;
      expect((first['path'], first['height']), (path, 1024));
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
      expect(tops(), hasLength(3));
      // Not asked again for this page.
      scroll(tester).jumpTo(scroll(tester).maxScrollExtent);
      await settle(tester);
      expect(await shownShades(tester), strips(7, 9));
      expect(tops(), hasLength(3));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  group('on an iPhone, a long page the GPU could take whole', () {
    testWidgets('is cut too, and only strips near the screen are kept', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpPage(tester, cut, limit: 16384, splitLongPages: true);
        await settle(tester);
        expect(find.text('whole'), findsNothing);
        // 1200 of the page's 5000 points are near: its first 2400 rows.
        expect(await shownShades(tester), strips(0, 2));
        expect(tops(), [0, 1024, 2048]);

        scroll(tester).jumpTo(scroll(tester).maxScrollExtent);
        await settle(tester);
        expect(await shownShades(tester), strips(7, 9));
        expect(tops(), [0, 1024, 2048, 7168, 8192, 9216]);

        scroll(tester).jumpTo(0);
        await settle(tester);
        expect(await shownShades(tester), strips(0, 2));
        // They were still in the image cache.
        expect(tops(), hasLength(6));
        expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
        expect(find.text('loading'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('has one loading sign for all strips still to come', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final later = Completer<void>();
        await pumpPage(
          tester,
          (call) async {
            if ((call.arguments as Map)['top'] as int >= 4096) {
              await later.future;
            }
            return cut(call);
          },
          limit: 16384,
          splitLongPages: true,
        );
        await settle(tester);
        scroll(tester).jumpTo(2600);
        await settle(tester, 10);
        // 4 to 7 are still being decoded.
        expect(await shownShades(tester), strips(3, 3));
        expect(find.text('loading'), findsOneWidget);
        later.complete();
        await settle(tester);
        expect(find.text('loading'), findsNothing);
        expect(await shownShades(tester), strips(3, 7));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('left before it was decoded still shows on return', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final first = Completer<void>();
        await pumpPage(
          tester,
          (call) async {
            await first.future;
            return cut(call);
          },
          limit: 16384,
          splitLongPages: true,
        );
        await settle(tester, 5);
        expect(tops(), hasLength(3));
        await tester.pumpWidget(const SizedBox());
        first.complete();
        await settle(tester, 10);

        await pumpPage(tester, cut, limit: 16384, splitLongPages: true);
        await settle(tester);
        expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
        expect(await shownShades(tester), strips(0, 2));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('shows whole when the system cannot cut it', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpPage(
          tester,
          (_) async => throw PlatformException(code: 'strip_failed'),
          limit: 16384,
          splitLongPages: true,
        );
        await settle(tester, 15);
        expect(find.text('whole'), findsOneWidget);
        expect(tops(), hasLength(3));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('shows whole when it is much wider than the screen', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpPage(
          tester,
          cut,
          limit: 16384,
          splitLongPages: true,
          crossAxisExtent: 2,
        );
        await settle(tester, 15);
        expect(find.text('whole'), findsOneWidget);
        expect(calls, isEmpty);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('shows whole when the reader does not ask for strips', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpPage(tester, cut, limit: 16384);
        await settle(tester, 15);
        expect(find.text('whole'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  testWidgets('elsewhere a page the GPU takes stays whole', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await pumpPage(tester, cut, limit: 16384, splitLongPages: true);
      await settle(tester, 15);
      expect(find.text('whole'), findsOneWidget);
      expect(calls, isEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('strips find the translation saved under the page address', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await show(tester, cut);
      final overlay = tester.widget<PageTranslationOverlay>(
        find.byType(PageTranslationOverlay),
      );
      expect(overlay.imageUrl, 'page-address');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
