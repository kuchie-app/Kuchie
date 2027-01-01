// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Files other apps opened in Kuchie or shared with it, waiting to be
/// imported: copies made by `OpenedFiles.swift` and `OpenedFiles.kt`.
class OpenedFiles extends Notifier<List<String>> {
  static const _channel = MethodChannel('kuchie/opened');

  @override
  List<String> build() {
    if (!kIsWeb) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'arrived') await _collect();
      });
      unawaited(_collect());
    }
    return const [];
  }

  Future<void> _collect() async {
    try {
      final paths = await _channel.invokeListMethod<String>('take');
      if (ref.mounted) add(paths ?? const []);
    } on MissingPluginException {
      // Nothing opens files here.
    }
  }

  void add(List<String> paths) {
    if (paths.isNotEmpty) state = [...state, ...paths];
  }

  /// The files to import now; they are the caller's from here on.
  List<String> take() {
    final paths = state;
    if (paths.isNotEmpty) state = const [];
    return paths;
  }

  /// Deletes what importing left of the copies in [paths].
  static Future<void> discard(List<String> paths) async {
    for (final path in paths) {
      // Both keep them in a folder of this name.
      if (!path.contains('/opened/')) continue;
      try {
        await File(path).delete();
      } on FileSystemException {
        // Importing moved it into the library.
      }
    }
  }
}

final openedFilesProvider = NotifierProvider<OpenedFiles, List<String>>(
  OpenedFiles.new,
);
