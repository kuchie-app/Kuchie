// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../local_collection/data/files/files_beside_server.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../offline/data/background/background_download_controller_shim.dart';
import '../../../../offline/data/offline_download_providers.dart';
import '../../../../offline/data/offline_read_fallback.dart';
import '../../../../offline/data/offline_repository.dart';
import '../../../../offline/data/offline_types.dart';
import '../../../../offline/data/server_reachability.dart';
import '../../../../settings/presentation/koreader_sync/data/graphql/__generated__/koreader_sync.graphql.dart';
import '../../../../settings/presentation/koreader_sync/data/koreader_sync_repository.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter_page/chapter_page_model.dart';
import '../../manga_details/controller/shown_marks.dart';
import '../utils/reader_progress_queue.dart';
import 'recent_chapter_pages.dart';

part 'reader_controller.g.dart';

@riverpod
class Chapter extends _$Chapter {
  // Reject a superseded fetch so it cannot overwrite a newer refresh.
  int _buildId = 0;

  @override
  FutureOr<ChapterDto?> build({required int chapterId}) async {
    final buildId = ++_buildId;
    final db = ref.watch(offlineReadDatabaseProvider);
    // Watch before await so endpoint/header changes rebuild with the new repository.
    final repository = ref.watch(mangaBookRepositoryProvider);
    final queue = ref.read(readerProgressQueuesProvider)[chapterId];
    // An imported file is on this device; no server is asked about it.
    if (repository.onDevice(chapterId) != null) {
      await queue?.idle;
      return repository.getChapter(chapterId: chapterId);
    }
    // Downloaded chapters must open from the catalog when the server is unreachable.
    return chapterMetaWithOfflineFallback(
      fetch: () async {
        // Reopened right after closing: read the page just saved, not the old one.
        await queue?.idle;
        return repository.getChapter(chapterId: chapterId);
      },
      // Only read the native-only DB when offline is available (never on web).
      db: db,
      offlineEnabled: ref.watch(offlineActiveProvider),
      offlineFirst:
          ref.watch(viewOfflineNowProvider) ||
          ref.watch(serverUnreachableProvider),
      chapterId: chapterId,
      // Complete device copies open immediately from the catalog, then refresh in background.
      deviceCopyOnDisk: db == null
          ? null
          : () => chapterCompleteOnDevice(db, chapterId),
      onServerAnswer: (chapter) {
        if (!ref.mounted || buildId != _buildId) return;
        state = AsyncData(chapter);
      },
    );
  }

  /// Shows the bookmark on or off before it is saved.
  void showBookmark(bool isBookmarked) {
    final chapter = state.value;
    if (chapter == null) return;
    state = AsyncData(
      withMarks(chapter, (
        isRead: null,
        lastPageRead: null,
        isBookmarked: isBookmarked,
      )),
    );
  }
}

@riverpod
Future<ChapterPagesDto?> chapterPages(Ref ref, {required int chapterId}) async {
  // Complete on-device downloads use file:// pages; otherwise fall back to the server.
  final offlineDb = canBeServerId(chapterId)
      ? ref.watch(offlineReadDatabaseProvider)
      : null;
  if (offlineDb != null) {
    var local = await ref
        .watch(offlineRepositoryProvider)
        .localChapterPages(chapterId);
    // Otherwise this streams from the server on every read, and fails
    // entirely offline.
    if (local == null &&
        (await offlineDb.chapterById(chapterId))?.deviceState ==
            OfflineDeviceState.downloaded) {
      final startDownloads = ref.read(downloadStarterProvider);
      local = await ref
          .read(backgroundDownloadControllerProvider)
          .withOwnership(
            () => repairDownloadedChapterPages(
              db: offlineDb,
              store: ref.watch(offlinePageStoreProvider),
              paths: ref.watch(offlinePathsProvider),
              chapterId: chapterId,
              onRequeued: () => unawaited(startDownloads()),
            ),
          );
    }
    if (local != null && local.isNotEmpty) {
      return ChapterPagesDto(
        chapter: ChapterPagesChapterDto(id: chapterId, pageCount: local.length),
        pages: [for (final path in local) Uri.file(path).toString()],
      );
    }
  }
  final repository = ref.watch(mangaBookRepositoryProvider);
  Future<ChapterPagesDto?> ask() =>
      repository.getChapterPages(chapterId: chapterId);
  // This device's own chapters are known to its repository.
  if (repository.onDevice(chapterId) != null) return ask();

  final recent = ref.watch(recentChapterPagesProvider);
  final known = recent[chapterId];
  recent.late.remove(chapterId);
  if (known == null) return recent.keep(chapterId, await ask());
  // Asked again behind the pages: the server's links to those not read yet
  // stay good, and another device's place in KOReader is still offered.
  unawaited(() async {
    try {
      final pages = recent.keep(chapterId, await ask());
      if (pages?.syncConflict case final conflict?) {
        recent.late[chapterId] = conflict;
        recent.arrived.value++;
      }
    } catch (_) {
      // What is known still opens.
    }
  }());
  return known;
}

@riverpod
Future<Mutation$PullKoSyncProgress$pullKoSyncProgress?> localKoSyncProgress(
  Ref ref, {
  required int chapterId,
}) async {
  if (ref.watch(viewOfflineNowProvider) ||
      ref.watch(serverUnreachableProvider)) {
    return null;
  }
  final db = ref.watch(offlineReadDatabaseProvider);
  if (db == null || !await chapterCompleteOnDevice(db, chapterId)) return null;
  try {
    final status = await ref.watch(koSyncStatusProvider.future);
    if (!status.isLoggedIn || !ref.mounted) return null;
    final queue = ref
        .read(readerProgressQueuesProvider)
        .putIfAbsent(chapterId, ReaderProgressQueue.new);
    final repository = ref.read(koreaderSyncRepositoryProvider);
    return await queue.pull(
      () async {
        final result = await repository.pullProgress(chapterId);
        if (!ref.mounted) return null;
        final updated = result?.chapter;
        if (result?.syncConflict == null && updated != null) {
          await db.setChapterProgress(
            chapterId,
            lastPageRead: updated.user.lastPageRead,
            isRead: updated.user.isRead,
          );
          await db.clearProgressDirtyIfUnchanged(
            chapterId,
            lastPageRead: updated.user.lastPageRead,
          );
          await db.clearReadStateDirtyIfUnchanged(
            chapterId,
            isRead: updated.user.isRead,
          );
        }
        return result;
      },
      replacesProgress: (result) =>
          result?.chapter != null || result?.syncConflict != null,
    );
  } catch (_) {
    return null;
  }
}
