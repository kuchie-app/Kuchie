// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../motion/motion_tier.dart';
import '../soft_clear_image_cache.dart';
import 'device_channel.dart';
import 'platform_runtime.dart';

/// The device's memory in bytes, once [fitImageCacheToMemory] has read it.
int? _memory;

/// Whether this is a 2 or 3 GB device: iPhone 8, X, XR, SE 2, iPad 6. False
/// where the size is not known.
bool get hasLittleMemory {
  final memory = _memory;
  return memory != null && memory < kLightMotionMemoryBytes;
}

@visibleForTesting
set debugDeviceMemory(int? bytes) => _memory = bytes;

/// iOS and Android close the app that uses the most memory first, and phones
/// start at 1 GB: decoded pictures get a share that leaves room for the page
/// on screen.
Future<void> fitImageCacheToMemory() async {
  if (!isMobileRuntime) return;
  int? memory;
  try {
    memory = await deviceChannel.invokeMethod<int>('physicalMemory');
  } on MissingPluginException {
    return;
  } on PlatformException {
    return;
  }
  if (memory == null) return;
  _memory = memory;
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSizeBytes = imageCacheFor(memory);
  // Android asks for memory whenever Kuchie goes to the background. iOS asks
  // only when it is running out, so more of a small cache goes then.
  if (!isAndroidRuntime && hasLittleMemory && cache is SoftClearImageCache) {
    cache.floorBytes = cache.maximumSizeBytes ~/ 4;
  }
}

/// The cap in bytes on a phone with [memory] bytes; 256 MiB from 4 GB on.
int imageCacheFor(int memory) => switch (memory) {
  < 1500 * 1000 * 1000 => 48 << 20,
  < 2500 * 1000 * 1000 => 96 << 20,
  < 3500 * 1000 * 1000 => 160 << 20,
  _ => 256 << 20,
};
