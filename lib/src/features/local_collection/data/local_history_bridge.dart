import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide LocalHistoryEntry;

import '../../history/domain/history_item.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import 'local_catalog.dart';
import 'local_collection_providers.dart';
import 'local_collection_services.dart';
import 'local_history.dart';
import 'local_library_bridge.dart';

/// This iPhone's reading history in the shape the History screen reads:
/// one row per series, its latest chapter, as in Mihon.
class LocalHistoryIndex {
  LocalHistoryIndex({
    required this.items,
    required this.entries,
    required this.covers,
    this.series = const {},
  });

  final List<HistoryItemDto> items;

  /// Chapter number → the history entry behind it.
  final Map<int, LocalHistoryEntry> entries;

  /// Series number → its cover on this iPhone.
  final Map<int, ImageProvider> covers;

  /// Series number → the series as History knows it. Reads of titles that
  /// were never saved here (opened from Browse, or brought by sync) live
  /// only in History, so their pages open from this.
  final Map<int, LocalSeries> series;

  LocalHistoryEntry? entryFor(HistoryItemDto item) => entries[item.id];
}

final localHistoryIndexProvider = FutureProvider<LocalHistoryIndex>((
  ref,
) async {
  // Read again when the Local screens come back, as the Library is.
  ref.watch(localLibraryActiveProvider);
  final services = await ref.watch(localCollectionServicesProvider.future);
  return readLocalHistoryIndex(
    services,
    ref.read(localChapterRegistryProvider),
  );
});

/// What was read of the imported files, which Server mode shows among the
/// server's History.
final fileHistoryProvider = FutureProvider<List<HistoryItemDto>>((ref) async {
  final LocalHistoryIndex index;
  try {
    if (!await ref.watch(hasImportedFilesProvider.future)) return const [];
    index = await ref.watch(localHistoryIndexProvider.future);
  } catch (_) {
    // The server's History shows all the same.
    return const [];
  }
  return [
    for (final item in index.items)
      if (index.series[item.mangaId]?.isFile ?? false) item,
  ];
});

/// History's covers, looked up as its rows draw: one that sync keeps after
/// the list was read (they arrive in the background once a server is
/// disconnected) shows by itself, as in the Library.
final localHistoryCoversProvider = Provider<LocalHistoryCovers?>((ref) {
  ref.watch(localCoverEpochProvider);
  final index = ref.watch(localHistoryIndexProvider).value;
  if (index == null) return null;
  final catalog = ref.watch(localCollectionServicesProvider).value?.catalog;
  return LocalHistoryCovers(index, catalog?.keptCover);
});

class LocalHistoryCovers {
  LocalHistoryCovers(this._index, this._keptCover);

  final LocalHistoryIndex _index;
  final File? Function(String seriesId)? _keptCover;
  final _known = <int, ImageProvider?>{};

  ImageProvider? of(int mangaId) => _known.putIfAbsent(mangaId, () {
    final book = _index.series[mangaId];
    return (book == null ? null : localSeriesCover(book, _keptCover)) ??
        _index.covers[mangaId];
  });
}

/// History as the catalog holds it right now, also while an open reader
/// holds back [localHistoryIndexProvider]'s reload.
Future<LocalHistoryIndex> readLocalHistoryIndex(
  LocalCollectionServices services,
  LocalChapterRegistry registry,
) async {
  final catalog = services.catalog;
  final books = await catalog.list();
  final reads = await catalog.remoteHistory();
  return buildLocalHistoryIndex(
    mergeLocalHistory(books, reads),
    keptCover: catalog.keptCover,
    registry: registry,
  );
}

LocalHistoryIndex buildLocalHistoryIndex(
  List<LocalHistoryEntry> merged, {
  File? Function(String seriesId)? keptCover,
  LocalChapterRegistry? registry,
}) {
  final seen = <String>{};
  final items = <HistoryItemDto>[];
  final entries = <int, LocalHistoryEntry>{};
  final covers = <int, ImageProvider>{};
  final series = <int, LocalSeries>{};
  for (final entry in merged) {
    // Newest first: the first row per series is its latest chapter.
    if (!seen.add(entry.book.id)) continue;
    final mangaId = localLibraryId(entry.book.id);
    series[mangaId] = entry.book;
    final chapterId =
        registry?.register((
          seriesId: entry.book.id,
          chapterId: entry.chapter.id,
          title: entry.chapter.title,
          extension: null,
          manga: null,
          chapter: null,
        )) ??
        localChapterNumber(entry.book.id, entry.chapter.id);
    entries[chapterId] = entry;
    final cover =
        localSeriesCover(entry.book, keptCover) ??
        switch (entry.chapter.cover) {
          final page? => FileImage(page),
          null => null,
        };
    if (cover != null) covers[mangaId] = cover;
    final unread = entry.book.chapters
        .where((chapter) => chapter.lastReadAt == null)
        .length;
    final readAt = entry.chapter.lastReadAt;
    items.add(
      HistoryItemDto.fromJson({
        '__typename': 'ChapterType',
        'chapterNumber': 0,
        'fetchedAt': '0',
        'id': chapterId,
        'user': {
          '__typename': 'ChapterUserType',
          'isBookmarked': entry.chapter.bookmarked,
          'isDownloaded': entry.saved,
          'isRead': false,
          'lastPageRead': entry.chapter.progress,
          'lastReadAt': '${readAt?.millisecondsSinceEpoch ?? 0}',
        },
        'mangaId': mangaId,
        'name': entry.chapter.title,
        'pageCount': entry.chapter.length == 0
            ? entry.pageCount ?? 0
            : entry.chapter.length,
        'realUrl': null,
        'scanlator': null,
        'sourceOrder': 0,
        'uploadDate': '0',
        'url': entry.chapter.id,
        'meta': [
          if (entry.chapter.isBook)
            {
              '__typename': 'ChapterMetaType',
              'key': bookChapterMetaKey,
              'value': 'true',
            },
        ],
        'manga': {
          '__typename': 'MangaType',
          'id': mangaId,
          'title': entry.book.title,
          'thumbnailUrl': null,
          'thumbnailUrlLastFetched': null,
          'author': null,
          'meta': const <Object>[],
          'user': {
            '__typename': 'MangaUserType',
            'inLibrary': entry.book.inLibrary,
            'unreadCount': unread,
          },
        },
      }),
    );
  }
  return LocalHistoryIndex(
    items: items,
    entries: entries,
    covers: covers,
    series: series,
  );
}
