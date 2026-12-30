// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_hold_gesture_detector.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/double_page_view.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/paged_display_window.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/paged_reader_viewport.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/paged_spread_mapping.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_page_loader.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_wrapper.dart';
import 'package:kuchie/src/utils/page_decode_cap.dart';
import 'package:kuchie/src/utils/platform/image_memory.dart';
import 'package:material_ui/material_ui.dart';

import 'reader_test_fixtures.dart';

/// Reader pages ask whether translation is on: here it is off.
class _Ltr extends StatelessWidget {
  const _Ltr({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [pageTranslationActiveProvider.overrideWithValue(false)],
    child: Directionality(textDirection: TextDirection.ltr, child: child),
  );
}

const _png1x1 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII=';

List<String> _localPages(int count) {
  final dir = Directory.systemTemp.createTempSync('kuchie-paged-reader-');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final bytes = base64Decode(_png1x1);
  return [
    for (var i = 0; i < count; i++)
      (File('${dir.path}/$i.png')..writeAsBytesSync(bytes)).uri.toString(),
  ];
}

ReaderInputCallbacks _callbacks({ValueChanged<Offset>? onLongPressStart}) =>
    ReaderInputCallbacks(
      onTap: () {},
      onLongPressStart: onLongPressStart ?? (_) {},
      onLongPressMoveUpdate: (_) {},
      onLongPressEnd: () {},
      onLongPressCancel: () {},
      onNext: () {},
      onPrevious: () {},
      onNextBoundary: () => false,
      onPreviousBoundary: () => false,
      navigationLayout: ReaderNavigationLayout.disabled,
      tapInvert: TapInvert.none,
      smallerTapZones: false,
    );

Future<void> _pumpViewport(
  WidgetTester tester, {
  required PagedReaderController controller,
  required SpreadMapping mapping,
  required List<String> pages,
  required int initialDisplayIndex,
  required ValueChanged<int> onRawPageChanged,
  required ReaderInputCallbacks callbacks,
  bool animateTransitions = false,
  bool pagesAtNaturalSize = false,
}) async {
  final window = buildPagedDisplayWindow(
    chapters: [
      WindowChapter(
        chapterId: 1,
        chapterName: 'c1',
        mapping: mapping,
        pages: pages,
      ),
    ],
    forceTransition: false,
  );
  final viewport = ReaderInputScope(
    callbacks: callbacks,
    child: SizedBox(
      width: 300,
      height: 500,
      child: PagedReaderViewport(
        controller: controller,
        window: window,
        initialDisplayIndex: initialDisplayIndex,
        axis: Axis.horizontal,
        reverse: false,
        animateTransitions: animateTransitions,
        pageFit: BoxFit.contain,
        pageSize: null,
        pagesAtNaturalSize: pagesAtNaturalSize,
        mouseScrollSpeed: 1.7,
        centerMargin: CenterMarginType.none,
        rotateWide: false,
        rotateWideInvert: false,
        reversePair: false,
        offsetDoublePages: false,
        cropBorders: false,
        onPageWide: (_, _, _) {},
        onChapterPageChanged: (_, raw) => onRawPageChanged(raw),
        transitionBuilder: (_) => const SizedBox.shrink(),
        pinchEnabled: true,
        doubleTapToZoom: true,
        disableZoomIn: false,
        disableZoomOut: false,
        navigateToPan: true,
        clock: tester.binding.clock.now,
      ),
    ),
  );
  await tester.pumpWidget(StillLoaders(child: _Ltr(child: viewport)));
  await tester.pump();
}

void main() {
  Future<List<double>> strandAndSettle(
    WidgetTester tester,
    PagedReaderController controller,
    double progress,
  ) async {
    controller.debugStrand(progress);
    await tester.pumpAndSettle();
    return [
      for (final transform in tester.widgetList<Transform>(
        find.ancestor(
          of: find.byType(ClipRect),
          matching: find.byType(Transform),
        ),
      ))
        transform.transform.storage[12],
    ];
  }

  testWidgets('a page shows its loading sign until it is decoded', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      (_) async => null,
    );
    final pages = _localPages(1);
    File(
      Uri.parse(pages.single).toFilePath(),
    ).writeAsBytesSync(img.encodePng(img.Image(width: 2, height: 3)));
    await _pumpViewport(
      tester,
      controller: PagedReaderController(),
      mapping: buildSpreadMapping(
        pageCount: 1,
        doublePages: false,
        splitWide: false,
        splitInvert: false,
        isWide: (_) => false,
      ),
      pages: pages,
      initialDisplayIndex: 0,
      onRawPageChanged: (_) {},
      callbacks: _callbacks(),
    );
    // The file is there, its picture not yet: never an empty screen.
    expect(find.byType(ReaderPageLoader), findsOneWidget);

    for (var i = 0; i < 50 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.byType(ReaderPageLoader), findsNothing);
  });

  testWidgets('only a small device limits the size of its pages', (
    tester,
  ) async {
    addTearDown(() => debugDeviceMemory = null);
    Future<PageDecodeCap?> capOn(
      int memory, {
      bool originalSize = false,
    }) async {
      debugDeviceMemory = memory;
      await tester.pumpWidget(const SizedBox());
      await _pumpViewport(
        tester,
        controller: PagedReaderController(),
        mapping: buildSpreadMapping(
          pageCount: 1,
          doublePages: false,
          splitWide: false,
          splitInvert: false,
          isWide: (_) => false,
        ),
        pages: _localPages(1),
        initialDisplayIndex: 0,
        onRawPageChanged: (_) {},
        callbacks: _callbacks(),
        pagesAtNaturalSize: originalSize,
      );
      return tester
          .widget<DoublePageView>(find.byType(DoublePageView))
          .decodeCap;
    }

    const threeGb = 2960 * 1000 * 1000;
    expect(await capOn(threeGb), isNotNull);
    expect(await capOn(threeGb, originalSize: true), isNull);
    expect(await capOn(5900 * 1000 * 1000), isNull);
  });

  testWidgets('a touch that stops a page turn does not become a long press', (
    tester,
  ) async {
    final pages = _localPages(3);
    final mapping = buildSpreadMapping(
      pageCount: pages.length,
      doublePages: false,
      splitWide: false,
      splitInvert: false,
      isWide: (_) => false,
    );
    var holds = 0;
    await _pumpViewport(
      tester,
      controller: PagedReaderController(),
      mapping: mapping,
      pages: pages,
      initialDisplayIndex: 0,
      onRawPageChanged: (_) {},
      callbacks: _callbacks(onLongPressStart: (_) => holds++),
      animateTransitions: true,
    );
    final center = tester.getCenter(find.byType(PagedReaderViewport));
    Future<void> hold() async {
      final gesture = await tester.startGesture(center);
      await tester.pump(
        kReaderLongPressDelay + const Duration(milliseconds: 50),
      );
      await gesture.up();
      await tester.pump();
    }

    // Release a swipe, then catch the page while it is still settling.
    await tester.dragFrom(center, const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await hold();
    expect(holds, 0);

    // On a still page, a hold opens the page actions.
    await tester.pumpAndSettle();
    await hold();
    expect(holds, 1);
  });

  testWidgets('a barely-started turn snaps back instead of skipping a page', (
    tester,
  ) async {
    // 0.19 clears the 0.18 turn threshold, so recovering through the normal
    // settle logic would advance the page.
    final pages = _localPages(3);
    final mapping = buildSpreadMapping(
      pageCount: pages.length,
      doublePages: false,
      splitWide: false,
      splitInvert: false,
      isWide: (_) => false,
    );
    final controller = PagedReaderController();
    final seen = <int>[];
    await _pumpViewport(
      tester,
      controller: controller,
      mapping: mapping,
      pages: pages,
      initialDisplayIndex: 0,
      onRawPageChanged: seen.add,
      callbacks: _callbacks(),
    );
    seen.clear();

    await strandAndSettle(tester, controller, 0.19);

    expect(seen, isEmpty, reason: 'recovery moved the reader off the page');
  });

  testWidgets(
    'a zoomed page keeps its zoom beside the current page and loses it two pages away',
    (tester) async {
      final pages = _localPages(4);
      final mapping = buildSpreadMapping(
        pageCount: pages.length,
        doublePages: false,
        splitWide: false,
        splitInvert: false,
        isWide: (_) => false,
      );
      final controller = PagedReaderController();
      final seen = <int>[];
      await _pumpViewport(
        tester,
        controller: controller,
        mapping: mapping,
        pages: pages,
        initialDisplayIndex: 1,
        onRawPageChanged: seen.add,
        callbacks: _callbacks(),
      );
      seen.clear();

      bool drawnZoomed(int visibleIndex) {
        final page = find.byType(DoublePageView).at(visibleIndex);
        final transforms = tester.widgetList<Transform>(
          find.ancestor(of: page, matching: find.byType(Transform)),
        );
        return transforms.any(
          (transform) => (transform.transform.storage[0] - 1.0).abs() > 0.01,
        );
      }

      final center = tester.getCenter(find.byType(PagedReaderViewport));
      await tester.tapAt(center);
      // Let the first tap register while staying inside the double-tap window.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(drawnZoomed(1), isTrue);

      controller.jumpToRaw(2);
      await tester.pumpAndSettle();
      expect(seen.last, 2);

      final gesture = await tester.startGesture(center);
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(drawnZoomed(0), isTrue);
      await gesture.moveBy(const Offset(-100, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      controller.jumpToRaw(3);
      await tester.pumpAndSettle();
      expect(seen.last, 3);
      controller.jumpToRaw(2);
      await tester.pumpAndSettle();
      expect(seen.last, 2);
      controller.jumpToRaw(1);
      await tester.pumpAndSettle();
      expect(seen.last, 1);

      expect(drawnZoomed(1), isFalse);
    },
  );
}
