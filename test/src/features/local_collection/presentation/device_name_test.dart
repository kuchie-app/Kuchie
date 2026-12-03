import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/presentation/local_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('iPhones, including the largest, stay iPhone', () {
    expect(deviceNameForScreen(const Size(440, 956)), 'iPhone');
    expect(deviceNameForScreen(const Size(375, 667)), 'iPhone');
  });

  test('iPads, from the mini up, in either orientation', () {
    expect(deviceNameForScreen(const Size(744, 1133)), 'iPad');
    expect(deviceNameForScreen(const Size(1024, 768)), 'iPad');
  });

  test('an unknown screen says iPhone', () {
    expect(deviceNameForScreen(null), 'iPhone');
  });
}
