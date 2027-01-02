import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every page under More lets its rows go on up behind the bar and fade out
/// there (`ScrollUnderScaffold`), or under controls that stay (`ListTopFade`,
/// which `DownloadsPageBody` holds for both Downloads pages).
void main() {
  const folders = [
    'about',
    'account',
    'browse_center/presentation/extension',
    'browse_center/presentation/extension_store',
    'browse_center/presentation/source_preference',
    'hotkeys',
    'library/presentation/category',
    'library/presentation/duplicates',
    'local_collection',
    'manga_book/presentation/downloads',
    'manga_book/presentation/reader/translation',
    'offline',
    'security',
    'settings',
    'storage',
    'sync',
    'tracking',
  ];
  const without = {
    // No rows, and no bar over them.
    'app_security.dart': 'the lock screen',
    'more_split_view.dart': 'the empty right side of an iPad',
    'login_to_tracker.dart': 'a pane of the settings window',
  };

  test('no page under More cuts its rows off at the bar', () {
    final plain = RegExp(r'(?<![A-Za-z])Scaffold\(');
    final fades = RegExp(r'(ListTopFade|DownloadsPageBody)\(');
    final cut = [
      for (final folder in folders)
        for (final file in Directory(
          'lib/src/features/$folder',
        ).listSync(recursive: true).whereType<File>())
          if (file.path.endsWith('.dart') &&
              !without.containsKey(file.uri.pathSegments.last))
            if (file.readAsStringSync() case final source
                when source.contains(plain) && !source.contains(fades))
              file.path,
    ];
    expect(cut, isEmpty);
  });
}
