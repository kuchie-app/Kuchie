import 'dart:async';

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

/// The chapters each library title had when Updates last looked, so only
/// chapters a source added since then count as new, as in Mihon.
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
/// With a [baseline], a title's first check only records its chapters; later
/// checks report chapters added since, unless they are saved or read
/// ([readChapters]). Without one, every chapter newer than the newest saved
/// chapter counts. Once [stopped] answers true no further title is checked.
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
}) async {
  final books = library.where((book) => book.inLibrary).toList();
  if (books.isEmpty) return (items: <LocalMangaUpdate>[], failed: 0);
  final installed = {
    for (final source in await sources.sources())
      if (source.enabled) source.id: source,
  };
  final legacyCatalogs = <String, Future<List<LocalSourceManga>>>{};
  final updates = <LocalMangaUpdate>[];

  Future<LocalMangaUpdate?> loadBook(LocalSeries book) async {
    // Settled before any request, so a left-out title costs no traffic.
    if (await skip?.call(book) ?? false) return null;
    final identity = parseLocalSourceSeriesId(book.id);
    if (identity == null) return null;
    final source = installed[identity.sourceId];
    if (source == null || source.catalogOrigin.toString() != identity.origin) {
      return null;
    }
    final reference = book.source;

    final LocalSourceManga? manga;
    if (reference != null && reference.mangaId == identity.mangaId) {
      manga = sources.restoreSeries(source, reference, book.title).manga;
    } else {
      // Older installations did not persist a locator with downloaded pages.
      final catalog = await legacyCatalogs.putIfAbsent(
        source.id,
        () => sources.browse(source.id),
      );
      manga = catalog.where((item) => item.id == identity.mangaId).firstOrNull;
    }
    if (manga == null) return null;
    final chapters = await sources.chapters(source.id, manga);
    onAnswered?.call(book, source, manga);
    final saved = book.chapters.map((chapter) => chapter.id).toSet();
    final ids = [for (final chapter in chapters) chapter.id];
    final latestFirst = source.chaptersNewestFirst
        ? chapters
        : chapters.reversed.toList();
    final List<LocalSourceChapter> fresh;
    if (baseline != null) {
      final known = await baseline.read(book.id);
      if (known == null) {
        await baseline.write(book.id, ids);
        return null;
      }
      final read = await readChapters?.call(book.id) ?? const <String>{};
      fresh = [
        for (final chapter in latestFirst)
          if (!known.contains(chapter.id) &&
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
      final update = await loadBook(book);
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
  const total = 8;
  final busy = <String, int>{};
  final waiting = [...books];
  var checked = 0;
  var failed = 0;

  String sourceOf(LocalSeries book) =>
      parseLocalSourceSeriesId(book.id)?.sourceId ?? '';

  /// The next title whose source has a free slot.
  LocalSeries? take() {
    for (var i = 0; i < waiting.length; i++) {
      final source = sourceOf(waiting[i]);
      if ((busy[source] ?? 0) < perSource) {
        busy[source] = (busy[source] ?? 0) + 1;
        return waiting.removeAt(i);
      }
    }
    return null;
  }

  final freed = StreamController<void>.broadcast();
  Future<void> worker() async {
    while (waiting.isNotEmpty && !(stopped?.call() ?? false)) {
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
