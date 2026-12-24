// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'device_channel.dart';
import 'platform_runtime.dart';

/// Android closes the app that uses the most memory first, and phones there
/// start at 1 GB: decoded pictures get a share that leaves room for the page
/// on screen.
Future<void> fitImageCacheToMemory() async {
  if (!isAndroidRuntime) return;
  int? memory;
  try {
    memory = await deviceChannel.invokeMethod<int>('physicalMemory');
  } on MissingPluginException {
    return;
  } on PlatformException {
    return;
  }
  if (memory == null) return;
  PaintingBinding.instance.imageCache.maximumSizeBytes = imageCacheFor(memory);
}

/// The cap in bytes on a phone with [memory] bytes; 256 MiB from 4 GB on.
int imageCacheFor(int memory) => switch (memory) {
  < 1500 * 1000 * 1000 => 48 << 20,
  < 2500 * 1000 * 1000 => 96 << 20,
  < 3500 * 1000 * 1000 => 160 << 20,
  _ => 256 << 20,
};
