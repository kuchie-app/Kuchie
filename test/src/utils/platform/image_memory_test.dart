import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/utils/platform/image_memory.dart';

void main() {
  const gib = 1 << 30;
  const mib = 1 << 20;

  test('a device with less memory keeps fewer decoded pictures', () {
    expect(imageCacheFor(1 * gib), 48 * mib);
    expect(imageCacheFor(2 * gib), 96 * mib);
    expect(imageCacheFor(3 * gib), 160 * mib);
    expect(imageCacheFor(8 * gib), 256 * mib);
  });
}
