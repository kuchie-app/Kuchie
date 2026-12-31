// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/sharpened_image_provider.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/use_sharpened_page.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  group('Default', () {
    Future<PageSharpen?> stored(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container.read(pageSharpenKeyProvider);
    }

    test('a new install reads Auto', () async {
      expect(await stored({}), PageSharpen.auto);
    });

    test('a level the reader picked is kept', () async {
      expect(
        await stored({'pageSharpen': PageSharpen.off.index}),
        PageSharpen.off,
      );
      expect(
        await stored({'pageSharpen': PageSharpen.high.index}),
        PageSharpen.high,
      );
    });
  });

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

    test('passes asked for at once take turns and all finish', () async {
      final source = await _softEdgeImage();
      final levels = [PageSharpen.high, PageSharpen.low, PageSharpen.medium];
      final passes = await Future.wait([
        for (final level in levels) sharpenImage(source, level.amount),
      ]);
      expect(passes, everyElement(isNotNull));
      // Each one is its own level's result.
      final dark = [for (final pass in passes) await _grey(pass!, 6, row)];
      expect(dark[0], lessThan(dark[2]));
      expect(dark[2], lessThan(dark[1]));
    });
  });

  group('Auto', () {
    test('sharpens only pages shown larger than their own pixels', () {
      expect(autoSharpenFor(0.5), PageSharpen.off);
      expect(autoSharpenFor(1.1), PageSharpen.off);
      // 1179-px screen: an 875-px page, a 600-px one, a 450-px one.
      expect(autoSharpenFor(1179 / 875), PageSharpen.low);
      expect(autoSharpenFor(1179 / 600), PageSharpen.medium);
      expect(autoSharpenFor(1179 / 450), PageSharpen.high);
    });

    test('a chosen level stays; Auto waits for the size', () {
      expect(shownSharpen(PageSharpen.medium, 1), PageSharpen.medium);
      expect(shownSharpen(PageSharpen.off, 3), PageSharpen.off);
      expect(shownSharpen(PageSharpen.auto, null), PageSharpen.off);
      expect(shownSharpen(PageSharpen.auto, double.infinity), PageSharpen.off);
      expect(shownSharpen(PageSharpen.auto, 2.5), PageSharpen.high);
    });

    test('is never handed on as a level of its own', () {
      final page = MemoryImage(Uint8List(1));
      expect(sharpenedPage(page, PageSharpen.auto), same(page));
    });

    test('remembers a bounded number of page sizes', () {
      forgetSeenPageSizes();
      addTearDown(forgetSeenPageSizes);
      for (var i = 0; i < 400; i++) {
        rememberPageSize('page $i', Size(i.toDouble(), 1));
      }
      expect(seenPageSize('page 399'), const Size(399, 1));
      expect(seenPageSize('page 0'), isNull);
      expect(seenPageSize(null), isNull);
    });
  });

  group('a page decoded for something else', () {
    late ui.Image picture;
    final cache = PaintingBinding.instance.imageCache;

    setUp(() async {
      cache
        ..clear()
        ..clearLiveImages();
      picture = await _softEdgeImage();
    });

    test('is sharpened from that decode while it is shown', () async {
      final page = _CountingPage(picture);
      final stream = page.resolve(ImageConfiguration.empty);
      final held = ImageStreamListener((info, _) => info.dispose());
      stream.addListener(held);
      await _frameOf(SharpenedImageProvider(page, PageSharpen.high.amount));
      expect(page.loads, 1);
      // Still shown: the original stays where it is.
      expect(cache.statusForKey(page).live, isTrue);
      stream.removeListener(held);
    });

    test('gives its place up once nothing shows it', () async {
      final page = _CountingPage(picture);
      final stream = page.resolve(ImageConfiguration.empty);
      final once = ImageStreamListener((info, _) => info.dispose());
      stream.addListener(once);
      await _frameOf(page);
      stream.removeListener(once);
      expect(cache.statusForKey(page).keepAlive, isTrue);

      await _frameOf(SharpenedImageProvider(page, PageSharpen.high.amount));
      expect(page.loads, 1);
      expect(cache.statusForKey(page).untracked, isTrue);
    });

    test('is not kept in the cache when it was never there', () async {
      final page = _CountingPage(picture);
      await _frameOf(SharpenedImageProvider(page, PageSharpen.high.amount));
      expect(page.loads, 1);
      expect(cache.statusForKey(page).untracked, isTrue);
    });
  });

  group('useSharpenedPage', () {
    setUp(forgetSeenPageSizes);
    tearDown(forgetSeenPageSizes);

    Future<ImageProvider> shown(
      WidgetTester tester,
      ImageProvider page,
      PageSharpen level,
    ) async {
      late ImageProvider result;
      await tester.pumpWidget(
        HookBuilder(
          key: UniqueKey(),
          builder: (context) {
            result = useSharpenedPage(
              page,
              level,
              scaleOf: (pixels) => 48 / pixels.width,
            ).image;
            return const SizedBox();
          },
        ),
      );
      return result;
    }

    testWidgets('a chosen level does not measure the page', (tester) async {
      final picture = (await tester.runAsync(_softEdgeImage))!;
      final page = _CountingPage(picture);
      final result = await shown(tester, page, PageSharpen.low);
      expect(result, SharpenedImageProvider(page, PageSharpen.low.amount));
      expect(page.loads, 0);
    });

    testWidgets('Auto shows the page, then its level once measured', (
      tester,
    ) async {
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      final picture = (await tester.runAsync(_softEdgeImage))!;
      final page = _CountingPage(picture);
      // 16 pixels drawn 48 wide: three times its size.
      expect(await shown(tester, page, PageSharpen.auto), same(page));
      late ImageProvider result;
      await tester.pumpWidget(
        HookBuilder(
          builder: (context) {
            result = useSharpenedPage(
              page,
              PageSharpen.auto,
              scaleOf: (pixels) => 48 / pixels.width,
            ).image;
            return const SizedBox();
          },
        ),
      );
      await tester.pump();
      expect(result, SharpenedImageProvider(page, PageSharpen.high.amount));
      expect(page.loads, 1);

      // Back on screen later: the level is known at once.
      expect(
        await shown(tester, page, PageSharpen.auto),
        SharpenedImageProvider(page, PageSharpen.high.amount),
      );
      expect(page.loads, 1);
    });

    testWidgets('Auto keeps one copy of a page it sharpened', (tester) async {
      final cache = PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      final picture = (await tester.runAsync(_softEdgeImage))!;
      final page = _CountingPage(picture);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: HookBuilder(
            builder: (context) => Image(
              image: useSharpenedPage(
                page,
                PageSharpen.auto,
                scaleOf: (pixels) => 48 / pixels.width,
              ).image,
              gaplessPlayback: true,
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      final sharpened = SharpenedImageKey(page, PageSharpen.high.amount);
      expect(cache.statusForKey(sharpened).live, isTrue);
      expect(page.loads, 1);
      // The plain decode is not kept beside the sharpened one.
      expect(cache.statusForKey(page).tracked, isFalse);
    });

    testWidgets('Auto leaves a page at its own size alone', (tester) async {
      final picture = (await tester.runAsync(_softEdgeImage))!;
      final page = _CountingPage(picture);
      late ImageProvider result;
      await tester.pumpWidget(
        HookBuilder(
          builder: (context) {
            result = useSharpenedPage(
              page,
              PageSharpen.auto,
              scaleOf: (pixels) => 16 / pixels.width,
            ).image;
            return const SizedBox();
          },
        ),
      );
      await tester.pump();
      expect(result, same(page));
    });
  });
}

/// A page that counts its decodes and hands out [picture].
class _CountingPage extends ImageProvider<_CountingPage> {
  _CountingPage(this.picture);

  final ui.Image picture;
  int loads = 0;

  @override
  Future<_CountingPage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _CountingPage key,
    ImageDecoderCallback decode,
  ) {
    loads++;
    return OneFrameImageStreamCompleter(
      Future.value(ImageInfo(image: picture.clone())),
    );
  }
}

Future<void> _frameOf(ImageProvider provider) {
  final done = Completer<void>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      info.dispose();
      stream.removeListener(listener);
      done.complete();
    },
    onError: (error, stack) {
      stream.removeListener(listener);
      done.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return done.future;
}
