import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../manga_book/domain/chapter/chapter_bookmarks.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import '../../manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../manga_book/domain/updates/updates_filter.dart';
import 'local_catalog.dart';
import 'local_collection_providers.dart';
import 'local_cover_keeper.dart';
import 'local_library_bridge.dart';
import 'local_preferences.dart';
import 'local_updates.dart';

/// Updates in Local mode: new chapters the library's sources list, in the
/// shape the Updates screen reads. Checked on demand, as no server keeps it.
typedef LocalUpdatesState = ({
  List<ChapterWithMangaDto> items,

  /// Titles checked of all, while a check runs.
  (int, int)? progress,
  bool running,
  DateTime? checkedAt,
  int failed,

  /// Series whose source gave no answer the last time it was asked.
  Set<String> unanswered,
});

/// A check this recent is shown again rather than asking every source.
const localUpdatesFresh = Duration(hours: 3);

class LocalUpdatesNotifier extends Notifier<LocalUpdatesState> {
  @override
  LocalUpdatesState build() {
    _restored = false;
    _restoring = null;
    _asked = {};
    _found.clear();
    ref.onDispose(_stopShowing);
    // A title without a known cover gets it once kept, as in the Library.
    ref.listen(localCoverEpochProvider, (_, _) => _fillCovers());
    return (
      items: const [],
      progress: null,
      running: false,
      checkedAt: null,
      failed: 0,
      unanswered: const {},
    );
  }

  static const _baseline = PreferencesUpdateBaseline();

  var _restored = false;
  Future<void>? _restoring;

  /// Shows what the last check found, once, before any source is asked. The
  /// Updates page waits for it, so it never shows an empty list first.
  Future<void> restoreSaved() => _restoring ??= _restoreSaved();

  Future<void> _restoreSaved() async {
    try {
      final registry = ref.read(localChapterRegistryProvider);
      final services = await ref.read(localCollectionServicesProvider.future);
      final catalog = services.catalog;
      await catalog.loadKeptCovers();
      final books = await catalog.list();
      if (_restored || !ref.mounted) return;
      final last = await _restore(catalog, books, registry);
      if (_restored || !ref.mounted) return;
      _restored = true;
      if (last != null) {
        _asked = last.asked;
        _set(
          items: last.items,
          checkedAt: last.checkedAt,
          unanswered: last.unanswered,
        );
      }
    } on Object {
      // Nothing saved to show; the check lists what the sources say.
      _restored = true;
    }
  }

  /// When each title's source last answered: a check cut short goes on where
  /// it stopped.
  var _asked = <String, int>{};
  Future<void> _saving = Future.value();

