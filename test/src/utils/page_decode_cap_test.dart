import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:kuchie/src/features/manga_book/presentation/reader/crop/cropped_image_provider.dart';
import 'package:kuchie/src/utils/page_decode_cap.dart';
import 'package:kuchie/src/utils/platform/image_memory.dart';
import 'package:kuchie/src/widgets/server_image.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // An iPhone XR: 414 x 896 points at 2x.
  final xr = PageDecodeCap.forScreen(const Size(828, 1792));

  test('a large scan is decoded for the screen, a usual page as it is', () {
    final scan = xr.sizeFor(4000, 5600)!;
    expect((scan.width, scan.height), (1792, 2509));
    expect(xr.sizeFor(1100, 1600), isNull);
    // A tall strip in paged mode is not made narrower.
    expect(xr.sizeFor(800, 12000), isNull);
  });

  test('each half of a wide page still fills the screen', () {
    final wide = xr.sizeFor(5000, 3500)!;
    expect(wide.width! / 2, greaterThanOrEqualTo(828));
  });

  test('turning the screen keeps the decoded pages', () {
    expect(PageDecodeCap.forScreen(const Size(1792, 828)), xr);
  });

  group('a page file', () {
    late Directory folder;
    late File page;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('kuchie-page-cap-');
      // A white border around a dark page.
      final picture = img.Image(width: 400, height: 600)
        ..clear(img.ColorRgb8(255, 255, 255));
      img.fillRect(
        picture,
        x1: 50,
        y1: 50,
        x2: 349,
        y2: 549,
        color: img.ColorRgb8(20, 20, 20),
      );
      page = File('${folder.path}/page.png')
        ..writeAsBytesSync(img.encodePng(picture));
    });
    tearDown(() => folder.deleteSync(recursive: true));

    Future<Size> decoded(WidgetTester tester, ImageProvider provider) async {
      final size = await tester.runAsync(() async {
        final stream = provider.resolve(ImageConfiguration.empty);
        final info = await stream.firstFrame();
        final size = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
        info.dispose();
        return size;
      });
      return size!;
    }

    const cap = PageDecodeCap(width: 200, wideWidth: 300);

    testWidgets('is decoded within the cap, apart from its own size', (
      tester,
    ) async {
      final own = FileImage(page);
      expect(
        await decoded(tester, CappedPageImageProvider(own, cap)),
        const Size(200, 300),
      );
      expect(await decoded(tester, own), const Size(400, 600));
    });

    testWidgets('is decoded within the cap before its borders go', (
      tester,
    ) async {
      CroppedImageProvider cropped(PageDecodeCap? cap) => CroppedImageProvider(
        fetchUrl: page.uri.toString(),
        cacheKey: page.path,
        localPath: page.path,
        decodeCap: cap,
      );
      final whole = await decoded(tester, cropped(null));
      expect(whole.width, inInclusiveRange(290, 320));
      final small = await decoded(tester, cropped(cap));
      // Three quarters of the page's 400 pixels are artwork.
      expect(small.width, closeTo(150, 2));
      expect(
        small.height / small.width,
        closeTo(whole.height / whole.width, 0.03),
      );
    });

    testWidgets('gets the cap from the reader through ServerImage', (
      tester,
    ) async {
      late ImageProvider shown;
      Future<void> pump(PageDecodeCap? cap) => tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: ServerImage(
              imageUrl: page.uri.toString(),
              decodeCap: cap,
              imageBuilder: (_, provider) {
                shown = provider;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await pump(cap);
      expect(await decoded(tester, shown), const Size(200, 300));
      await pump(null);
      expect(await decoded(tester, shown), const Size(400, 600));
    });
  });

  testWidgets('only a device with little memory has a cap', (tester) async {
    addTearDown(() => debugDeviceMemory = null);
    PageDecodeCap? cap;
    Future<void> pump(int? memory) {
      debugDeviceMemory = memory;
      return tester.pumpWidget(
        MaterialApp(
          home: Builder(
            key: ValueKey(memory),
            builder: (context) {
              cap = PageDecodeCap.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
    }

    await pump(2800 * 1000 * 1000);
    expect(cap, isNotNull);
    await pump(6 * 1000 * 1000 * 1000);
    expect(cap, isNull);
    await pump(null);
    expect(cap, isNull);
  });
}

extension on ImageStream {
  Future<ImageInfo> firstFrame() {
    final done = Completer<ImageInfo>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      removeListener(listener);
      done.complete(info);
    }, onError: (error, stack) => done.completeError(error, stack));
    addListener(listener);
    return done.future;
  }
}
