import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/apple_glass_reader_slider.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/theme/reader_overlay_colors.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:material_ui/material_ui.dart';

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
    // A see-through tint lets each button's own light or dark glass show.
    expect(ReaderOverlayColors.glassShade.a, 1);
  });
}