  /// Shows what the last check found, then asks every source of the library
  /// for new chapters, unless that check is recent and [force] is false.
  /// [categoryId] asks only for the titles in that category.
  Future<void> check({bool force = false, int? categoryId}) async {
    if (state.running) return;
    _set(running: true, failed: 0);
    final registry = ref.read(localChapterRegistryProvider);
    // A connected server lists its own updates; asking every source for a
    // large library would go on for minutes behind its screens.
    var stopped = false;
    final mode = ref.listen(localLibraryActiveProvider, (_, local) {
      if (!local) stopped = true;
    });
    // Delete data starts this over; its titles must not come back.
    var discarded = false;
    ref.onDispose(() => stopped = discarded = true);
    try {
      final services = await ref.read(localCollectionServicesProvider.future);
      final catalog = services.catalog;
      await catalog.loadKeptCovers();
      final books = await catalog.list();
      await restoreSaved();
      if (discarded) return;
      final preferences = LocalPreferences.instance;
      await preferences.load();
      final excluded = preferences.updateExcludedCategories.value;
      final skipNotStarted = preferences.skipUpdatingNotStarted.value;
      final skipUnread = preferences.skipUpdatingUnread.value;
      final library = [
        for (final book in books)
          // A title in a left-out category stays out, as in Mihon, unless
          // that category itself is checked.
          if (book.inLibrary &&
              (_inCategory(book, categoryId) ||
                  !book.categories.any(excluded.contains)))
            book,
      ];
      Future<Set<String>> readChapters(String seriesId) async => {
        for (final MapEntry(:key, :value) in (await catalog.chapterMarks(
          seriesId,
        )).entries)
          if (value.read) key,
      };
      final byId = {for (final book in library) book.id: book};
      List<ChapterWithMangaDto> rows(LocalMangaUpdate update) =>
          localUpdateRows(
            update,
            registry,
            localSeriesCoverUrl(byId[update.seriesId]!, catalog.keptCover),
          );

      // Nothing listed yet: the chapter lists kept here know the recent ones.
      if (state.items.isEmpty) {
        final kept = await loadLocalUpdates(
          services.sources,
          library,
          baseline: _baseline,
          readChapters: readChapters,
          stopped: () => stopped,
          savedOnly: true,
        );
        if (discarded) return;
        _show([for (final update in kept.items) ...rows(update)]);
      }
      bool recent(DateTime? time) =>
          !force &&
          time != null &&
          DateTime.now().difference(time) < localUpdatesFresh;
      if (recent(state.checkedAt)) {
        _set(running: false);
        return;
      }
      final details = <LocalSeries, Future<void> Function()>{};
      final unanswered = <String>{};
      // Chapters Updates showed before this check are not new to the user.
      final listedBefore = {
        for (final item in state.items) '${item.mangaId}:${item.url}',
      };
      final counted = Stopwatch()..start();
      final result = await loadLocalUpdates(
        services.sources,
        [
          for (final book in library)
            if ((categoryId == null || _inCategory(book, categoryId)) &&
                !recent(switch (_asked[book.id]) {
                  final int time => DateTime.fromMillisecondsSinceEpoch(time),
                  null => null,
                }))
              book,
        ],
        baseline: _baseline,
        onProgress: (checked, total) {
          // Nobody reads a count that changes more often than this.
          if (discarded ||
              checked > 0 &&
                  checked < total &&
                  counted.elapsedMilliseconds < 100) {
            return;
          }
          counted.reset();
          _set(progress: (checked, total));
        },
        onUpdate: (update) {
          if (discarded) return;
          final shown = rows(update);
          _showSoon(shown);
          _saveNowAndThen(catalog, registry);
          _autoSaving = _autoSaving.then(
            (_) => _autoDownload(
              update,
              byId[update.seriesId]!,
              shown,
              readChapters,
              listedBefore,
            ),
          );
        },
        readChapters: readChapters,
        stopped: () => stopped,
        onFailed: (book) => unanswered.add(book.id),
        onAnswered: (book, source, manga) {
          if (discarded) return;
          details[book] = () =>
              refreshLocalDetails(services, book, source, manga);
          // Before this title counts as asked: its chapters are not in yet.
          if (details.length % 10 == 0) _saveNowAndThen(catalog, registry);
          _asked[book.id] = DateTime.now().millisecondsSinceEpoch;
        },
        skip: !skipNotStarted && !skipUnread
            ? null
            : (book) async {
                final read = await readChapters(book.id);
                if (skipNotStarted && read.isEmpty) return true;
                if (!skipUnread) return false;
                // The chapters the last check listed; a title never checked
                // has nothing known to be unread yet.
                final known = await _baseline.read(book.id);
                return known != null && known.any((id) => !read.contains(id));
              },
      );
      if (discarded) return;
      _showFound();
      // A title leaves the list when its source has nothing new anymore; one
      // that didn't answer stays.
      final listed = {for (final book in library) localLibraryId(book.id)}
        ..removeAll(details.keys.map((book) => localLibraryId(book.id)))
        ..addAll(result.items.map((item) => localLibraryId(item.seriesId)));
      if (!state.items.every((item) => listed.contains(item.mangaId))) {
        _set(
          items: List.unmodifiable(
            state.items.where((item) => listed.contains(item.mangaId)),
          ),
        );
      }
      // Cut short or without a connection: the next look checks again.
      final complete = !stopped && (details.isNotEmpty || result.failed == 0);
      final kept = {for (final book in library) book.id};
      _set(
        running: false,
        checkedAt: complete && categoryId == null ? DateTime.now() : null,
        failed: result.failed,
        // Without a connection nobody answers, which says nothing of a source.
        unanswered: details.isEmpty
            ? null
            : {
                ...state.unanswered.where(kept.contains),
                ...unanswered,
              }.difference({for (final book in details.keys) book.id}),
      );
      _asked.removeWhere((id, _) => !kept.contains(id));
      _save(catalog, registry);
      if (preferences.refreshMetadata.value && !stopped) {
        unawaited(_refreshMetadata(details));
      }
    } catch (_) {
      if (!discarded) {
        _showFound();
        _set(running: false, failed: state.failed + 1);
      }
    } finally {
      if (!discarded) _stopShowing();
      mode.close();
    }
  }

