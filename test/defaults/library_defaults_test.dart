import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';

void main() {
  test(
    'library defaults: last read sort, descending, unread + downloaded badges',
    () {
      expect(DBKeys.mangaSort.initial, MangaSort.lastRead);
      // The lastRead comparator is ascending = oldest-read first, so the
      // default direction is descending to open newest-read first.
      expect(DBKeys.mangaSortDirection.initial, false);
      // Only the unread and downloaded badges are on at first.
      expect(DBKeys.downloadedBadge.initial, true);
      expect(DBKeys.onDeviceBadge.initial, false);
      expect(DBKeys.sourcesBadge.initial, false);
      expect(DBKeys.languageBadge.initial, false);
      expect(DBKeys.sourceBadge.initial, false);
    },
  );
}
