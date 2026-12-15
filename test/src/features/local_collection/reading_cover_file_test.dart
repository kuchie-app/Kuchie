import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/presentation/local_settings.dart';

/// Reading Insights kept Local covers by full path; iOS moves the app's
/// folder on every install, which left those covers blank.
void main() {
  test('a cover saved under an older app folder is found under today’s', () {
    const old =
        'file:///Users/x/CoreSimulator/Devices/D/data/Containers/Data/'
        'Application/OLD-UUID/Library/Application%20Support/covers/a.img';
    expect(
      readingCoverFile(old, home: '/now/NEW-UUID')?.path,
      '/now/NEW-UUID/Library/Application Support/covers/a.img',
    );
  });

  test('Server paths and missing covers are not files', () {
    expect(readingCoverFile('/api/v1/manga/1/thumbnail'), isNull);
    expect(readingCoverFile(null), isNull);
  });
}
