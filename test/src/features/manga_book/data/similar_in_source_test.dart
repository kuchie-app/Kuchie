import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/filter/filter_model.dart';
import 'package:kuchie/src/features/browse_center/domain/manga_page/manga_page.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/manga_book/data/recommendations/similar_in_source.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';

import '../reader/reader_test_fixtures.dart';

typedef _Search = ({
  SourceType type,
  String? query,
  List<FilterChange>? filters,
});

class _Source extends Fake implements SourceRepository {
  _Source({this.filters = const [], this.lateFilters, required this.answer});

  final List<Filter> filters;

  /// What the source lists from the second time it is asked.
  final List<Filter>? lateFilters;
  var _asked = 0;
  final List<MangaDto> Function(_Search search) answer;
  final searches = <_Search>[];

  @override
  Future<List<Filter>?> getSourceFilter(String sourceId) async =>
      _asked++ > 0 ? lateFilters ?? filters : filters;

  @override
  Future<MangaPage?> fetchSourceManga({
    required String sourceId,
    required SourceType sourceType,
    required int page,
    String? query,
    List<FilterChange>? filters,
  }) async {
    final search = (type: sourceType, query: query, filters: filters);
    searches.add(search);
    return MangaPage(hasNextPage: false, mangas: answer(search));
  }
}

MangaDto _manga(int id, String title, {bool inLibrary = false}) {
  final base = testManga();
  return base.copyWith(
    id: id,
    title: title,
    user: base.user.copyWith(inLibrary: inLibrary),
  );
}

final _reading = _manga(
  1,
  'The Wandering Blacksmith',
).copyWith(genre: ['Action', 'Isekai', 'Cooking']);

Filter _genreGroup() => Filter.fromJson({
  '__typename': 'GroupFilter',
  'name': 'Genre',
  'groupState': [
    for (final name in ['Action', 'isekai', 'Cooking', 'Sports'])
      {'__typename': 'CheckBoxFilter', 'name': name, 'checkBoxState': false},
  ],
});

List<int> _picked(_Search search) => [
  for (final change in search.filters!) change.groupChange!.position,
];

