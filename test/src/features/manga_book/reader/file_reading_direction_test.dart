import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/auto_webtoon.dart';

void main() {
  ReaderMode? shown(ReaderMode app, bool? rightToLeft, {bool auto = true}) =>
      sessionAutoReaderMode(
        enabled: auto,
        seriesMode: null,
        genres: const [],
        appMode: app,
        rightToLeft: rightToLeft,
      );

  test('an imported comic turns pages the way it says', () {
    for (final (left, right) in [
      (ReaderMode.singleHorizontalLTR, ReaderMode.singleHorizontalRTL),
      (ReaderMode.continuousHorizontalLTR, ReaderMode.continuousHorizontalRTL),
    ]) {
      expect(shown(left, true), right);
      expect(shown(right, false), left);
      // As the reader has it: nothing to change.
      expect(shown(left, false), isNull);
      expect(shown(right, true), isNull);
      expect(shown(left, null), isNull);
      expect(shown(left, true, auto: false), isNull);
    }
  });

  test('reading up and down has no direction to turn', () {
    for (final mode in [ReaderMode.webtoon, ReaderMode.continuousVertical]) {
      expect(shown(mode, true), isNull);
      expect(shown(mode, false), isNull);
    }
  });
}
