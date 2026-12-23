import 'dart:ui' show PlatformDispatcher, Size;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'platform/platform_runtime.dart';

/// [text] with "iPhone" read as the device in hand, for copy that does not go
/// through `localText`.
String deviceText(String text) {
  if (kuchieDeviceName == 'iPhone') return text;
  final named = text.replaceAll('iPhone', kuchieDeviceName);
  if (!isAndroidRuntime) return named;
  return _androidNames.entries.fold(
    named,
    (text, name) => text.replaceAll(name.key, name.value),
  );
}

/// What Apple's own things are called on Android.
const _androidNames = {
  'Apple Translation': 'ML Kit',
  'Low Power Mode': 'Battery Saver',
  'Mode Daya Rendah': 'Penghemat Baterai',
};

/// "Android" there, "iPad" on an iPad, else "iPhone". All three stand in a
/// sentence of any language as they are. Measured on the whole screen, so an
/// iPad in Split View or Slide Over still counts as one.
final String kuchieDeviceName = isAndroidRuntime
    ? 'Android'
    : deviceNameForScreen(_iosScreen);

final Size? _iosScreen = defaultTargetPlatform == TargetPlatform.iOS
    ? switch (PlatformDispatcher.instance.displays.firstOrNull) {
        final display? => display.size / display.devicePixelRatio,
        null => null,
      }
    : null;

/// Whether pictures of the device in hand should show an iPad.
final bool kuchieOnTablet = kuchieDeviceName == 'iPad';

/// The largest iPhone is about 440 points on its short side, the smallest
/// iPad (mini) 744.
String deviceNameForScreen(Size? screen) =>
    screen != null && screen.shortestSide >= 700 ? 'iPad' : 'iPhone';
