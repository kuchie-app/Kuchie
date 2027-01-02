import 'dart:io';

/// Deletes a test's [folder]. Kuchie saves chapter lists and the like behind
/// its answer, so one may still be landing there: on a slow machine deleting
/// then fails with "Directory not empty".
Future<void> deleteOnceSaved(Directory folder) async {
  for (var attempt = 0; ; attempt++) {
    try {
      await folder.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 10) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}
