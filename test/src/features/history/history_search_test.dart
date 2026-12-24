import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/history/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/history/domain/history_group.dart';
import 'package:kuchie/src/features/history/domain/history_item.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';

HistoryItemDto _read(int id, String title) => HistoryItemDto(
  id: id,
  chapterNumber: 1,
  fetchedAt: '0',
  mangaId: id,
  name: 'Chapter',
  pageCount: 10,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/c',
  meta: const [],
  manga: Fragment$HistoryChapterDto$manga(
    id: id,
    title: title,
    meta: const [],
    user: Fragment$HistoryChapterDto$manga$user(
      inLibrary: true,
      unreadCount: 0,
    ),
  ),
  user: Fragment$HistoryChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: false,
    lastPageRead: 4,
    lastReadAt: '1700000000',
  ),
);

void main() {
  // A keyboard that completes a word leaves a space behind it.
  test('a space behind the title still finds it', () {
    final group = HistoryGroup(
      title: 'Today',
      items: [_read(1, 'Harbor'), _read(2, 'Lantern')],
    );
    List<int> found(String query) => [
      for (final item in group.filterByQuery(query).items) item.id,
    ];
    expect(found('harbor '), [1]);
    expect(found(' lantern'), [2]);
    expect(found('  '), [1, 2]);
    expect(found('harbor lantern'), isEmpty);
  });

  test('nor behind the name of a source, an extension or a category', () {
    expect('Asura'.query('asura '), isTrue);
    expect('Asura Scans'.query('asura scans'), isTrue);
    expect('AsuraScans'.query('asura scans'), isFalse);
    expect('Asura'.query('  '), isTrue);
    expect('Asura'.query('flame'), isFalse);
  });
}
