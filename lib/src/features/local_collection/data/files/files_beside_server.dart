// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';

import '../../../library/domain/category/category_model.dart';
import '../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../../manga_book/domain/chapter/chapter_model.dart';
import '../../../manga_book/domain/chapter_batch/chapter_batch_model.dart';
import '../../../manga_book/domain/chapter_page/chapter_page_model.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../local_library_bridge.dart';
import '../local_manga_book_repository.dart';

/// Whether this device answers for the series or chapter [id]: all of them
/// in Local mode, and the imported files in Server mode, whose numbers no
/// server gives.
bool answeredHere(T Function<T>(ProviderListenable<T>) read, int id) =>
    !canBeServerId(id) || read(localLibraryActiveProvider);

/// Whether series [mangaId] is a file imported on this device, in either mode.
bool isImportedFile(T Function<T>(ProviderListenable<T>) read, int mangaId) =>
    !canBeServerId(mangaId) &&
    (!read(localLibraryActiveProvider) ||
        read(importedFilesProvider).any((file) => file.id == mangaId));

/// Whether the page of series [mangaId] fills from this device. One of Local
/// mode still open when the server comes back doesn't: it stays as it was.
FutureOr<bool> pageFillsHere(Ref ref, int mangaId) {
  if (ref.watch(localLibraryActiveProvider)) return true;
  if (canBeServerId(mangaId)) return false;
  // Known at once when it was opened from the Library.
  if (ref.read(importedFilesProvider).any((file) => file.id == mangaId)) {
    return true;
  }
  return ref
      .watch(mangaBookRepositoryProvider)
      .onDevice(mangaId)!
      .isFile(mangaId);
}

extension AnsweredHere on MangaBookRepository {
  /// What answers for [id] on this device; null when a server does.
  LocalMangaBookRepository? onDevice(int id) => switch (this) {
    final LocalMangaBookRepository local => local,
    final FilesBesideServerRepository both when !canBeServerId(id) =>
      both.files,
    _ => null,
  };
}

/// Server mode's series, with the files imported on this device beside them:
/// calls about a file never reach the server.
class FilesBesideServerRepository extends MangaBookRepository {
  const FilesBesideServerRepository(
    super.client, {
    super.readOfflineDb,
    required this.files,
  });

  final LocalMangaBookRepository files;

  static bool _isFile(int id) => !canBeServerId(id);

  /// Splits [ids] over the two; neither is asked about nothing.
  static ({List<int> here, List<int> there}) _split(Iterable<int> ids) => (
    here: [
      for (final id in ids)
        if (_isFile(id)) id,
    ],
    there: [
      for (final id in ids)
        if (!_isFile(id)) id,
    ],
  );

  @override
  Future<MangaDto?> addMangaToLibrary(int mangaId) => _isFile(mangaId)
      ? files.addMangaToLibrary(mangaId)
      : super.addMangaToLibrary(mangaId);

  @override
  Future<List<int>> addMangasToLibrary(List<int> mangaIds) async {
    final (:here, :there) = _split(mangaIds);
    return [
      if (here.isNotEmpty) ...await files.addMangasToLibrary(here),
      if (there.isNotEmpty) ...await super.addMangasToLibrary(there),
    ];
  }

