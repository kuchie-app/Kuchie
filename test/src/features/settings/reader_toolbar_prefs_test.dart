import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';

void main() {
  test('a saved toolbar always ends in Settings', () {
    expect(readerToolbarFromNames(['settings', 'bookmark']), [
      ReaderToolbarButton.bookmark,
      ReaderToolbarButton.settings,
    ]);
    expect(readerToolbarFromNames(['gone']), [ReaderToolbarButton.settings]);
  });

  test('unknown and repeated buttons are dropped', () {
    expect(readerToolbarFromNames(['chapters', 'gone', 'chapters']), [
      ReaderToolbarButton.chapters,
      ReaderToolbarButton.settings,
    ]);
  });

  test('nothing saved gives the default row', () {
    expect(readerToolbarFromNames(null), kDefaultReaderToolbar);
    expect(readerToolbarFromNames(const []), kDefaultReaderToolbar);
  });
}
