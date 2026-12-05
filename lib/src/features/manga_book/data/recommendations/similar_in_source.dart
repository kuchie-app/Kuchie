import '../../../browse_center/data/source_repository/source_repository.dart';
import '../../../browse_center/domain/filter/filter_model.dart';
import '../../../browse_center/domain/source/source_model.dart';
import '../../../library/domain/duplicate_matcher.dart';
import '../../domain/manga/manga_model.dart';

/// Genres so common that they say little about a story. They only narrow a
/// search once the telling genres are used up.
const _broadGenres = {
  'action', 'adventure', 'comedy', 'drama', 'fantasy', 'romance', //
};

/// How a series is drawn, which some sources list among its genres.
const _formats = {
  'manga', 'manhwa', 'manhua', 'webtoon', 'webtoons', 'long strip', //
  'full color', 'color', 'doujinshi', 'one shot', 'oneshot',
};

/// Words that appear in too many titles to find anything related.
const _fillerWords = {
  'after', 'another', 'because', 'before', 'from', 'have', 'into', 'just', //
  'manga', 'manhwa', 'story', 'that', 'the', 'their', 'this', 'became',
  'when', 'which', 'with', 'world', 'your', 'desu', 'kara', 'made', 'nara',
};

/// More genres than this match almost nothing but the series itself.
const _maxGenres = 3;

typedef _GenreFilter = ({int position, int? inGroup, FilterChange change});

/// The source's own filter for each of [genres], telling genres first.
List<_GenreFilter> _genreFilters(List<Filter> filters, List<String> genres) {
  final found = <String, _GenreFilter>{};
  void look(PrimitiveFilter filter, int position, {int? group}) {
    void add(String? name, FilterChange change) {
      final key = normalizeTitle(name ?? '');
      if (key.isEmpty || found.containsKey(key)) return;
      found[key] = (
        position: group ?? position,
        inGroup: group == null ? null : position,
        change: group == null
            ? change
            : FilterChange(position: group, groupChange: change),
      );
    }

    switch (filter) {
      case FilterCheckBox(:final name):
        add(name, FilterChange(position: position, checkBoxState: true));
      case FilterTriState(:final name):
        add(name, FilterChange(position: position, triState: TriState.INCLUDE));
      case FilterSelect(:final displayValues):
        for (final (index, value) in displayValues.indexed) {
          add(value, FilterChange(position: position, selectState: index));
        }
      default:
    }
  }

  for (final (position, filter) in filters.indexed) {
    if (filter is FilterGroup) {
      for (final (child, childFilter) in filter.groupState.indexed) {
        look(childFilter, child, group: position);
      }
    } else {
      look(filter, position);
    }
  }
  final wanted = {for (final genre in genres) normalizeTitle(genre)}
    ..removeAll(_formats);
  // A choice list takes one genre at a time.
  final used = <(int, int?)>{};
  return [
    for (final broad in const [false, true])
      for (final genre in wanted)
        if (_broadGenres.contains(genre) == broad)
          if (found[genre] case final filter?
              when used.add((filter.position, filter.inGroup)))
            filter,
  ];
}

/// What makes a genre search useful, for sources that let it be chosen: titles
/// with every genre rather than any of them, the most popular first.
List<FilterChange> _searchOptions(List<Filter> filters) {
  final options = <FilterChange>[];
  void look(PrimitiveFilter filter, int position, {int? group}) {
    final change = switch (filter) {
      FilterSort(:final displayValues) => switch (_popular(displayValues)) {
        -1 => null,
        final index => FilterChange(
          position: position,
          sortState: SortStateChange(ascending: false, index: index),
        ),
      },
      FilterSelect(:final displayValues) => switch (_every(displayValues)) {
        -1 => switch (_popular(displayValues)) {
          -1 => null,
          final index => FilterChange(position: position, selectState: index),
        },
        final index => FilterChange(position: position, selectState: index),
      },
      _ => null,
    };
    if (change == null) return;
    options.add(
      group == null
          ? change
          : FilterChange(position: group, groupChange: change),
    );
  }

  for (final (position, filter) in filters.indexed) {
    if (filter is FilterGroup) {
      for (final (child, childFilter) in filter.groupState.indexed) {
        look(childFilter, child, group: position);
      }
    } else {
      look(filter, position);
    }
  }
  return options;
}

