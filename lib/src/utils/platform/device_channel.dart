// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';

import 'platform_runtime.dart';

/// Android's API level (24 is Android 7), read before the first frame. The
/// newest there is until then, and on other platforms.
int androidApiLevel = 1 << 10;

Future<void> readAndroidApiLevel() async {
  if (!isAndroidRuntime) return;
  try {
    final level = await deviceChannel.invokeMethod<int>('apiLevel');
    if (level != null) androidApiLevel = level;
  } on MissingPluginException {
    // An engine without the bridge.
  } on PlatformException {
    // Kuchie goes on as it was.
  }
}

/// Keeps Kuchie's content out of Android's app switcher.
Future<void> hideInAndroidRecents(bool hide) async {
  if (!isAndroidRuntime) return;
  try {
    await deviceChannel.invokeMethod<void>('hideInRecents', hide);
  } on MissingPluginException {
    // An engine without the bridge.
  } on PlatformException {
    // Kuchie goes on as it was.
  }
}

/// What the device says about itself: `physicalMemory` in bytes and
/// `lowPowerMode`. On iOS the glass bridge answers.
MethodChannel get deviceChannel => MethodChannel(
  isAndroidRuntime ? 'kuchie/device' : 'kuchie/apple_liquid_glass',
);