  /// Auto-downloads run one title at a time, in the order checks find them.
  Future<void> _autoSaving = Future.value();

  /// Saves [update]'s chapters that came out since auto-download last looked
  /// at the title, as the Download settings ask. Chapters it has seen once
  /// never come back, so a download the user deletes stays deleted.
  Future<void> _autoDownload(
    LocalMangaUpdate update,
    LocalSeries book,
    List<ChapterWithMangaDto> rows,
    Future<Set<String>> Function(String seriesId) readChapters,
    Set<String> listedBefore,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$localAutoDownloadSeenPrefix${update.seriesId}';
      // A title auto-download never looked at: everything it had at the
      // first update check, and what Updates already listed, is old.
      final mangaId = localLibraryId(update.seriesId);
      final seen =
          prefs.getStringList(key)?.toSet() ??
          switch (await _baseline.read(update.seriesId)) {
            final Set<String> known => {
              ...known,
              for (final id in update.chapterIds)
                if (listedBefore.contains('$mangaId:$id')) id,
            },
            null => update.chapterIds.toSet(),
          };
      await prefs.setStringList(key, {...seen, ...update.chapterIds}.toList());
      final preferences = LocalPreferences.instance;
      if (!preferences.autoDownloadNew.value) return;
      final picked = localAutoDownloadPick(
        newestFirst: [for (final chapter in update.newChapters) chapter.id],
        allIds: update.chapterIds,
        seen: seen,
        read: await readChapters(update.seriesId),
        categories: book.categories.isEmpty
            ? const {LocalPreferences.defaultCategoryKey}
            : book.categories.toSet(),
        wanted: preferences.autoDownloadCategories.value,
        skipUnread: preferences.autoDownloadSkipUnread.value,
        limit: preferences.autoDownloadLimit.value,
      );
      if (picked.isEmpty) return;
      final ids = {for (final row in rows) row.url: row.id};
      final save = ref.read(localLibraryActionsProvider).downloadChapters;
      await save?.call([
        for (final id in picked)
          if (ids[id] case final int chapter) chapter,
      ]);
    } catch (_) {
      // A failed auto-download leaves the chapters in Updates to save by hand.
    }
  }

  static bool _inCategory(LocalSeries book, int? categoryId) =>
      categoryId != null &&
      book.categories.any((name) => localCategoryId(name) == categoryId);

  /// Null keeps what is there; a check that ends has no progress.
  void _set({
    List<ChapterWithMangaDto>? items,
    (int, int)? progress,
    bool? running,
    DateTime? checkedAt,
    int? failed,
    Set<String>? unanswered,
  }) => state = (
    items: items ?? state.items,
    progress: running == null ? progress ?? state.progress : null,
    running: running ?? state.running,
    checkedAt: checkedAt ?? state.checkedAt,
    failed: failed ?? state.failed,
    unanswered: unanswered ?? state.unanswered,
  );

  /// Chapters found since the list last changed.
  final _found = <ChapterWithMangaDto>[];
  Timer? _showing;

  /// Shows [rows], at most once a second: a large library's check can find
  /// some many times a second, and each time the whole list is drawn again.
  void _showSoon(List<ChapterWithMangaDto> rows) {
    _found.addAll(rows);
    if (_showing == null) _showFound();
  }

  void _showFound() {
    _stopShowing();
    if (_found.isEmpty) return;
    final rows = [..._found];
    _found.clear();
    _show(rows);
    _showing = Timer(const Duration(seconds: 1), _showFound);
  }

  void _stopShowing() {
    _showing?.cancel();
    _showing = null;
  }

  /// Puts the titles' new chapters in the list, newest first. Chapters listed
  /// before keep the time they were found.
  void _show(List<ChapterWithMangaDto> rows) {
    final known = {for (final item in state.items) item.id: item};
    final titles = {for (final row in rows) row.mangaId};
    if (rows.every((row) => known.containsKey(row.id)) &&
        rows.length ==
            state.items.where((item) => titles.contains(item.mangaId)).length) {
      return;
    }
    final items = [
      for (final item in [
        for (final row in rows) known[row.id] ?? row,
        for (final item in state.items)
          if (!titles.contains(item.mangaId)) item,
      ])
        (at: int.parse(item.fetchedAt), item: item),
    ];
    mergeSort(items, compare: (a, b) => b.at - a.at);
    _set(items: List.unmodifiable([for (final row in items) row.item]));
  }

  /// Fills in the covers of rows listed before their title's cover was
  /// known. A row that has a cover keeps it, so no image reloads.
  void _fillCovers() {
    if (state.items.isEmpty) return;
    final series = ref.read(localLibraryIndexProvider).value?.series;
    final catalog = ref.read(localCollectionServicesProvider).value?.catalog;
    if (series == null || catalog == null) return;
    var changed = false;
    final items = [
      for (final item in state.items)
        if ((item.manga.thumbnailUrl ?? '').isEmpty &&
            series[item.mangaId] != null)
          () {
            final url = localSeriesCoverUrl(
              series[item.mangaId]!,
              catalog.keptCover,
            );
            if (url == null) return item;
            changed = true;
            return item.copyWith(manga: item.manga.copyWith(thumbnailUrl: url));
          }()
        else
          item,
    ];
    if (changed) _set(items: List.unmodifiable(items));
  }

  /// Shows what was read, bookmarked or saved since, so a chapter ticks off
  /// in the list and stays so when a check adds to it.
  Future<void> refreshMarks() async {
    if (state.items.isEmpty) return;
    final registry = ref.read(localChapterRegistryProvider);
    final services = await ref.read(localCollectionServicesProvider.future);
    final catalog = services.catalog;
    final listed = {
      for (final item in state.items)
        item.id: (registry[item.id]!.seriesId, item.url),
    };
    final series = {for (final (id, _) in listed.values) id};
    final saved = {
      for (final book in await catalog.list())
        if (series.contains(book.id))
          for (final chapter in book.chapters) (book.id, chapter.id),
    };
    final marks = await catalog.marksOf(listed.values);
    if (!ref.mounted) return;
    // Chapters listed while that was read keep what they say.
    var changed = false;
    final items = [
      for (final item in state.items)
        if (listed[item.id] case final chapter?)
          () {
            final mark = marks[chapter];
            final user = item.user.copyWith(
              isRead: mark?.read ?? false,
              isBookmarked: mark?.bookmarked ?? false,
              isDownloaded: saved.contains(chapter),
            );
            final pages = mark?.bookmarked ?? false ? mark?.pages : null;
            if (user == item.user && pages == item.bookmarkPagesKept) {
              return item;
            }
            changed = true;
            return item.copyWith(
              user: user,
              meta: item.rowMetaWithPages(pages),
            );
          }()
        else
          item,
    ];
    if (changed) _set(items: List.unmodifiable(items));
  }

  var _savedAt = DateTime(0);

  /// [_save] while a check runs. What is not saved yet when Kuchie closes is
  /// asked again.
  void _saveNowAndThen(LocalCatalog catalog, LocalChapterRegistry registry) {
    if (DateTime.now().difference(_savedAt).inSeconds.abs() < 5) return;
    _showFound();
    _save(catalog, registry);
  }

  /// Each row as it is saved, so a save writes out only the new ones.
  static final _rowJson = Expando<String>();

  void _save(LocalCatalog catalog, LocalChapterRegistry registry) {
    _savedAt = DateTime.now();
    final rows = [
      for (final item in state.items)
        _rowJson[item] ??= jsonEncode({
          'series': registry[item.id]!.seriesId,
          'row': item.toJson(),
        }),
    ].join(',');
    final rest = jsonEncode({
      'checkedAt': state.checkedAt?.millisecondsSinceEpoch,
      'asked': _asked,
      'unanswered': state.unanswered.toList(),
    });
    final json = '${rest.substring(0, rest.length - 1)},"rows":[$rows]}';
    _saving = _saving.then((_) async {
      try {
        final partial = File('${catalog.updatesFile.path}.part');
        await partial.writeAsString(json);
        await partial.rename(catalog.updatesFile.path);
      } on FileSystemException {
        // The next launch checks again.
      }
    });
  }

  /// What the last check found and the reader has not read or saved since.
  Future<
    ({
      List<ChapterWithMangaDto> items,
      DateTime? checkedAt,
      Map<String, int> asked,
      Set<String> unanswered,
    })?
  >
  _restore(
    LocalCatalog catalog,
    List<LocalSeries> books,
    LocalChapterRegistry registry,
  ) async {
    try {
      if (!await catalog.updatesFile.exists()) return null;
      final data = jsonDecode(await catalog.updatesFile.readAsString()) as Map;
      final library = {
        for (final book in books)
          if (book.inLibrary) book.id: book,
      };
      final rows = [
        for (final entry in data['rows'] as List)
          if (library[(entry as Map)['series']] case final book?)
            (book: book, row: entry['row'] as Map<String, dynamic>),
      ];
      final marks = await catalog.marksOf([
        for (final (:book, :row) in rows) (book.id, row['url'] as String),
      ]);
      final items = <ChapterWithMangaDto>[];
      for (final (:book, :row) in rows) {
        final chapterId = row['url'] as String;
        if ((marks[(book.id, chapterId)]?.read ?? false) ||
            book.chapters.any((chapter) => chapter.id == chapterId)) {
          continue;
        }
        registry.register((
          seriesId: book.id,
          chapterId: chapterId,
          title: row['name'] as String,
          extension: null,
          manga: null,
          chapter: null,
        ));
        // Files move with every app update.
        (row['manga'] as Map)['thumbnailUrl'] = localSeriesCoverUrl(
          book,
          catalog.keptCover,
        );
        items.add(ChapterWithMangaDto.fromJson(row));
      }
      return (
        items: List<ChapterWithMangaDto>.unmodifiable(items),
        checkedAt: switch (data['checkedAt']) {
          final int time => DateTime.fromMillisecondsSinceEpoch(time),
          _ => null,
        },
        asked: (data['asked'] as Map).cast<String, int>(),
        unanswered: {
          for (final id in data['unanswered'] as List? ?? const [])
            if (library.containsKey(id)) id as String,
        },
      );
    } on Object {
      // Unreadable: the sources are asked again.
      return null;
    }
  }

  /// Covers and genres follow once the new chapters are listed, so the check
  /// is no slower for them.
  Future<void> _refreshMetadata(
    Map<LocalSeries, Future<void> Function()> details,
  ) async {
    await askLocalSources(
      details.keys.toList(),
      (book) => details[book]!(),
      // The next check asks again.
      stopped: () =>
          !ref.mounted ||
          state.running ||
          !ref.read(localLibraryActiveProvider),
    );
    if (!ref.mounted) return;
    ref.invalidate(localLibraryIndexProvider);
    // Covers the sources just gave, for rows listed without one.
    try {
      await ref.read(localLibraryIndexProvider.future);
    } on Object {
      return;
    }
    if (ref.mounted) _fillCovers();
  }
}

