import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide LocalHistoryEntry;

import '../../history/domain/history_item.dart';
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
        switch (entry.chapter.pages.firstOrNull) {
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
        'pageCount': entry.chapter.pages.isEmpty
            ? entry.pageCount ?? 0
            : entry.chapter.pages.length,
        'realUrl': null,
        'scanlator': null,
        'sourceOrder': 0,
        'uploadDate': '0',
        'url': entry.chapter.id,
        'meta': const <Object>[],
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
