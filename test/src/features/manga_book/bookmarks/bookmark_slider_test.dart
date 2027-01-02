// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/brand_page_seekbar.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final vertical in [false, true]) {
    testWidgets('a tap on a mark goes to that page, '
        '${vertical ? 'down the side' : 'along the bottom'}', (tester) async {
      final seeks = <int>[];
      final marked = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: vertical ? 46 : 300,
                height: vertical ? 300 : 46,
                child: BrandPageSeekBar(
                  currentValue: 0,
                  maxValue: 101,
                  axis: vertical ? Axis.vertical : Axis.horizontal,
                  onChanged: seeks.add,
                  marks: const [50, 52, 90],
                  onMark: marked.add,
                ),
              ),
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byType(BrandPageSeekBar));
      Offset at(double along) => vertical
          ? Offset(box.center.dx, box.top + box.height * along)
          : Offset(box.left + box.width * along, box.center.dy);

      await tester.tapAt(at(.5));
      await tester.pump();
      expect(marked.single, anyOf(50, 52));
      expect(seeks, isEmpty);

      await tester.tapAt(at(.25));
      await tester.pump();
      expect(marked, hasLength(1));
      expect(seeks.last, inInclusiveRange(10, 35));

      // Dragging over marks only seeks.
      await tester.dragFrom(
        at(.1),
        vertical ? Offset(0, box.height * .6) : Offset(box.width * .6, 0),
      );
      await tester.pump();
      expect(marked, hasLength(1));
    });
  }

  AppleGlassToolbarAction wayBack(VoidCallback onBack) =>
      AppleGlassToolbarAction(
        id: 'reader-way-back',
        symbol: 'arrow.uturn.backward',
        label: 'Back to page 31',
        title: 'Back to page 31',
        onPressed: onBack,
        fallbackIcon: Icons.undo,
      );

  const usual = {
    0: ReaderToolbarButton.bookmark,
    3: ReaderToolbarButton.chapters,
    5: ReaderToolbarButton.settings,
    6: ReaderToolbarButton.previousChapter,
    11: ReaderToolbarButton.nextChapter,
  };
  final full = {
    for (var slot = 0; slot < kReaderToolbarColumns; slot++)
      slot: ReaderToolbarButton.values[slot],
  };

  Future<void> pumpDock(
    WidgetTester tester,
    Size size, {
    required Map<int, ReaderToolbarButton> buttons,
    bool floating = true,
    bool seekBarAtSide = false,
    AppleGlassToolbarAction? back,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ReaderBottomDock(
                currentIndex: 0,
                pageCount: 17,
                floating: floating,
                reverseSeekBar: false,
                onChanged: (_) {},
                seekBarAtSide: seekBarAtSide,
                wayBack: back,
                layout: ReaderToolbarLayout(
                  buttons,
                  seekBar: const (start: 7, length: 4),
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

  final back = find.byKey(const ValueKey('reader-way-back'));

  for (final size in const [
    Size(320, 568),
    Size(402, 874),
    Size(874, 402),
    Size(1024, 1366),
  ]) {
    for (final (name, buttons) in [('usual', usual), ('full', full)]) {
      for (final floating in [true, false]) {
        for (final side in [false, true]) {
          testWidgets('the way back covers no button: $size, $name row, '
              'floating $floating, slider at the side $side', (tester) async {
            await pumpDock(
              tester,
              size,
              buttons: buttons,
              floating: floating,
              seekBarAtSide: side,
            );
            final before = {
              for (final button in buttons.values)
                button: tester.getRect(find.byIcon(button.icon).first),
            };
            var went = 0;
            await pumpDock(
              tester,
              size,
              buttons: buttons,
              floating: floating,
              seekBarAtSide: side,
              back: wayBack(() => went++),
            );
            expect(tester.takeException(), isNull);
            expect(back, findsOneWidget);
            final place = tester.getRect(back);
            expect(Offset.zero & size, _holds(place));
            for (final MapEntry(key: button, value: rect) in before.entries) {
              // Nothing jumps when it appears, and it lies on nothing.
              expect(
                tester.getRect(find.byIcon(button.icon).first),
                rect,
                reason: button.name,
              );
              expect(place.overlaps(rect), isFalse, reason: button.name);
            }
            await tester.tapAt(place.center);
            expect(went, 1);
          });
        }
      }
    }
  }
}

Matcher _holds(Rect inner) => predicate<Rect>(
  (screen) =>
      inner.left >= screen.left &&
      inner.right <= screen.right &&
      inner.top >= screen.top &&
      inner.bottom <= screen.bottom,
  'holds $inner',
);