void main() {
  test(
    'searches by shared genres, the telling ones last to be dropped',
    () async {
      final source = _Source(
        filters: [
          Filter.fromJson({'__typename': 'HeaderFilter', 'name': 'Note'}),
          _genreGroup(),
        ],
        answer: (search) => [
          for (var i = 0; i < 4 - search.filters!.length; i++)
            _manga(10 + i, 'Match $i'),
        ],
      );
      final (:related, mangas: found) = await similarInSource(
        source,
        _reading,
        wanted: 3,
      );
      expect(related, isTrue);
      expect(found.map((manga) => manga.id), [10, 11, 12]);
      expect(source.searches.map(_picked), [
        [1, 2, 0],
        [1, 2],
        [1],
      ]);
      expect(source.searches.first.filters!.first.position, 1);
      expect(
        source.searches.first.filters!.first.groupChange!.checkBoxState,
        isTrue,
      );
    },
  );

  test('stops at the first search that finds enough', () async {
    final source = _Source(
      filters: [_genreGroup()],
      answer: (_) => [for (var i = 0; i < 9; i++) _manga(10 + i, 'Match $i')],
    );
    expect((await similarInSource(source, _reading)).mangas, hasLength(9));
    expect(source.searches, hasLength(1));
  });

  test('a choice list takes one genre, a tri-state is included', () async {
    final source = _Source(
      filters: [
        Filter.fromJson({
          '__typename': 'SelectFilter',
          'name': 'Genre',
          'selectState': 0,
          'displayValues': ['All', 'Cooking', 'Isekai'],
        }),
        Filter.fromJson({
          '__typename': 'TriStateFilter',
          'name': 'Action',
          'tristate': 'IGNORE',
        }),
      ],
      answer: (_) => [for (var i = 0; i < 9; i++) _manga(10 + i, 'Match $i')],
    );
    await similarInSource(source, _reading);
    final changes = source.searches.single.filters!;
    expect(changes, hasLength(2));
    expect(changes.first.selectState, 2);
    expect(changes.last.triState, TriState.INCLUDE);
  });

  test('a source that loads its genres late is asked again', () async {
    // Until then only the format matches, which says nothing about the story.
    final format = Filter.fromJson({
      '__typename': 'SelectFilter',
      'name': 'Format',
      'selectState': 0,
      'displayValues': ['All', 'Manhwa'],
    });
    final source = _Source(
      filters: [format],
      lateFilters: [format, _genreGroup()],
      answer: (_) => [for (var i = 0; i < 9; i++) _manga(10 + i, 'Match $i')],
    );
    await similarInSource(
      source,
      _reading.copyWith(genre: ['Manhwa', 'Isekai']),
      genreWait: Duration.zero,
    );
    final change = source.searches.single.filters!.single;
    expect((change.position, change.groupChange!.position), (1, 1));
  });

  test('asks for every genre and the most popular first', () async {
    final source = _Source(
      filters: [
        _genreGroup(),
        Filter.fromJson({
          '__typename': 'SelectFilter',
          'name': 'Genre condition',
          'selectState': 0,
          'displayValues': ['OR', 'AND'],
        }),
        Filter.fromJson({
          '__typename': 'SortFilter',
          'name': 'Sort',
          'sortState': {
            '__typename': 'SortSelection',
            'ascending': false,
            'index': 0,
          },
          'displayValues': ['Latest', 'Popularity'],
        }),
      ],
      answer: (_) => [for (var i = 0; i < 9; i++) _manga(10 + i, 'Match $i')],
    );
    await similarInSource(source, _reading);
    final options = source.searches.single.filters!.skip(3).toList();
    expect((options[0].position, options[0].selectState), (1, 1));
    expect((options[1].position, options[1].sortState!.index), (2, 1));
  });

  test('without matching filters, looks for the words of the title', () async {
    final source = _Source(answer: (_) => [_manga(10, 'Blacksmith Life')]);
    expect((await similarInSource(source, _reading)).mangas, hasLength(1));
    expect(source.searches.map((search) => search.query), [
      'blacksmith',
      'wandering',
    ]);
  });

  test('a source that finds nothing like it lists what is popular', () async {
    // No filters, and a search that only finds the series itself.
    final source = _Source(
      answer: (search) => [
        _reading,
        if (search.type == SourceType.POPULAR) _manga(10, 'Everyone reads it'),
      ],
    );
    final (:related, :mangas) = await similarInSource(source, _reading);
    expect(related, isFalse);
    expect(mangas.single.id, 10);
    expect(source.searches.last.type, SourceType.POPULAR);
  });

  test('a source whose search fails still lists what is popular', () async {
    final source = _Source(
      filters: [_genreGroup()],
      answer: (search) => search.type == SourceType.POPULAR
          ? [_manga(10, 'Everyone reads it')]
          : throw StateError('search is broken'),
    );
    final (:related, :mangas) = await similarInSource(source, _reading);
    expect(related, isFalse);
    expect(mangas.single.id, 10);
  });

  test('leaves out the series itself and puts library titles last', () async {
    final source = _Source(
      filters: [_genreGroup()],
      answer: (_) => [
        _reading,
        _manga(2, 'the wandering blacksmith!'),
        _manga(3, 'Owned', inLibrary: true),
        for (var i = 0; i < 6; i++) _manga(10 + i, 'Match $i'),
      ],
    );
    final found = (await similarInSource(source, _reading)).mangas;
    expect(found.map((manga) => manga.id), [10, 11, 12, 13, 14, 15, 3]);
  });

  test('a source that never answers fails, so it can be retried', () async {
    final source = _Source(answer: (_) => throw StateError('offline'));
    await expectLater(similarInSource(source, _reading), throwsStateError);
  });
}
