import 'dart:io';

import 'package:flutter/painting.dart';

/// A [FileImage] that notices when its file was replaced. A refreshed cover
/// keeps its file name, so a plain one would go on showing the old cover.
class VersionedFileImage extends FileImage {
  VersionedFileImage(super.file) : _version = _versions[file.path] ?? 0;

  static final _versions = <String, int>{};

  static void replaced(File file) =>
      _versions.update(file.path, (version) => version + 1, ifAbsent: () => 1);

  final int _version;

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is VersionedFileImage &&
      other._version == _version;

  @override
  int get hashCode => Object.hash(super.hashCode, _version);
}
