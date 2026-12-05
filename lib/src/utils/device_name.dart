import 'dart:ui' show PlatformDispatcher, Size;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

/// [text] with "iPhone" read as the device in hand, for copy that does not go
/// through `localText`.
String deviceText(String text) => kuchieDeviceName == 'iPhone'
    ? text
    : text.replaceAll('iPhone', kuchieDeviceName);

/// "iPad" on an iPad, else "iPhone". Measured on the whole screen, so an iPad
/// in Split View or Slide Over still counts as one.
final String kuchieDeviceName = deviceNameForScreen(
  defaultTargetPlatform == TargetPlatform.iOS
      ? switch (PlatformDispatcher.instance.displays.firstOrNull) {
          final display? => display.size / display.devicePixelRatio,
          null => null,
        }
      : null,
);

/// Whether pictures of the device in hand should show an iPad.
final bool kuchieOnTablet = kuchieDeviceName == 'iPad';

/// The largest iPhone is about 440 points on its short side, the smallest
/// iPad (mini) 744.
String deviceNameForScreen(Size? screen) =>
    screen != null && screen.shortestSide >= 700 ? 'iPad' : 'iPhone';
