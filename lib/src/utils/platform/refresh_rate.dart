// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'device_channel.dart';
import 'platform_runtime.dart';

/// The fastest this Android screen goes, in Hz. 0 until it is read, and on
/// other platforms.
double androidTopRefreshRate = 0;

/// Whether there is anything to gain from asking Android for more.
bool get canRaiseRefreshRate =>
    isAndroidRuntime && androidTopRefreshRate.round() > 60;

bool _highest = false;

/// Read before the first frame and when the app comes back: a folding phone's
/// two screens can differ.
Future<void> readAndroidRefreshRate() async {
  if (!isAndroidRuntime) return;
  try {
    final rate = await deviceChannel.invokeMethod<double>('topRefreshRate');
    if (rate != null) androidTopRefreshRate = rate;
  } on MissingPluginException {
    // An engine without the bridge.
  } on PlatformException {
    // Kuchie goes on as it was.
  }
}

/// Asks Android to keep the screen at its fastest while Kuchie is open, or
/// leaves the rate to Android again.
Future<void> useHighestRefreshRate(bool highest) async {
  if (!isAndroidRuntime || highest == _highest) return;
  _highest = highest;
  try {
    await deviceChannel.invokeMethod<void>('useTopRefreshRate', highest);
  } on MissingPluginException {
    // An engine without the bridge.
  } on PlatformException {
    // Kuchie goes on as it was.
  }
}

@visibleForTesting
void forgetRefreshRate() {
  androidTopRefreshRate = 0;
  _highest = false;
}
