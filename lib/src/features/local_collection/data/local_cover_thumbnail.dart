import 'dart:io';

import 'package:flutter/services.dart';

import '../../../utils/platform/platform_runtime.dart';

const _channel = MethodChannel('kuchie/cover_thumbnail');

/// The longest side a kept cover needs: lists and History draw covers well
/// under this even on a 3x screen.
const keptCoverMaxPixels = 600;

/// Covers smaller than this are left alone; shrinking them saves little.
const _worthShrinking = 150 * 1024;

/// Rewrites [file] at [keptCoverMaxPixels] in native code, off the UI
/// thread. True when the file got smaller.
Future<bool> shrinkCoverFile(File file) async {
  if (!isMobileRuntime) return false;
  try {
    if (await file.length() < _worthShrinking) return false;
    return await _channel.invokeMethod<bool>('shrink', {
          'path': file.path,
          'maxPixels': keptCoverMaxPixels,
        }) ??
        false;
  } on Object {
    // A cover that can't be shrunk is still shown as it is.
    return false;
  }
}

/// Shrinks every kept cover in [folder] one at a time; returns how many.
Future<int> shrinkCoverFolder(
  Directory folder, {
  bool Function()? stopped,
}) async {
  if (!isMobileRuntime || !await folder.exists()) return 0;
  var shrunk = 0;
  await for (final entry in folder.list()) {
    if (stopped?.call() ?? false) break;
    if (entry is File && entry.path.endsWith('.img')) {
      if (await shrinkCoverFile(entry)) shrunk++;
    }
  }
  return shrunk;
}