/// "Popular", "Popularity", "Populer", "Popularité"…
int _popular(List<String> values) =>
    values.indexWhere((value) => normalizeTitle(value).startsWith('popul'));

/// The "And" of a choice between "And" and "Or".
int _every(List<String> values) {
  final names = [for (final value in values) normalizeTitle(value)];
  return names.contains('or') ? names.indexOf('and') : -1;
}

/// The words of [title] most likely to name its subject, longest first.
List<String> _titleWords(String title) =>
    normalizeTitle(title)
        .split(' ')
        .where((word) => word.length > 3 && !_fillerWords.contains(word))
        .toSet()
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));

/// What a source has to read next. Not [related] when it is simply popular.
typedef SourceSuggestions = ({bool related, List<MangaDto> mangas});

/// Series like [manga] in the source it is read from: those sharing its
/// genres, through the filters the source offers, or else its title words.
/// A source that can find neither still has its popular series, so this works
/// with any of them. Asks for at most a handful of pages.
///
/// Many sources only fetch their genres once their filters are asked for, so
/// a list without any is read again after [genreWait].
Future<SourceSuggestions> similarInSource(
  SourceRepository repository,
  MangaDto manga, {
  int wanted = 6,
  Duration genreWait = const Duration(seconds: 2),
}) async {
  final sourceId = manga.sourceId;
  final found = <int, MangaDto>{};
  Object? failure;
  var answered = false;

  Future<void> search({
    SourceType type = SourceType.SEARCH,
    String? query,
    List<FilterChange>? filters,
  }) async {
    try {
      final page = await repository.fetchSourceManga(
        sourceId: sourceId,
        sourceType: type,
        page: 1,
        query: query,
        filters: filters,
      );
      answered = true;
      final self = normalizeTitle(manga.title);
      for (final entry in page?.mangas ?? const <MangaDto>[]) {
        if (entry.id == manga.id || normalizeTitle(entry.title) == self) {
          continue;
        }
        found.putIfAbsent(entry.id, () => entry);
      }
    } catch (error) {
      failure = error;
    }
  }

  var genreFilters = const <_GenreFilter>[];
  var options = const <FilterChange>[];
  if (manga.genre.isNotEmpty) {
    try {
      for (final again in const [false, true]) {
        if (again) await Future<void>.delayed(genreWait);
        final filters = await repository.getSourceFilter(sourceId) ?? const [];
        genreFilters = _genreFilters(filters, manga.genre);
        options = _searchOptions(filters);
        if (genreFilters.isNotEmpty || filters.isEmpty) break;
      }
    } catch (error) {
      failure = error;
    }
  }
  // All of the telling genres first, then fewer until there is enough.
  var count = genreFilters.length.clamp(0, _maxGenres);
  for (; count > 0 && found.length < wanted && failure == null; count--) {
    await search(
      filters: [
        for (final filter in genreFilters.take(count)) filter.change,
        ...options,
      ],
    );
  }
  if (found.isEmpty) {
    for (final word in _titleWords(manga.title).take(2)) {
      await search(query: word);
      if (found.length >= wanted) break;
    }
  }
  final related = found.isNotEmpty;
  if (!related) await search(type: SourceType.POPULAR);
  if (found.isEmpty && !answered && failure != null) throw failure!;
  // Something new to read comes before what is already in the library.
  return (
    related: related,
    mangas: [
      ...found.values.where((entry) => !entry.user.inLibrary),
      ...found.values.where((entry) => entry.user.inLibrary),
    ],
  );
}