final localUpdatesProvider =
    NotifierProvider<LocalUpdatesNotifier, LocalUpdatesState>(
      LocalUpdatesNotifier.new,
    );

/// [items] after the Updates filter, applied here as no server does.
List<ChapterWithMangaDto> filterLocalUpdates(
  List<ChapterWithMangaDto> items,
  UpdatesFilter filter,
) => [
  for (final item in items)
    if ((filter.downloaded == null ||
            filter.downloaded == item.user.isDownloaded) &&
        (filter.unread == null || filter.unread == !item.user.isRead) &&
        (filter.started == null ||
            filter.started == (item.user.lastPageRead > 0)) &&
        (filter.bookmarked == null ||
            filter.bookmarked == item.user.isBookmarked))
      item,
];

/// One row per new chapter of [update], newest first. A recent chapter is
/// listed under the day it came out, any other under the day it was found.
List<ChapterWithMangaDto> localUpdateRows(
  LocalMangaUpdate update,
  LocalChapterRegistry registry,
  String? coverUrl,
) => [
  for (final chapter in update.newChapters)
    ChapterWithMangaDto.fromJson({
      '__typename': 'ChapterType',
      'chapterNumber': chapter.number ?? 0,
      'fetchedAt':
          '${(localChapterRecent(chapter) ? chapter.uploadDate! : DateTime.now()).millisecondsSinceEpoch ~/ 1000}',
      'id': registry.register((
        seriesId: update.seriesId,
        chapterId: chapter.id,
        title: chapter.title,
        extension: update.source,
        manga: update.manga,
        chapter: chapter,
      )),
      'user': {
        '__typename': 'ChapterUserType',
        'isBookmarked': false,
        'isDownloaded': false,
        'isRead': false,
        'lastPageRead': 0,
        'lastReadAt': '0',
      },
      'mangaId': localLibraryId(update.seriesId),
      'name': chapter.title,
      'pageCount': 0,
      'realUrl': null,
      'scanlator': null,
      'sourceOrder': 0,
      'uploadDate': '${chapter.uploadDate?.millisecondsSinceEpoch ?? 0}',
      'url': chapter.id,
      'meta': [
        if (chapter.number == null)
          {
            '__typename': 'ChapterMetaType',
            'key': unnumberedChapterMetaKey,
            'value': 'true',
          },
      ],
      'manga': {
        '__typename': 'MangaType',
        'age': null,
        'artist': null,
        'author': null,
        'chaptersLastFetchedAt': null,
        'description': null,
        'genre': const <String>[],
        'id': localLibraryId(update.seriesId),
        'user': {
          '__typename': 'MangaUserType',
          'inLibrary': true,
          'inLibraryAt': '0',
          'unreadCount': update.count,
        },
        'initialized': true,
        'lastFetchedAt': null,
        'meta': const <Object>[],
        'realUrl': null,
        'sourceId': update.source.id,
        'status': 'UNKNOWN',
        'thumbnailUrl': coverUrl ?? update.manga.cover?.toString(),
        'thumbnailUrlLastFetched': null,
        'title': update.manga.title,
        'updateStrategy': 'ALWAYS_UPDATE',
        'url': update.manga.id,
      },
    }),
];

