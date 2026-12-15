import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_catalog.dart';
import 'local_collection_services.dart';
import 'local_sources.dart';

typedef LocalMangaUpdate = ({
  LocalExtension source,
  LocalSourceManga manga,
  int count,
  String seriesId,
  List<String> chapterIds,

  /// The new chapters themselves, newest first, for a per-chapter list.
  List<LocalSourceChapter> newChapters,
});

/// Whether [chapter] came out in the last two weeks. Updates lists those even
/// when a title's first check already knew them, so it is never blank for long.
bool localChapterRecent(LocalSourceChapter chapter) {
  final uploaded = chapter.uploadDate;
  if (uploaded == null) return false;
  final age = DateTime.now().difference(uploaded);
  return !age.isNegative && age < const Duration(days: 14);
}

/// The chapters each library title had when Updates first looked, so chapters
/// a source added since then count as new, as in Mihon.
abstract interface class LocalUpdateBaseline {
  Future<Set<String>?> read(String seriesId);
  Future<void> write(String seriesId, Iterable<String> chapterIds);
}

/// Keeps the baseline in SharedPreferences.
class PreferencesUpdateBaseline implements LocalUpdateBaseline {
  const PreferencesUpdateBaseline();

  static String _key(String seriesId) => 'local.updates.known.$seriesId';

  @override
  Future<Set<String>?> read(String seriesId) async =>
      (await SharedPreferences.getInstance())
          .getStringList(_key(seriesId))
          ?.toSet();

  @override
  Future<void> write(String seriesId, Iterable<String> chapterIds) async =>
      (await SharedPreferences.getInstance()).setStringList(
        _key(seriesId),
        chapterIds.toList(growable: false),
      );
}

/// Library titles whose source has chapters the reader has not seen.
///
/// With a [baseline], a title's first check records its chapters. Reported are
/// chapters added since and recent ones ([localChapterRecent]), unless they are
/// saved or read ([readChapters]). Without one, every chapter newer than the newest saved
/// chapter counts. Once [stopped] answers true no further title is checked.
/// [savedOnly] looks in the chapter lists kept here and asks no source.
Future<({List<LocalMangaUpdate> items, int failed})> loadLocalUpdates(
  LocalSources sources,
  List<LocalSeries> library, {
  LocalUpdateBaseline? baseline,
  Future<Set<String>> Function(String seriesId)? readChapters,
  void Function(int checked, int total)? onProgress,
  void Function(LocalMangaUpdate update)? onUpdate,
  bool Function()? stopped,
  Future<bool> Function(LocalSeries book)? skip,
  void Function(
    LocalSeries book,
    LocalExtension source,
    LocalSourceManga manga,
  )?
  onAnswered,
  void Function(LocalSeries book)? onFailed,
  bool savedOnly = false,
}) async {
  if (library.isEmpty) return (items: <LocalMangaUpdate>[], failed: 0);
  final installed = {
    for (final source in await sources.sources())
      if (source.enabled) source.id: source,
  };
  // Titles without their extension here have nobody to ask.
  final bySource = <LocalExtension, List<LocalSeries>>{};
  for (final book in library) {
    final identity = parseLocalSourceSeriesId(book.id);
    final source = installed[identity?.sourceId];
    if (book.inLibrary &&
        source != null &&
        source.catalogOrigin.toString() == identity!.origin) {
      (bySource[source] ??= []).add(book);
    }
  }
  onProgress?.call(0, bySource.values.map((titles) => titles.length).sum);
  final books = [
    for (final titles in await [
      for (final MapEntry(:key, :value) in bySource.entries)
        savedOnly
            ? Future.value(value)
            : _likelyUpdatedFirst(sources, key, value),
    ].wait)
      ...titles,
  ];
  final legacyCatalogs = <String, Future<List<LocalSourceManga>>>{};
  final updates = <LocalMangaUpdate>[];

  Future<LocalMangaUpdate?> loadBook(LocalSeries book) async {
    // Settled before any request, so a left-out title costs no traffic.
    if (await skip?.call(book) ?? false) return null;
    final identity = parseLocalSourceSeriesId(book.id)!;
    final source = installed[identity.sourceId]!;
    final reference = book.source;

    final LocalSourceManga? manga;
    if (reference != null && reference.mangaId == identity.mangaId) {
      manga = sources.restoreSeries(source, reference, book.title).manga;
    } else {
      if (savedOnly) return null;
      // Older installations did not persist a locator with downloaded pages.
      final catalog = await legacyCatalogs.putIfAbsent(
        source.id,
        () => sources.browse(source.id),
      );
      manga = catalog.where((item) => item.id == identity.mangaId).firstOrNull;
    }
    if (manga == null) return null;
    var unreachable = false;
    final chapters = savedOnly
        ? await sources.savedChapters(source.id, manga)
        : await sources.chapters(
            source.id,
            manga,
            onFreshness: (fromCache) => unreachable = fromCache,
          );
    if (chapters == null) return null;
    // A kept list is no answer: the title is asked again next time.
    if (unreachable) throw const SocketException('The source did not answer.');
    onAnswered?.call(book, source, manga);
    final saved = book.chapters.map((chapter) => chapter.id).toSet();
    final ids = [for (final chapter in chapters) chapter.id];
    final latestFirst = source.chaptersNewestFirst
        ? chapters
        : chapters.reversed.toList();
    final List<LocalSourceChapter> fresh;
    if (baseline != null) {
      var known = await baseline.read(book.id);
      if (known == null) {
        if (!savedOnly) await baseline.write(book.id, ids);
        known = ids.toSet();
      }
      final read = await readChapters?.call(book.id) ?? const <String>{};
      fresh = [
        for (final chapter in latestFirst)
          if ((!known.contains(chapter.id) || localChapterRecent(chapter)) &&
              !saved.contains(chapter.id) &&
              !read.contains(chapter.id))
            chapter,
      ];
    } else {
      fresh = latestFirst
          .takeWhile((chapter) => !saved.contains(chapter.id))
          .toList();
    }
    return fresh.isEmpty
        ? null
        : (
            source: source,
            manga: manga,
            count: fresh.length,
            seriesId: book.id,
            chapterIds: ids,
            newChapters: fresh,
          );
  }

  final failed = await askLocalSources(
    books,
    (book) async {
      final LocalMangaUpdate? update;
      try {
        update = await loadBook(book);
      } on Object {
        onFailed?.call(book);
        rethrow;
      }
      if (update != null) {
        updates.add(update);
        onUpdate?.call(update);
      }
    },
    onProgress: onProgress,
    stopped: stopped,
  );
  return (items: updates, failed: failed);
}

