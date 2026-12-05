import '../../local_collection/data/local_catalog.dart';
import '../../local_collection/data/local_collection_services.dart';
import '../../offline/data/offline_database.dart';
import 'app_storage.dart';

/// A chapter kept on this device.
typedef StoredChapter = ({String id, int bytes, bool finished});

/// A title with chapters kept on this device.
class StoredTitle {
  const StoredTitle({
    required this.id,
    required this.title,
    required this.chapters,
    this.source,
    this.savedAt,
    this.imported = false,
    this.book,
    this.manga,
  });

  final String id;
  final String title;
  final List<StoredChapter> chapters;

  /// The extension it came from.
  final String? source;

  /// When its newest chapter was saved.
  final DateTime? savedAt;

  /// Imported from Files: nothing can download it again.
  final bool imported;

  /// Set for titles in this device's own library.
  final LocalSeries? book;

  /// Set for titles the Server screens saved here.
  final OfflineManga? manga;

  int get bytes => chapters.fold(0, (sum, chapter) => sum + chapter.bytes);

  Iterable<StoredChapter> get finished =>
      chapters.where((chapter) => chapter.finished);
}

/// Titles saved by this device's own library, with their sizes. Bookmarked
/// chapters never count as finished.
Future<List<StoredTitle>> localStoredTitles(
  LocalCollectionServices services,
) async {
  final books = [
    for (final book in await services.catalog.list())
      if (book.chapters.isNotEmpty) book,
  ];
  if (books.isEmpty) return const [];
  // Both kinds of bookmark: one set before the download isn't on the chapter.
  final marks = {
    for (final book in books)
      book.id: await services.catalog.chapterMarks(book.id),
  };
  String? folder(LocalChapter chapter) =>
      chapter.pages.firstOrNull?.parent.path;
  final stats = await folderStats([
    for (final book in books)
      for (final chapter in book.chapters) ?folder(chapter),
  ]);
  return [
    for (final book in books)
      () {
        DateTime? newest;
        final chapters = [
          for (final chapter in book.chapters)
            () {
              final stat = stats[folder(chapter)];
              final mark = marks[book.id]?[chapter.id];
              final modified = stat?.modified;
              if (modified != null && (newest?.isBefore(modified) ?? true)) {
                newest = modified;
              }
              return (
                id: chapter.id,
                bytes: stat?.bytes ?? 0,
                finished: mark != null && mark.read && !mark.bookmarked,
              );
            }(),
        ];
        return StoredTitle(
          id: 'local:${book.id}',
          title: book.title,
          chapters: chapters,
          source: book.source?.sourceName,
          savedAt: newest,
          imported:
              book.source == null && parseLocalSourceSeriesId(book.id) == null,
          book: book,
        );
      }(),
  ];
}

/// Titles the connected server's screens saved on this device.
Future<List<StoredTitle>> serverStoredTitles(OfflineDatabase db) async {
  final chapters = await db.chaptersInState(OfflineDeviceState.downloaded);
  final byManga = <int, List<OfflineChapter>>{};
  for (final chapter in chapters) {
    (byManga[chapter.mangaId] ??= []).add(chapter);
  }
  final titles = <StoredTitle>[];
  for (final MapEntry(key: id, value: saved) in byManga.entries) {
    final manga = await db.mangaById(id);
    if (manga == null) continue;
    DateTime? newest;
    for (final chapter in saved) {
      final date = chapter.downloadedAt;
      if (date != null && (newest?.isBefore(date) ?? true)) newest = date;
    }
    titles.add(
      StoredTitle(
        id: 'server:$id',
        title: manga.title,
        source: manga.sourceName,
        savedAt: newest,
        manga: manga,
        chapters: [
          for (final chapter in saved)
            (
              id: '${chapter.id}',
              bytes: chapter.bytes,
              finished: chapter.isRead && !chapter.isBookmarked,
            ),
        ],
      ),
    );
  }
  return titles;
}