/// The cover the shared screens' images load: the user's or kept cover as a
/// file, else the source's link, else an imported file's first page.
String? localSeriesCoverUrl(
  LocalSeries book,
  File? Function(String seriesId) keptCover,
) {
  if (book.customCover case final custom?) return custom.uri.toString();
  if (keptCover(book.id) case final kept?) return kept.uri.toString();
  if (book.isFile) return book.chapters.firstOrNull?.cover?.uri.toString();
  return book.source?.cover?.toString();
}

/// Where auto-download keeps, per title, the chapters it has already seen.
const localAutoDownloadSeenPrefix = 'local.downloads.autoNewSeen.';

/// The chapters auto-download saves, oldest first: those in [newestFirst]
/// it has not [seen], unless the title's [categories] are not [wanted]
/// (empty wants all), or [skipUnread] and an older chapter is still unread.
/// [limit] above 0 keeps only that many.
List<String> localAutoDownloadPick({
  required List<String> newestFirst,
  required List<String> allIds,
  required Set<String> seen,
  required Set<String> read,
  required Set<String> categories,
  required Set<String> wanted,
  required bool skipUnread,
  required int limit,
}) {
  if (wanted.isNotEmpty && !categories.any(wanted.contains)) return const [];
  final fresh = [
    for (final id in newestFirst.reversed)
      if (!seen.contains(id)) id,
  ];
  if (fresh.isEmpty) return const [];
  if (skipUnread &&
      allIds.any((id) => seen.contains(id) && !read.contains(id))) {
    return const [];
  }
  return limit > 0 && fresh.length > limit ? fresh.sublist(0, limit) : fresh;
}
