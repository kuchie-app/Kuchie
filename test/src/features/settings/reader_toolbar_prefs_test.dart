import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_preview.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bookmark = ReaderToolbarButton.bookmark;
const _settings = ReaderToolbarButton.settings;
const _next = ReaderToolbarButton.nextChapter;
const _standard = ReaderToolbarLayout.standard;

void main() {
  test('Classic has Sharpen next to Settings, or where the bar has room', () {
    const sharpen = ReaderToolbarButton.sharpen;
    const translate = ReaderToolbarButton.translation;
    expect(
      classicReaderToolbar(
        floating: true,
        paged: false,
        doublePages: false,
      ).buttons[4],
      sharpen,
    );
    // Translate takes Sharpen's place next to Settings; Sharpen moves in.
    final glass = classicReaderToolbar(
      floating: true,
      paged: true,
      doublePages: true,
      translation: true,
    );
    expect(glass.buttons[3], sharpen);
    expect(glass.buttons[4], translate);
    expect(glass.buttons[5], _settings);

    ReaderToolbarLayout bar({
      bool paged = false,
      bool doublePages = false,
      bool translation = false,
    }) => classicReaderToolbar(
      floating: false,
      paged: paged,
      doublePages: doublePages,
      translation: translation,
    );
    expect(bar().buttons[9], sharpen);
    expect(bar(translation: true).buttons[9], sharpen);
    expect(bar(paged: true).buttons[10], sharpen);
    // A full bar keeps what it had.
    final full = bar(paged: true, doublePages: true);
    expect(full.contains(sharpen), isFalse);
    expect(full.buttons[10], ReaderToolbarButton.offsetPages);
    expect(sharpen.availableWith(translation: false), isTrue);
  });

  test(
    'Classic gets a Translate button only where pages can be translated',
    () {
      const translate = ReaderToolbarButton.translation;
      for (final floating in [true, false]) {
        final without = classicReaderToolbar(
          floating: floating,
          paged: false,
          doublePages: false,
        );
        expect(without.contains(translate), isFalse);
        final with_ = classicReaderToolbar(
          floating: floating,
          paged: false,
          doublePages: false,
          translation: true,
        );
        expect(with_.contains(translate), isTrue);
        // Nothing it had is pushed out.
        expect(
          with_.buttons.values.toSet(),
          containsAll(without.buttons.values),
        );
      }
      // The glass toolbar keeps its shape: Translate sits next to Settings.
      final glass = classicReaderToolbar(
        floating: true,
        paged: false,
        doublePages: false,
        translation: true,
      );
      expect(glass.buttons[4], translate);
      expect(glass.seekBar, _standard.seekBar);
      // Offset pages keeps its place on the full-width bar.
      final double = classicReaderToolbar(
        floating: false,
        paged: true,
        doublePages: true,
        translation: true,
      );
      expect(double.buttons[10], ReaderToolbarButton.offsetPages);
      expect(translate.availableWith(translation: false), isFalse);
      expect(_bookmark.availableWith(translation: false), isTrue);
    },
  );

  test('a saved toolbar comes back, also an empty one', () {
    final layout = _standard.remove(_settings).placeSeekBar(0, 3);
    expect(ReaderToolbarLayout.fromNames(layout.names), layout);
    expect(ReaderToolbarLayout.fromNames([]).names, isEmpty);
    expect(ReaderToolbarLayout.fromNames(null), _standard);
  });

  test('Custom starts from the standard toolbar until one is saved', () async {
    Future<ReaderToolbarLayout> custom(Map<String, Object> saved) async {
      SharedPreferences.setMockInitialValues(saved);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container.read(customReaderToolbarProvider);
    }

    expect(await custom({}), _standard);
    // An emptied toolbar stays empty.
    final emptied = await custom({
      DBKeys.readerToolbarButtons.name: <String>[],
    });
    expect(emptied.names, isEmpty);
  });

  test('toolbars saved before there were slots keep their places', () {
    expect(
      ReaderToolbarLayout.fromNames([
        'previousChapter@start',
        'bookmark@row',
        'settings@row',
        'nextChapter@end',
      ]),
      _standard,
    );
    expect(
      ReaderToolbarLayout.fromNames([
        'previousChapter',
        'bookmark',
        'settings',
        'nextChapter',
      ]),
      _standard,
    );
  });

  test('unknown, repeated and impossible entries are dropped', () {
    expect(
      ReaderToolbarLayout.fromNames([
        'bookmark@0',
        'bookmark@1',
        'nope@2',
        'share@99',
        'seekBar@4x4',
      ]).names,
      ['bookmark@0'],
    );
  });

  test('a button goes to a free slot or changes places', () {
    expect(_standard.place(_bookmark, 2).buttons[2], _bookmark);
    final swapped = _standard.place(_bookmark, 11);
    expect(swapped.buttons[11], _bookmark);
    expect(swapped.buttons[0], _next);
    expect(_standard.place(_bookmark, 8), _standard);
  });

  test('the seek bar makes room for itself, at least three slots', () {
    final whole = _standard.placeSeekBar(6, 6);
    expect(whole.seekBar, (start: 6, length: 6));
    expect(whole.buttons.values.toSet(), _standard.buttons.values.toSet());
    expect(_standard.placeSeekBar(6, 2), _standard);
    expect(_standard.placeSeekBar(4, 4), _standard);

    final up = _standard.placeSeekBar(0, 4);
    expect(up.buttons[7], _bookmark);
  });

  test('a removed seek bar returns where three slots are free', () {
    final without = _standard.removeSeekBar();
    expect(without.addSeekBar(8)!.seekBar, (start: 7, length: 4));
    expect(without.addSeekBar()!.seekBar, (start: 1, length: 4));
    final tight = without
        .place(ReaderToolbarButton.share, 2)
        .place(ReaderToolbarButton.close, 8);
    expect(tight.addSeekBar(), isNull);
  });

  test('beside the page only the order of the buttons counts', () {
    const share = ReaderToolbarButton.share;
    // The chapter buttons are at the ends of the seek bar.
    expect(_standard.beside, [_bookmark, _settings]);
    expect(_standard.removeSeekBar().beside, hasLength(4));

    // The slots that are taken stay so, for the board.
    final moved = _standard.moveBeside(_settings, 0);
    expect(moved.beside, [_settings, _bookmark]);
    expect(moved.buttons.keys.toSet(), _standard.buttons.keys.toSet());
    expect(moved.buttons[6], _standard.buttons[6]);
    expect(moved.seekBar, _standard.seekBar);
    expect(_standard.moveBeside(share, 0), _standard);

    // A new one goes last, whichever slot is free.
    final added = _standard.addBeside(share);
    expect(added.beside, [_bookmark, _settings, share]);
    expect(added.addBeside(share), added);
    final early = _standard.removeSeekBar().addBeside(share);
    expect(early.beside.last, share);
    final chapter = _standard.remove(_next).addBeside(_next);
    expect(chapter.beside, [_bookmark, _settings]);
    expect(chapter.contains(_next), isTrue);
  });

  testWidgets('the toolbar is arranged on its board', (tester) async {
    var layout = _standard;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              children: [
                ReaderToolbarPreview(
                  layout: layout,
                  onChanged: (next) => setState(() => layout = next),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Offset slot(int index) =>
        tester.getCenter(find.byKey(ValueKey(('free', index))));

    // Hold and drag a button to an empty slot.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(_bookmark.icon)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveTo(slot(3));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(layout.buttons[3], _bookmark);

    // Shorten the seek bar by the grip on its right end, then lengthen it
    // again by the one on its left end.
    expect(find.byKey(const ValueKey(('resize', false))), findsOneWidget);
    expect(find.byKey(const ValueKey(('resize', true))), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey(('resize', false))),
      const Offset(-70, 0),
    );
    await tester.pumpAndSettle();
    expect(layout.seekBar, (start: 7, length: 3));
    await tester.drag(
      find.byKey(const ValueKey(('resize', true))),
      const Offset(-70, 0),
    );
    await tester.pumpAndSettle();
    expect(layout.seekBar, (start: 6, length: 4));
    expect(layout.buttons[10], ReaderToolbarButton.previousChapter);
    await tester.drag(
      find.byKey(const ValueKey(('resize', true))),
      const Offset(70, 0),
    );
    await tester.pumpAndSettle();
    expect(layout.seekBar, (start: 7, length: 3));

    // Fill an empty slot.
    await tester.tapAt(slot(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ReaderToolbarButton.chapters.icon));
    await tester.pumpAndSettle();
    expect(layout.buttons[0], ReaderToolbarButton.chapters);

    // Everything can be removed.
    for (var left = 6; left > 0; left--) {
      expect(find.byIcon(Icons.remove_rounded), findsNWidgets(left));
      await tester.tap(find.byIcon(Icons.remove_rounded).first);
      await tester.pumpAndSettle();
    }
    expect(layout.names, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
