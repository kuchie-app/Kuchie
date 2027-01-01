// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/files/local_document.dart';
import '../../local_collection/data/local_catalog.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../local_collection/data/local_manga_book_repository.dart';
import '../domain/book_spot.dart';

/// A book to read, and where it was left.
typedef OpenBook = ({
  String seriesId,
  String chapterId,
  String title,
  LocalDocument document,
  String? place,
  int percent,
  bool read,
});

/// The books kept on this device.
class Books {
  Books(this._ref);

  final Ref _ref;

  Future<LocalCatalog> get _catalog async =>
      (await _ref.read(localCollectionServicesProvider.future)).catalog;

  /// The book numbered [chapterId], or null when that is something else.
  Future<OpenBook?> open(int mangaId, int chapterId) async {
    final index = await _ref.read(localLibraryIndexProvider.future);
    final id = index.series[mangaId]?.id;
    if (id == null) return null;
    final catalog = await _catalog;
    // The list on screen may be older than the last page read.
    final series = await catalog.find(id);
    final chapter = series?.chapters.firstWhereOrNull(
      (chapter) => localChapterNumber(id, chapter.id) == chapterId,
    );
    final document = chapter?.document;
    if (series == null || chapter == null || document == null) return null;
    if (!document.kind.isBook) return null;
    final marks = await catalog.chapterMarks(id);
    final read = marks[chapter.id]?.read ?? false;
    // A finished book starts over.
    final again = read && chapter.progress >= bookProgressEnd;
    return (
      seriesId: id,
      chapterId: chapter.id,
      title: chapter.title.isEmpty ? series.title : chapter.title,
      document: document,
      place: again ? null : await catalog.bookPlace(id, chapter.id),
      percent: again ? 0 : chapter.progress,
      read: read,
    );
  }

  /// Keeps where the book was left. Lists and History show the percent.
  Future<void> save(OpenBook book, BookSpot spot) => _ref
      .read(localFilesRepositoryProvider)
      .saveBookPlace(
        book.seriesId,
        book.chapterId,
        place: spot.place,
        percent: spot.percent,
        finished: spot.finished,
      );

  Future<List<BookBookmark>> bookmarks(OpenBook book) async =>
      (await _catalog).bookBookmarks(book.seriesId, book.chapterId);

  Future<void> addBookmark(OpenBook book, BookBookmark bookmark) async =>
      (await _catalog).addBookBookmark(book.seriesId, book.chapterId, bookmark);

  Future<void> removeBookmark(OpenBook book, String place) async =>
      (await _catalog).removeBookBookmark(book.seriesId, book.chapterId, place);
}

final booksProvider = Provider<Books>(Books.new);