  @override
  Future<void> removeMangaFromLibrary(int mangaId) => _isFile(mangaId)
      ? files.removeMangaFromLibrary(mangaId)
      : super.removeMangaFromLibrary(mangaId);

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) async {
    final (:here, :there) = _split(batch.ids);
    if (here.isEmpty) return super.modifyBulkChapters(batch);
    await files.modifyBulkChapters(ChapterBatch(ids: here, patch: batch.patch));
    if (there.isEmpty) return;
    await super.modifyBulkChapters(
      ChapterBatch(ids: there, patch: batch.patch),
    );
  }

  @override
  Future<Set<int>> changeBookmarks({
    required int chapterId,
    Set<int> add = const {},
    Set<int> remove = const {},
  }) => _isFile(chapterId)
      ? files.changeBookmarks(chapterId: chapterId, add: add, remove: remove)
      : super.changeBookmarks(chapterId: chapterId, add: add, remove: remove);

  @override
  Future<void> deleteBookmarkPages(List<int> chapterIds) async {
    final (here: _, :there) = _split(chapterIds);
    if (there.isNotEmpty) await super.deleteBookmarkPages(there);
  }

  @override
  Future<void> deleteChapters(List<int> chapterIds) async {
    final (:here, :there) = _split(chapterIds);
    if (here.isNotEmpty) await files.deleteChapters(here);
    if (there.isNotEmpty || here.isEmpty) await super.deleteChapters(there);
  }

  @override
  Future<MangaDto?> getManga({required int mangaId}) => _isFile(mangaId)
      ? files.getManga(mangaId: mangaId)
      : super.getManga(mangaId: mangaId);

  @override
  Future<List<CategoryDto>?> getMangaCategoryList({required int mangaId}) =>
      _isFile(mangaId)
      ? files.getMangaCategoryList(mangaId: mangaId)
      : super.getMangaCategoryList(mangaId: mangaId);

  @override
  Future<void> addMangaToCategory(int mangaId, int categoryId) =>
      _isFile(mangaId)
      ? files.addMangaToCategory(mangaId, categoryId)
      : super.addMangaToCategory(mangaId, categoryId);

  @override
  Future<void> removeMangaFromCategory(int mangaId, int categoryId) =>
      _isFile(mangaId)
      ? files.removeMangaFromCategory(mangaId, categoryId)
      : super.removeMangaFromCategory(mangaId, categoryId);

  @override
  Future<void> updateMangasCategories(
    List<int> mangaIds, {
    List<int> addTo = const [],
    List<int> removeFrom = const [],
    bool clearCategories = false,
  }) async {
    final (:here, :there) = _split(mangaIds);
    if (here.isNotEmpty) {
      await files.updateMangasCategories(
        here,
        addTo: addTo,
        removeFrom: removeFrom,
        clearCategories: clearCategories,
      );
    }
    if (there.isEmpty && here.isNotEmpty) return;
    await super.updateMangasCategories(
      there,
      addTo: addTo,
      removeFrom: removeFrom,
      clearCategories: clearCategories,
    );
  }

  @override
  Future<ChapterDto?> getChapter({required int chapterId}) => _isFile(chapterId)
      ? files.getChapter(chapterId: chapterId)
      : super.getChapter(chapterId: chapterId);

  @override
  Future<ChapterPagesDto?> getChapterPages({required int chapterId}) =>
      _isFile(chapterId)
      ? files.getChapterPages(chapterId: chapterId)
      : super.getChapterPages(chapterId: chapterId);

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) => _isFile(chapterId)
      ? files.putChapter(chapterId: chapterId, patch: patch)
      : super.putChapter(chapterId: chapterId, patch: patch);

  @override
  Future<void> patchMangaMeta({
    required int mangaId,
    required String key,
    required dynamic value,
  }) => _isFile(mangaId)
      ? files.patchMangaMeta(mangaId: mangaId, key: key, value: value)
      : super.patchMangaMeta(mangaId: mangaId, key: key, value: value);

  @override
  Future<void> clearCustomCover({required int mangaId, String? photo}) =>
      _isFile(mangaId)
      ? files.clearCustomCover(mangaId: mangaId, photo: photo)
      : super.clearCustomCover(mangaId: mangaId, photo: photo);

  @override
  Future<void> clearPhotoCover({required int mangaId, String? photo}) =>
      _isFile(mangaId)
      ? files.clearPhotoCover(mangaId: mangaId, photo: photo)
      : super.clearPhotoCover(mangaId: mangaId, photo: photo);

  @override
  Future<void> setCoverFromFile({
    required int mangaId,
    required File image,
    String? previousPhoto,
  }) => _isFile(mangaId)
      ? files.setCoverFromFile(
          mangaId: mangaId,
          image: image,
          previousPhoto: previousPhoto,
        )
      : super.setCoverFromFile(
          mangaId: mangaId,
          image: image,
          previousPhoto: previousPhoto,
        );

  @override
  Future<void> saveMangaMeta({
    required int mangaId,
    required Map<String, String?> values,
  }) => _isFile(mangaId)
      ? files.saveMangaMeta(mangaId: mangaId, values: values)
      : super.saveMangaMeta(mangaId: mangaId, values: values);

  @override
  Future<void> deleteMangaMetaKeys({
    required int mangaId,
    required List<String> keys,
  }) => _isFile(mangaId)
      ? files.deleteMangaMetaKeys(mangaId: mangaId, keys: keys)
      : super.deleteMangaMetaKeys(mangaId: mangaId, keys: keys);

  @override
  Future<void> deleteMangaMeta({required int mangaId, required String key}) =>
      _isFile(mangaId)
      ? files.deleteMangaMeta(mangaId: mangaId, key: key)
      : super.deleteMangaMeta(mangaId: mangaId, key: key);

  @override
  Future<void> deleteMangaMetas({
    required Iterable<int> mangaIds,
    required String key,
  }) async {
    final (:here, :there) = _split(mangaIds);
    if (here.isNotEmpty) await files.deleteMangaMetas(mangaIds: here, key: key);
    if (there.isEmpty && here.isNotEmpty) return;
    await super.deleteMangaMetas(mangaIds: there, key: key);
  }

  @override
  Future<List<ChapterDto>?> getChapterList(int mangaId) => _isFile(mangaId)
      ? files.getChapterList(mangaId)
      : super.getChapterList(mangaId);

  @override
  Future<List<ChapterDto>?> getMangaAndChapterList(int mangaId) =>
      _isFile(mangaId)
      ? files.getMangaAndChapterList(mangaId)
      : super.getMangaAndChapterList(mangaId);

  @override
  Future<List<ChapterDto>?> getStoredChapterList(int mangaId) =>
      _isFile(mangaId)
      ? files.getStoredChapterList(mangaId)
      : super.getStoredChapterList(mangaId);

  @override
  Future<Map<int, List<ChapterDto>>> getKnownChapters(
    List<int> mangaIds,
  ) async {
    final (:here, :there) = _split(mangaIds);
    return {
      if (here.isNotEmpty) ...await files.getKnownChapters(here),
      if (there.isNotEmpty) ...await super.getKnownChapters(there),
    };
  }
}
