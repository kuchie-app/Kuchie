import 'dart:async';
import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/domain/updates/updates_filter.dart';
import 'local_catalog.dart';
import 'local_collection_providers.dart';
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
});

/// A check this recent is shown again rather than asking every source.
const localUpdatesFresh = Duration(hours: 3);

class LocalUpdatesNotifier extends Notifier<LocalUpdatesState> {
  @override
  LocalUpdatesState build() => (
    items: const [],
    progress: null,
    running: false,
    checkedAt: null,
    failed: 0,
  );

  static const _baseline = PreferencesUpdateBaseline();

  /// Asks every source of the library for new chapters, unless a recent
  /// check stands and [force] is false.
  Future<void> check({bool force = false}) async {
    if (state.running) return;
    final checked = state.checkedAt;
    if (!force &&
        checked != null &&
        DateTime.now().difference(checked) < localUpdatesFresh) {
      return;
    }
    state = (
      items: const [],
      progress: null,
      running: true,
      checkedAt: state.checkedAt,
      failed: 0,
    );
    final registry = ref.read(localChapterRegistryProvider);
    // A connected server lists its own updates; asking every source for a
    // large library would go on for minutes behind its screens.
    var stopped = false;
    final mode = ref.listen(localLibraryActiveProvider, (_, local) {
      if (!local) stopped = true;
    });
    try {
      final services = await ref.read(localCollectionServicesProvider.future);
      final preferences = LocalPreferences.instance;
      await preferences.load();
      final excluded = preferences.updateExcludedCategories.value;
      final skipNotStarted = preferences.skipUpdatingNotStarted.value;
      final skipUnread = preferences.skipUpdatingUnread.value;
      final library = [
        for (final book in await services.catalog.list())
          // A title in a left-out category stays out, as in Mihon.
          if (!book.categories.any(excluded.contains)) book,
      ];
      Future<Set<String>> readChapters(String seriesId) async => {
        for (final MapEntry(:key, :value)
            in (await services.catalog.chapterMarks(seriesId)).entries)
          if (value.read) key,
      };
      final covers = {
        for (final book in library)
          book.id: localSeriesCoverUrl(book, services.catalog.keptCover),
      };
      final items = <ChapterWithMangaDto>[];
      final result = await loadLocalUpdates(
        services.sources,
        library,
        baseline: _baseline,
        onProgress: (checked, total) => state = (
          items: state.items,
          progress: (checked, total),
          running: true,
          checkedAt: state.checkedAt,
          failed: state.failed,
        ),
        onUpdate: (update) {
          items.addAll(
            localUpdateRows(update, registry, covers[update.seriesId]),
          );
          state = (
            items: List.unmodifiable(items),
            progress: state.progress,
            running: true,
            checkedAt: state.checkedAt,
            failed: state.failed,
          );
        },
        readChapters: readChapters,
        stopped: () => stopped,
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
      final all = <ChapterWithMangaDto>[
        for (final update in result.items)
          ...localUpdateRows(update, registry, covers[update.seriesId]),
      ];
      state = (
        items: List.unmodifiable(all),
        progress: null,
        running: false,
        // Cut short: the next look checks again.
        checkedAt: stopped ? null : DateTime.now(),
        failed: result.failed,
      );
    } catch (_) {
      state = (
        items: state.items,
        progress: null,
        running: false,
        checkedAt: null,
        failed: state.failed + 1,
      );
    } finally {
      mode.close();
    }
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

/// One row per new chapter of [update], newest first.
List<ChapterWithMangaDto> localUpdateRows(
  LocalMangaUpdate update,
  LocalChapterRegistry registry,
  String? coverUrl,
) => [
  for (final chapter in update.newChapters)
    ChapterWithMangaDto.fromJson({
      '__typename': 'ChapterType',
      'chapterNumber': chapter.number ?? 0,
      'fetchedAt': '${DateTime.now().millisecondsSinceEpoch}',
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
      'meta': const <Object>[],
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
/// file, else the source's link.
String? localSeriesCoverUrl(
  LocalSeries book,
  File? Function(String seriesId) keptCover,
) {
  if (book.customCover case final custom?) return custom.uri.toString();
  if (keptCover(book.id) case final kept?) return kept.uri.toString();
  return book.source?.cover?.toString();
}
