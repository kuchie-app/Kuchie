import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:kuchie/src/features/history/data/forgotten_history.dart';
import 'package:kuchie/src/features/history/data/history_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How Suwayomi reads a chapter filter: the conditions of one object all hold,
/// then each `and`, and then an `or` is enough by itself.
bool _suwayomiMatches(Map<String, dynamic> filter, Map<String, num> chapter) {
  bool holds(String field, Map<String, dynamic> condition) =>
      condition.entries.every((entry) {
        final value = chapter[field]!;
        return switch ((entry.key, entry.value)) {
          (_, null) => true,
          ('isNull', final bool isNull) => !isNull,
          ('equalTo', final bool equal) => (value == 1) == equal,
          ('greaterThan', final Object limit) => value > num.parse('$limit'),
          _ => throw UnsupportedError('${entry.key} is not known here'),
        };
      });

  bool? result;
  for (final MapEntry(:key, :value) in filter.entries) {
    if (value == null || key == 'and' || key == 'or') continue;
    result = (result ?? true) && holds(key, value as Map<String, dynamic>);
  }
  for (final each in filter['and'] as List? ?? const []) {
    result =
        (result ?? true) &&
        _suwayomiMatches(each as Map<String, dynamic>, chapter);
  }
  for (final each in filter['or'] as List? ?? const []) {
    result =
        (result ?? false) ||
        _suwayomiMatches(each as Map<String, dynamic>, chapter);
  }
  return result ?? true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the server is asked only for chapters that were opened', () async {
    SharedPreferences.setMockInitialValues({});
    late Map<String, dynamic> asked;
    final repository = HistoryRepository(
      GraphQLClient(
        cache: GraphQLCache(),
        link: Link.function((request, [_]) {
          asked = request.variables['filter'] as Map<String, dynamic>;
          return Stream.value(
            const Response(
              response: {},
              data: {
                '__typename': 'Query',
                'chapters': {
                  '__typename': 'ChapterNodeList',
                  'nodes': <Object>[],
                  'pageInfo': {
                    '__typename': 'PageInfo',
                    'hasNextPage': false,
                    'hasPreviousPage': false,
                    'startCursor': null,
                    'endCursor': null,
                  },
                  'totalCount': 0,
                },
              },
            ),
          );
        }),
      ),
      ForgottenHistory(await SharedPreferences.getInstance(), 'http://one'),
    );
    await repository.getReadingHistory();

    bool shows({int read = 0, int page = 0, int at = 0}) => _suwayomiMatches(
      asked,
      {'isRead': read, 'lastPageRead': page, 'lastReadAt': at},
    );
    expect(shows(page: 4, at: 1798000000), isTrue, reason: 'half read');
    expect(shows(read: 1, at: 1798000000), isTrue, reason: 'read');
    expect(shows(read: 1), isFalse, reason: 'only marked as read');
    expect(shows(page: 3), isFalse, reason: 'taken out of History');
    expect(shows(at: 1798000000), isFalse, reason: 'left on the first page');
    expect(shows(), isFalse);
  });
}
