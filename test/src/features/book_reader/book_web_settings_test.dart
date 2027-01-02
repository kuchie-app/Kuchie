import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/book_reader/presentation/widgets/book_web_view.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';

void main() {
  tearDown(() {
    debugAndroidOverride = null;
    debugDefaultTargetPlatformOverride = null;
  });

  test('opening a book keeps the cookies of the sources on Android', () {
    // The plugin's incognito is a store of its own on iOS, but on Android it
    // removes all cookies of the app.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    debugAndroidOverride = true;
    final android = BookWebView.settings();
    expect(android.incognito, isFalse);
    expect(android.cacheEnabled, isFalse);
    expect(android.domStorageEnabled, isFalse);
    expect(android.databaseEnabled, isFalse);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    debugAndroidOverride = false;
    expect(BookWebView.settings().incognito, isTrue);
  });
}