/// [books] with the titles [source] lists under Latest in front. Many sites
/// answer about one request a second, so a check takes minutes; this way new
/// chapters are found in its first seconds.
Future<List<LocalSeries>> _likelyUpdatedFirst(
  LocalSources sources,
  LocalExtension source,
  List<LocalSeries> books,
) async {
  const pages = 3;
  if (!source.supportsLatest || books.length <= pages) return books;
  final latest = <String>{};
  Future<void> list() async {
    for (var page = 1; page <= pages; page++) {
      final result = await sources.browsePage(
        source.id,
        latest: true,
        page: page,
      );
      latest.addAll(result.items.map((manga) => manga.id));
      if (!result.hasMore) return;
    }
  }

  try {
    await list().timeout(const Duration(seconds: 10));
  } on Object {
    // Only the order depends on it.
  }
  bool listed(LocalSeries book) =>
      latest.contains(parseLocalSourceSeriesId(book.id)!.mangaId);
  return [...books.where(listed), ...books.whereNot(listed)];
}

/// When the chapters in each title's saved list came out, by series. Asks no
/// source, and leaves out titles never listed or without dates.
Future<Map<String, List<DateTime>>> savedReleaseDates(
  LocalSources sources,
  Iterable<LocalSeries> library, {
  bool Function()? stopped,
}) async {
  final installed = {
    for (final source in await sources.sources()) source.id: source,
  };
  final releases = <String, List<DateTime>>{};
  // One by one: a large library's lists take a while to read, and the screen
  // has to stay smooth meanwhile.
  for (final book in library) {
    if (stopped?.call() ?? false) break;
    final reference = book.source;
    final source = installed[reference?.sourceId];
    if (reference == null || source == null) continue;
    try {
      final chapters = await sources.savedChaptersOf(
        source,
        sources.restoreSeries(source, reference, book.title).manga,
      );
      final dates = [
        for (final chapter in chapters ?? const []) ?chapter.uploadDate,
      ];
      if (dates.isNotEmpty) releases[book.id] = dates.cast<DateTime>();
    } on Object {
      // Disabled, or its saved address no longer fits: nothing known.
    }
  }
  return releases;
}

/// Runs [ask] for every title; returns how many failed.
///
/// A pool rather than fixed batches, so one slow title holds up only its own
/// slot. Each source answers at most two titles at once, as sites rate-limit;
/// different sources run side by side.
Future<int> askLocalSources(
  List<LocalSeries> books,
  Future<void> Function(LocalSeries book) ask, {
  int perSource = 2,
  void Function(int checked, int total)? onProgress,
  bool Function()? stopped,
}) async {
  String sourceOf(LocalSeries book) =>
      parseLocalSourceSeriesId(book.id)?.sourceId ?? '';
  final order = Map<LocalSeries, int>.identity();
  for (var i = 0; i < books.length; i++) {
    order.putIfAbsent(books[i], () => i);
  }
  const total = 8;
  final busy = <String, int>{};
  // One queue per source, in the order given: picking the next title looks
  // at each source once, not at every title still waiting. Scanning a list
  // of 10,000 at each pick held up the screen during a check.
  final queues = <String, ListQueue<LocalSeries>>{};
  for (final book in books) {
    queues.putIfAbsent(sourceOf(book), ListQueue.new).add(book);
  }
  var left = books.length;
  var checked = 0;
  var failed = 0;

  /// The next title whose source has a free slot: of the sources with one,
  /// the one whose next title came first in [books].
  LocalSeries? take() {
    String? pick;
    int? at;
    for (final MapEntry(:key, :value) in queues.entries) {
      if (value.isEmpty || (busy[key] ?? 0) >= perSource) continue;
      final position = order[value.first]!;
      if (at == null || position < at) {
        pick = key;
        at = position;
      }
    }
    if (pick == null) return null;
    busy[pick] = (busy[pick] ?? 0) + 1;
    left--;
    return queues[pick]!.removeFirst();
  }

  final freed = StreamController<void>.broadcast();
  Future<void> worker() async {
    while (left > 0 && !(stopped?.call() ?? false)) {
      final book = take();
      if (book == null) {
        // Every waiting title's source is busy; wait for a slot.
        await freed.stream.first;
        continue;
      }
      try {
        await ask(book);
      } on Object {
        failed++;
      } finally {
        busy[sourceOf(book)] = busy[sourceOf(book)]! - 1;
        checked++;
        onProgress?.call(checked, books.length);
        freed.add(null);
      }
    }
  }

  await Future.wait([for (var i = 0; i < total; i++) worker()]);
  await freed.close();
  return failed;
}
