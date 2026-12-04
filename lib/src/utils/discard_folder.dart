import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

const _prefix = 'kuchie-discarded-';

/// Removes [folder] at once, however much it holds: it is moved out of the
/// way and its files are deleted in the background, so a screen never waits
/// for them. What a closed app left behind goes with [clearDiscardedFolders].
Future<void> discardFolder(Directory folder, {Directory? temporary}) async {
  final parent = temporary ?? Directory.systemTemp;
  try {
    final aside = await folder.rename(
      p.join(parent.path, '$_prefix${const Uuid().v4()}'),
    );
    unawaited(_delete(aside));
  } on FileSystemException {
    // Missing, or the temporary folder is on another disk.
    await _delete(folder);
  }
}

/// Deletes what [discardFolder] had not finished when the app closed.
Future<void> clearDiscardedFolders({Directory? temporary}) async {
  try {
    await for (final entry in (temporary ?? Directory.systemTemp).list(
      followLinks: false,
    )) {
      if (entry is Directory && p.basename(entry.path).startsWith(_prefix)) {
        await _delete(entry);
      }
    }
  } on FileSystemException {
    // The next launch tries again.
  }
}

Future<void> _delete(Directory folder) async {
  try {
    if (await folder.exists()) await folder.delete(recursive: true);
  } on FileSystemException {
    // A file in use goes on the next launch.
  }
}
