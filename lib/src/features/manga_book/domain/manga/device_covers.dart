// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Covers picked from Photos or Files for server series. The server takes no
/// uploads, so the image stays on this device and meta keeps only its file
/// name: iOS moves the app's folder on updates, so a full path would break.
class DeviceCovers {
  DeviceCovers._();

  static final instance = DeviceCovers._();

  /// Larger images are refused; covers draw at thumbnail size anyway.
  static const maxBytes = 20 * 1024 * 1024;

  Directory? _directory;
  final _names = <String>{};

  /// Startup: a failure only leaves photo covers unshown.
  static Future<void> initForApp() async {
    if (kIsWeb) return;
    try {
      final support = await getApplicationSupportDirectory();
      await instance.init(Directory(p.join(support.path, 'device_covers')));
    } on Object catch (error) {
      debugPrint('DeviceCovers: $error');
    }
  }

  /// Lists the kept covers once, so [uriOf] never touches the disk while
  /// lists build.
  Future<void> init(Directory directory) async {
    _directory = directory;
    _names.clear();
    if (!await directory.exists()) return;
    await for (final entry in directory.list()) {
      if (entry is File) _names.add(p.basename(entry.path));
    }
  }

  /// The file URI of [name] when this device holds it, else null.
  String? uriOf(String name) {
    final directory = _directory;
    if (directory == null || !_names.contains(name)) return null;
    return Uri.file(p.join(directory.path, name)).toString();
  }

  /// Copies [image] in and returns the name to keep in meta.
  Future<String> add(File image) async {
    final directory = _directory;
    if (directory == null) throw StateError('DeviceCovers is not ready.');
    final length = await image.length();
    if (length == 0 || length > maxBytes) {
      throw const FormatException('The image is empty or too large.');
    }
    await directory.create(recursive: true);
    final extension = p.extension(image.path).toLowerCase();
    final name =
        '${const Uuid().v4()}${extension.length <= 5 ? extension : '.jpg'}';
    await image.copy(p.join(directory.path, name));
    _names.add(name);
    return name;
  }

  Future<void> remove(String name) async {
    final directory = _directory;
    if (directory == null || !_names.remove(name)) return;
    final file = File(p.join(directory.path, p.basename(name)));
    if (await file.exists()) await file.delete();
  }
}
