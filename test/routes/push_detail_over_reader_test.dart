import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/routes/navigation.dart';

void main() {
  group('opensAnotherSeries (a page opened from the reader)', () {
    test('a suggested series opens on top of the reader', () {
      expect(opensAnotherSeries('/manga/7', '3'), isTrue);
      expect(opensAnotherSeries('/recommends/7?mangaTitle=x', '3'), isTrue);
    });

    test("the reader's own series replaces the reader", () {
      expect(opensAnotherSeries('/manga/3', '3'), isFalse);
      expect(opensAnotherSeries('/recommends/3', '3'), isFalse);
    });

    test('other pages keep replacing the reader', () {
      expect(opensAnotherSeries('/global-search?query=a', '3'), isFalse);
      expect(opensAnotherSeries('/manga/7/chapter/1', '3'), isFalse);
    });
  });
}
