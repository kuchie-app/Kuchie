import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_updates_bridge.dart';

List<String> pick({
  List<String> newestFirst = const ['c5', 'c4'],
  List<String> allIds = const ['c1', 'c2', 'c3', 'c4', 'c5'],
  Set<String> seen = const {'c1', 'c2', 'c3'},
  Set<String> read = const {'c1', 'c2', 'c3'},
  Set<String> categories = const {''},
  Set<String> wanted = const {},
  bool skipUnread = false,
  int limit = 0,
}) => localAutoDownloadPick(
  newestFirst: newestFirst,
  allIds: allIds,
  seen: seen,
  read: read,
  categories: categories,
  wanted: wanted,
  skipUnread: skipUnread,
  limit: limit,
);

void main() {
  test('new chapters come oldest first', () {
    expect(pick(), ['c4', 'c5']);
  });

  test('a chapter seen before is never picked again', () {
    expect(pick(seen: {'c1', 'c2', 'c3', 'c4'}), ['c5']);
    expect(pick(seen: {'c1', 'c2', 'c3', 'c4', 'c5'}), isEmpty);
  });

  test('categories filter, empty wants all', () {
    expect(pick(categories: {'Action'}, wanted: {'Romance'}), isEmpty);
    expect(pick(categories: {'Action'}, wanted: {'Action'}), ['c4', 'c5']);
    expect(pick(wanted: {''}), ['c4', 'c5']);
  });

  test('skip unread leaves out titles with an older unread chapter', () {
    expect(pick(skipUnread: true), ['c4', 'c5']);
    expect(pick(skipUnread: true, read: {'c1', 'c2'}), isEmpty);
  });

  test('limit keeps the oldest new ones', () {
    expect(pick(limit: 1), ['c4']);
    expect(pick(limit: 5), ['c4', 'c5']);
  });
}
