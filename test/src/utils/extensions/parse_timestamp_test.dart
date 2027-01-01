import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';

void main() {
  test('times come in milliseconds or in seconds', () {
    final time = DateTime(2026, 12, 31, 23, 59, 30);
    final milliseconds = time.millisecondsSinceEpoch;
    expect('$milliseconds'.parseTimestamp, time);
    expect('${milliseconds ~/ 1000}'.parseTimestamp, time);
  });

  test('no time, or one before 1990, is none', () {
    for (final text in ['', ' ', '0', '-5', 'soon', '1000', '600000000']) {
      expect(text.parseTimestamp, isNull, reason: text);
    }
    expect('631152000'.parseTimestamp, DateTime.utc(1990).toLocal());
  });
}
