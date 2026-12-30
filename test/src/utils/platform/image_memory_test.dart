import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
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

  testWidgets('an iPhone tells its memory too', (tester) async {
    const channel = MethodChannel('kuchie/apple_liquid_glass');
    final messenger = tester.binding.defaultBinaryMessenger;
    final cache = PaintingBinding.instance.imageCache;
    final before = cache.maximumSizeBytes;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      cache.maximumSizeBytes = before;
      debugDeviceMemory = null;
    });
    Future<void> start(int memory) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'physicalMemory' ? memory : null,
      );
      return fitImageCacheToMemory();
    }

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await start(2960 * 1000 * 1000); // iPhone XR
      expect(cache.maximumSizeBytes, 160 * mib);
      expect(hasLittleMemory, isTrue);
      await start(5900 * 1000 * 1000); // iPhone 15
      expect(cache.maximumSizeBytes, 256 * mib);
      expect(hasLittleMemory, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
