import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSlider;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/apple_glass_reader_slider.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_top_bar.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/theme/reader_overlay_colors.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reading on a phone lying on its side, the second row of buttons hid a
/// strip of the page.
void main() {
  Future<void> pumpDock(WidgetTester tester, Size size) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ReaderBottomDock(
                currentIndex: 0,
                pageCount: 17,
                floating: true,
                reverseSeekBar: false,
                onChanged: (_) {},
                layout: const ReaderToolbarLayout(
                  {
                    0: ReaderToolbarButton.bookmark,
                    3: ReaderToolbarButton.chapters,
                    5: ReaderToolbarButton.settings,
                    6: ReaderToolbarButton.previousChapter,
                    11: ReaderToolbarButton.nextChapter,
                  },
                  seekBar: (start: 7, length: 4),
                ),
                actionFor: (button) => AppleGlassToolbarAction(
                  id: button.name,
                  symbol: button.symbol,
                  label: button.name,
                  onPressed: () {},
                  fallbackIcon: button.icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Offset at(WidgetTester tester, ReaderToolbarButton button) =>
      tester.getCenter(find.byIcon(button.icon));

  for (final web in [true, false]) {
    testWidgets('the chapter button stays in the middle '
        '${web ? 'beside a menu' : 'of a chapter without a web page'}', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(402, 874)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Align(
              alignment: Alignment.topCenter,
              child: FloatingReaderTopBar(
                chapterTitle: 'Chapter 12',
                onBack: () {},
                onOpenChapters: () {},
                menu: [
                  if (web)
                    AppleGlassToolbarMenuItem(
                      id: 'share',
                      title: 'Share',
                      symbol: 'square.and.arrow.up',
                      fallbackIcon: Icons.share,
                      onSelected: () {},
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      final button = find.byWidgetPredicate(
        (widget) =>
            widget is AppleGlassToolbarButton &&
            widget.id == 'reader-chapter-picker',
      );
      expect(tester.getCenter(button).dx, moreOrLessEquals(201, epsilon: 1));
    });
  }

  testWidgets('a landscape phone puts every button on one line', (
    tester,
  ) async {
    await pumpDock(tester, const Size(874, 402));
    final order = [
      ReaderToolbarButton.bookmark,
      ReaderToolbarButton.previousChapter,
      ReaderToolbarButton.nextChapter,
      ReaderToolbarButton.chapters,
      ReaderToolbarButton.settings,
    ];
    final centers = [for (final b in order) at(tester, b)];
    for (final c in centers) {
      expect(c.dy, centers.first.dy);
    }
    for (var i = 1; i < centers.length; i++) {
      expect(centers[i].dx, greaterThan(centers[i - 1].dx));
    }
  });

  testWidgets('a portrait phone keeps the two rows', (tester) async {
    await pumpDock(tester, const Size(402, 874));
    expect(
      at(tester, ReaderToolbarButton.bookmark).dy,
      lessThan(at(tester, ReaderToolbarButton.previousChapter).dy),
    );
  });

  testWidgets('every control has the same glass colour', (tester) async {
    await pumpDock(tester, const Size(402, 874));
    final buttons = tester.widgetList<AppleGlassToolbarButton>(
      find.byType(AppleGlassToolbarButton),
    );
    final slider = tester.widget<AppleGlassReaderSlider>(
      find.byType(AppleGlassReaderSlider),
    );
    expect(buttons, hasLength(5));
    expect(
      {for (final button in buttons) button.shade, slider.shade},
      {ReaderOverlayColors.glassShade},
    );
    // The artwork shows through, and white icons and large labels stay
    // readable on a white page (3:1, the WCAG minimum for both).
    expect(ReaderOverlayColors.glassShade.a, lessThan(1));
    final onWhite = Color.alphaBlend(
      ReaderOverlayColors.glassShade,
      const Color(0xFFFFFFFF),
    );
    expect(1.05 / (onWhite.computeLuminance() + .05), greaterThanOrEqualTo(3));
  });

  group('with the seek bar at the side', () {
    Future<void> pumpSide(
      WidgetTester tester,
      Size size, {
      bool leftHanded = false,
      double cutout = 0,
      FakeViewPadding? safe,
      Widget? topBar,
      bool glass = true,
      bool sideSeekBar = true,
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..viewPadding = safe ?? FakeViewPadding(left: cutout, right: cutout);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'leftHandedVerticalSeekbar': leftHanded,
      });
      final preferences = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) =>
                AppleGlassScope(available: glass, child: child!),
            home: Scaffold(
              body: ReaderChromeLayout(
                currentIndex: 0,
                pageCount: 17,
                visibility: ValueNotifier(true),
                showSideSeekBar: sideSeekBar,
                onChanged: (_) {},
                onPreviousChapter: () {},
                onNextChapter: () {},
                topBar: (_) => topBar ?? const SizedBox(height: 66),
                bottomBar: (floating) => ReaderBottomDock(
                  currentIndex: 0,
                  pageCount: 17,
                  floating: floating,
                  seekBarAtSide: sideSeekBar,
                  reverseSeekBar: false,
                  onChanged: (_) {},
                  layout: const ReaderToolbarLayout({
                    0: ReaderToolbarButton.bookmark,
                    3: ReaderToolbarButton.chapters,
                    5: ReaderToolbarButton.settings,
                  }),
                  actionFor: (button) => AppleGlassToolbarAction(
                    id: button.name,
                    symbol: button.symbol,
                    label: button.name,
                    onPressed: () {},
                    fallbackIcon: button.icon,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder button(String id) => find.byWidgetPredicate(
      (widget) => widget is AppleGlassToolbarButton && widget.id == id,
    );

    for (final leftHanded in [false, true]) {
      testWidgets(
        'the buttons share a line across from it, left-handed: $leftHanded',
        (tester) async {
          await pumpSide(tester, const Size(402, 874), leftHanded: leftHanded);
          final next = tester.getCenter(button('reader-next-chapter'));
          final others = [
            for (final id in ['bookmark', 'chapters', 'settings'])
              tester.getCenter(button(id)),
          ];
          for (final center in others) {
            expect(center.dy, moreOrLessEquals(next.dy, epsilon: 3));
            expect(center.dx, leftHanded ? greaterThan(201) : lessThan(201));
          }
          // Evenly spaced, in the order of the toolbar.
          expect(
            others[2].dx - others[1].dx,
            moreOrLessEquals(others[1].dx - others[0].dx),
          );
          // The same distance from its edge as the bar has from the other.
          final outer = leftHanded ? 402 - others.last.dx : others.first.dx;
          final bar = leftHanded ? next.dx : 402 - next.dx;
          expect(outer, moreOrLessEquals(bar, epsilon: 1));
        },
      );
    }

    // A closed iPhone Duo keeps its camera and the status bar in 84 points at
    // the right, from the top down; on its side that is the left.
    for (final onSide in [false, true]) {
      for (final (name, glass, sideSeekBar, leftHanded) in [
        ('glass', true, true, false),
        ('glass, left-handed', true, true, true),
        ('glass, seek bar below', true, false, false),
        ('plain', false, true, false),
        ('plain, seek bar below', false, false, false),
      ]) {
        testWidgets('on a closed iPhone Duo${onSide ? ' on its side' : ''} '
            'nothing is under the camera: $name', (tester) async {
          await pumpSide(
            tester,
            onSide ? const Size(678, 466) : const Size(466, 678),
            safe: onSide
                ? const FakeViewPadding(left: 84, bottom: 34)
                : const FakeViewPadding(right: 84, bottom: 34),
            leftHanded: leftHanded,
            glass: glass,
            sideSeekBar: sideSeekBar,
            topBar: FloatingReaderTopBar(
              chapterTitle: 'Chapter 12',
              onBack: () {},
              onOpenChapters: () {},
              menu: [
                AppleGlassToolbarMenuItem(
                  id: 'share',
                  title: 'Share',
                  symbol: 'square.and.arrow.up',
                  fallbackIcon: Icons.share,
                  onSelected: () {},
                ),
              ],
            ),
          );
          final controls = find.byWidgetPredicate(
            (widget) =>
                widget is AppleGlassToolbarButton ||
                widget is IconButton ||
                widget is Slider ||
                widget is CupertinoSlider ||
                widget is AppleGlassReaderSlider,
          );
          expect(controls, findsAtLeastNWidgets(5));
          final rects = [
            for (final element in controls.evaluate())
              tester.getRect(find.byElementPredicate((e) => e == element)),
          ];
          final (from, to) = onSide ? (84.0, 678.0) : (0.0, 466.0 - 84);
          for (final rect in rects) {
            expect(rect.right, lessThanOrEqualTo(to), reason: '$rect');
            expect(rect.left, greaterThanOrEqualTo(from), reason: '$rect');
          }
          // The free side keeps its small margin.
          expect(
            onSide
                ? to - rects.map((rect) => rect.right).reduce(math.max)
                : rects.map((rect) => rect.left).reduce(math.min),
            lessThan(20),
          );
        }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
      }
    }

    testWidgets('an iPad has the same floating buttons', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (_) async => null,
      );
      await pumpSide(tester, const Size(820, 1180));
      // One native slider, two chapter buttons and three others.
      expect(find.byType(UiKitView), findsNWidgets(6));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('on a phone on its side it clears the camera', (tester) async {
      await pumpSide(tester, const Size(874, 402), cutout: 62);
      final slider = tester.getRect(find.byType(AppleGlassReaderSlider));
      expect(slider.right, lessThanOrEqualTo(874 - 62));
      expect(slider.height, greaterThan(250));
      // The corner buttons move in with it.
      expect(
        tester.getCenter(button('bookmark')).dx,
        moreOrLessEquals(874 - slider.center.dx, epsilon: 1),
      );
      // Both chapter buttons are under it, on the toolbar's line.
      expect(
        tester.getCenter(button('reader-previous-chapter')).dy,
        tester.getCenter(button('reader-next-chapter')).dy,
      );
    });

    for (final leftHanded in [false, true]) {
      testWidgets(
        'on a small phone on its side nothing overlaps, left-handed: $leftHanded',
        (tester) async {
          await pumpSide(tester, const Size(667, 375), leftHanded: leftHanded);
          final slider = tester.getRect(find.byType(AppleGlassReaderSlider));
          expect(slider.height, greaterThan(200));
          final rects = [
            slider,
            for (final id in [
              'reader-previous-chapter',
              'reader-next-chapter',
              'bookmark',
              'chapters',
              'settings',
            ])
              tester.getRect(button(id)),
          ];
          const screen = Rect.fromLTWH(0, 0, 667, 375);
          for (final (i, rect) in rects.indexed) {
            expect(screen.expandToInclude(rect), screen);
            for (final other in rects.skip(i + 1)) {
              expect(rect.deflate(1).overlaps(other), isFalse);
            }
          }
        },
      );
    }
  });
}
