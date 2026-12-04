import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_preview.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _bookmark = ReaderToolbarButton.bookmark;
const _settings = ReaderToolbarButton.settings;
const _previous = ReaderToolbarButton.previousChapter;
const _next = ReaderToolbarButton.nextChapter;
const _standard = ReaderToolbarLayout.standard;

void main() {
  test('a saved toolbar comes back as it was, always with Settings', () {
    final custom = _standard.move(_settings, ReaderToolbarPlace.start);
    expect(ReaderToolbarLayout.fromNames(custom.names), custom);
    expect(ReaderToolbarLayout.fromNames(['gone']).row, [_settings]);
    expect(ReaderToolbarLayout.fromNames(['chapters', 'chapters']).row, [
      ReaderToolbarButton.chapters,
      _settings,
    ]);
    expect(ReaderToolbarLayout.fromNames(null), _standard);
    final chaptersInRow = _standard
        .move(_previous, ReaderToolbarPlace.row)
        .move(_next, ReaderToolbarPlace.row);
    expect(ReaderToolbarLayout.fromNames(chaptersInRow.names), chaptersInRow);
    // Saved before buttons had a place.
    expect(
      ReaderToolbarLayout.fromNames([
        'bookmark',
        'previousChapter',
        'nextChapter',
        'settings',
      ]),
      _standard,
    );
  });

  test('moving to an end of the seek bar swaps with the button there', () {
    final layout = _standard.move(_bookmark, ReaderToolbarPlace.end);
    expect(
      layout,
      const ReaderToolbarLayout(
        [_next, _settings],
        start: _previous,
        end: _bookmark,
      ),
    );
  });

  test('moving into the row makes room, or swaps when it is full', () {
    expect(
      _standard.move(_next, ReaderToolbarPlace.row, 1),
      const ReaderToolbarLayout([
        _bookmark,
        _next,
        _settings,
      ], start: _previous),
    );
    var full = _standard;
    for (final button in ReaderToolbarButton.values) {
      full = full.add(button);
    }
    expect(full.full, isTrue);
    expect(full.row, hasLength(kReaderToolbarCapacity));
    final swapped = full.move(_next, ReaderToolbarPlace.row, 0);
    expect(swapped.row.first, _next);
    expect(swapped.end, _bookmark);
  });

  test('a removed chapter button returns to its own end', () {
    expect(_standard.remove(_previous).add(_previous), _standard);
    expect(_standard.remove(_next).add(_next), _standard);
  });

  testWidgets('buttons are dragged to another place and removed', (
    tester,
  ) async {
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
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(_bookmark.icon)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveTo(tester.getCenter(find.byIcon(_next.icon)));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(layout.end, _bookmark);
    expect(layout.row, [_next, _settings]);
    expect(
      tester.getCenter(find.byIcon(_bookmark.icon)).dx,
      greaterThan(tester.getCenter(find.byIcon(_previous.icon)).dx),
    );

    // Settings has no badge.
    expect(find.byIcon(Icons.remove_rounded), findsNWidgets(3));
    await tester.tap(find.byIcon(Icons.remove_rounded).first);
    await tester.pumpAndSettle();
    expect(layout.start, isNull);
    expect(tester.takeException(), isNull);
  });
}
