// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:path/path.dart' as p;

import 'discard_folder.dart';

/// Folders in the app's temporary folder that hold copies of files picked or
/// opened from another app: iOS's own, the Android picker's, and the one of
/// `OpenedFiles.swift` and `OpenedFiles.kt`.
bool _holdsCopies(String folder) =>
    folder == 'opened' || folder == 'file_picker' || folder.endsWith('-Inbox');

/// The iOS picker copies a single file once more, into a folder of its own.
final _copyFolder = RegExp(r'^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$');

/// Deletes what is left of the copies in [paths]. Anything else in it, such
/// as a folder read where it is, is the reader's own and stays.
Future<void> discardPickedCopies(Iterable<String> paths) async {
  for (final path in paths) {
    try {
      final temporary = await Directory.systemTemp.resolveSymbolicLinks();
      final real = await File(path).resolveSymbolicLinks();
      if (!p.isWithin(temporary, real)) continue;
      final folder = p.relative(p.dirname(real), from: temporary);
      if (!p.split(folder).any(_holdsCopies)) continue;
      await _discard(
        await FileSystemEntity.isDirectory(real) ? Directory(real) : File(real),
        Directory(temporary),
      );
    } on FileSystemException {
      // Importing moved it into the library.
    }
  }
}

/// Deletes copies an earlier run left, as when Kuchie was closed during an
/// import. One that came in the last hour may be the file Kuchie was just
/// opened with. Its age is when it was put there: a copy keeps the dates of
/// its original otherwise.
Future<void> discardLeftCopies({Directory? temporary, DateTime? now}) async {
  final parent = temporary ?? Directory.systemTemp;
  final before = (now ?? DateTime.now()).subtract(const Duration(hours: 1));
  try {
    await for (final entry in parent.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final name = p.basename(entry.path);
      final left = _holdsCopies(name)
          ? await entry.list(followLinks: false).toList()
          : [if (_copyFolder.hasMatch(name)) entry];
      for (final copy in left) {
        final stat = await copy.stat();
        if (stat.changed.isBefore(before)) await _discard(copy, parent);
      }
    }
  } on FileSystemException {
    // The next launch tries again.
  }
}

Future<void> _discard(FileSystemEntity copy, Directory temporary) =>
    copy is Directory
    ? discardFolder(copy, temporary: temporary)
    : copy.delete();
