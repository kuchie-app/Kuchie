// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/launch_url_in_web.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/confirm_bulk_download_dialog.dart';
import '../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../account/data/account_providers.dart';
import '../../../auth/data/auth_credentials_store.dart';
import '../../../local_collection/data/files/files_beside_server.dart';
import '../../../local_collection/data/local_collection_providers.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../offline/data/offline_download_providers.dart';
import '../../../offline/data/offline_repository.dart';
import '../../../offline/data/offline_runtime_storage.dart';
import '../../../offline/presentation/offline_action_confirmations.dart';
import '../../../sync/presentation/save_to_iphone_actions.dart';
import '../../../tracking/domain/track_progress_gate.dart';
import '../../data/downloads/downloads_repository.dart';
import '../../data/manga_book/manga_book_repository.dart';
import '../../domain/chapter/chapter_model.dart';
import '../../domain/chapter_batch/chapter_batch_model.dart';
import '../../domain/downloads/downloads_model.dart';
import '../../presentation/manga_details/controller/manga_details_controller.dart';
import '../../presentation/manga_details/controller/resume_chapter.dart';
import '../../presentation/manga_details/controller/scanlator_propagation.dart';
import '../../presentation/manga_details/controller/series_chapters.dart';

typedef _ReadSnapshot = ({int id, bool isRead, int lastPageRead});

Future<void> markChaptersRead({
  required BuildContext context,
  required WidgetRef ref,
  required List<ChapterDto> chapters,
  required bool isRead,
  required AsyncValueSetter<bool> refresh,
  bool resetPosition = true,
  bool showUndoToast = true,
}) async {
  if (chapters.isEmpty) return;
  final count = chapters.length;
  // Read in any source counts as read, so unread has to be so in all.
  if (!isRead) chapters = chapterVersions(ref, chapters);
  // Local mode: this iPhone's marks.
  if (answeredHere(ref.read, chapters.first.id)) {
    final registry = ref.read(localChapterRegistryProvider);
    final actions = ref.read(localLibraryActionsProvider);
    final toast = ref.read(toastProvider);
    final message = context.l10n.markedAsUnread(count);
    final undoLabel = context.l10n.undo;
    // Read before awaiting: the selection UI may be gone by then.
    final containerRead = ProviderScope.containerOf(
      context,
      listen: false,
    ).read;
    final services = await ref.read(localCollectionServicesProvider.future);
    await markLocalChaptersRead(services, registry, [
      for (final chapter in chapters) chapter.id,
    ], read: isRead);
    actions.changed?.call();
    if (isRead) {
      unawaited(
        trackProgressForSeries(containerRead, [
          for (final c in chapters) c.mangaId,
        ]),
      );
    }
    // More was cleared than the row tapped, so there is a way back.
    if (chapters.length > count && showUndoToast) {
      final read = [
        for (final chapter in chapters)
          if (chapter.user.isRead) chapter.id,
      ];
      toast?.showWithAction(
        message,
        actionLabel: undoLabel,
        onAction: () => unawaited(
          markLocalChaptersRead(
            services,
            registry,
            read,
            read: true,
          ).then((_) => actions.changed?.call()),
        ),
      );
    }
    await refresh(true);
    return;
  }
  // Undo must survive the selection UI (and its ref) clearing, so it runs off
  // the container rather than this ref.
  final container = ProviderScope.containerOf(context, listen: false);
  final containerRead = container.read;
  final expandedByManga = <int, List<int>>{
    for (final mangaId in {for (final c in chapters) c.mangaId})
      mangaId: expandIdsAcrossScanlators(
        ref,
        mangaId: mangaId,
        chapterIds: [
          for (final c in chapters)
            if (c.mangaId == mangaId) c.id,
        ],
      ),
  };
  final idsForWrite = [for (final l in expandedByManga.values) ...l];
  final snapshots = _captureReadSnapshots(
    container,
    expandedByManga: expandedByManga,
    chapters: chapters,
    isRead: isRead,
    resetPosition: resetPosition,
  );
  final toast = ref.read(toastProvider);
  final markedMessage = isRead
      ? context.l10n.markedAsRead(count)
      : context.l10n.markedAsUnread(count);
  final undoLabel = context.l10n.undo;
  final ok = await recordReadState(
    ref,
    chapterIds: idsForWrite,
    isRead: isRead,
    resetPosition: resetPosition,
  );
  if (!ok && context.mounted && !ref.read(offlineActiveProvider)) {
    ref.read(toastProvider)?.showError(context.l10n.errorSomethingWentWrong);
  }
  if (isRead) {
    for (final entry in expandedByManga.entries) {
      for (final id in entry.value) {
        unawaited(maybeDeleteOnManualLocal(containerRead, chapterId: id));
      }
    }
  }
  if (ok && isRead) {
    unawaited(
      trackProgressForSeries(containerRead, [
        for (final c in chapters) c.mangaId,
      ]),
    );
    for (final entry in expandedByManga.entries) {
      for (final id in entry.value) {
        unawaited(
          maybeDeleteOnManualServer(
            containerRead,
            mangaId: entry.key,
            chapterId: id,
          ),
        );
      }
    }
  }
  if (ok && showUndoToast && context.mounted) {
    toast?.showWithAction(
      markedMessage,
      actionLabel: undoLabel,
      onAction: () {
        unawaited(_restoreChapterReadStates(container, snapshots));
        for (final mangaId in expandedByManga.keys) {
          container.invalidate(mangaChapterListProvider(mangaId: mangaId));
        }
      },
    );
  }
  await refresh(true);
}

/// Starts the series [mangaIds] over once the reader agrees: every chapter
/// unread and at its first page. History and bookmarks stay.
Future<void> resetReadingProgress(
  BuildContext context,
  WidgetRef ref,
  Iterable<int> mangaIds, {
  required AsyncValueSetter<bool> refresh,
}) async {
  final agreed = await confirmAction(
    context,
    title: localText(context, 'Reset reading progress?', 'Reset progres baca?'),
    message: localText(
      context,
      'Every chapter becomes unread again. History and bookmarks stay.',
      'Semua chapter jadi belum dibaca lagi. Riwayat dan penanda tetap ada.',
    ),
    action: context.l10n.reset,
    destructive: true,
  );
  if (!agreed || !context.mounted) return;
  final toast = ref.read(toastProvider);
  final done = await AsyncValue.guard(() async {
    final repository = ref
        .read(mangaBookRepositoryProvider)
        .onDevice(mangaIds.first);
    if (repository != null) {
      for (final id in mangaIds) {
        await repository.resetReading(id);
      }
      return refresh(false);
    }
    await markChaptersRead(
      context: context,
      ref: ref,
      chapters: [
        for (final id in mangaIds)
          for (final chapter
              in ref.read(mangaChapterListProvider(mangaId: id)).value ??
                  const <ChapterDto>[])
            if (chapterStarted(chapter)) chapter,
      ],
      isRead: false,
      refresh: refresh,
    );
  });
  done.showToastOnError(toast);
}

/// Capture exact pre-write state so Undo restores it rather than inverting the requested action.
List<_ReadSnapshot> _captureReadSnapshots(
  ProviderContainer container, {
  required Map<int, List<int>> expandedByManga,
  required List<ChapterDto> chapters,
  required bool isRead,
  required bool resetPosition,
}) {
  final byId = <int, ChapterDto>{for (final c in chapters) c.id: c};
  for (final mangaId in expandedByManga.keys) {
    final all = container
        .read(mangaChapterListProvider(mangaId: mangaId))
        .value;
    for (final c in all ?? const <ChapterDto>[]) {
      byId.putIfAbsent(c.id, () => c);
    }
  }
  return [
    for (final id in [for (final l in expandedByManga.values) ...l])
      if (byId[id] case final original?)
        if (original.user.isRead.ifNull() != isRead ||
            (resetPosition && original.user.lastPageRead != 0))
          (
            id: id,
            isRead: original.user.isRead.ifNull(),
            lastPageRead: original.user.lastPageRead,
          ),
  ];
}

/// Restore snapshots locally first, marked dirty for sync, then push to the server.
Future<void> _restoreChapterReadStates(
  ProviderContainer container,
  List<_ReadSnapshot> snapshots,
) async {
  if (snapshots.isEmpty) return;
  final current = container
      .read(authCredentialsStoreProvider.notifier)
      .captureSession();
  if (!current()) return;
  final offline = container.read(offlineActiveProvider);
  final db = offline ? container.read(offlineDatabaseProvider) : null;
  final repository = container.read(mangaBookRepositoryProvider);
  await container.read(offlineRuntimeStorageProvider.notifier).track(() async {
    for (final snapshot in snapshots) {
      if (!current()) return;
      if (db != null) {
        await db.setChapterProgress(
          snapshot.id,
          lastPageRead: snapshot.lastPageRead,
          isRead: snapshot.isRead,
          manual: true,
        );
      }
      if (!current()) return;
      final result = await AsyncValue.guard(
        () => repository.putChapter(
          chapterId: snapshot.id,
          patch: ChapterChange(
            isRead: snapshot.isRead,
            lastPageRead: snapshot.lastPageRead,
          ),
        ),
      );
      if (!current()) return;
      if (db != null && !result.hasError) {
        await db.clearReadStateDirtyIfUnchanged(
          snapshot.id,
          isRead: snapshot.isRead,
        );
        await db.clearProgressDirtyIfUnchanged(
          snapshot.id,
          lastPageRead: snapshot.lastPageRead,
        );
      }
    }
  });
}

List<ChapterDto> previousChapters(
  List<ChapterDto> bulkList,
  ChapterDto anchor,
) => [
  for (final c in bulkList)
    if ((c.mangaId == anchor.mangaId || c.isMerged && anchor.isMerged) &&
        c.index < anchor.index)
      c,
];

Future<void> markPreviousAsRead({
  required BuildContext context,
  required WidgetRef ref,
  required List<ChapterDto> bulkList,
  required ChapterDto anchor,
  required AsyncValueSetter<bool> refresh,
}) => markChaptersRead(
  context: context,
  ref: ref,
  chapters: previousChapters(bulkList, anchor),
  isRead: true,
  refresh: refresh,
);

Future<void> setChaptersBookmark({
  required WidgetRef ref,
  required List<ChapterDto> chapters,
  required bool isBookmarked,
  required AsyncValueSetter<bool> refresh,
}) async {
  if (chapters.isEmpty) return;
  for (final chapter
      in isBookmarked ? chapters : chapterVersions(ref, chapters)) {
    await recordBookmark(
      ref,
      chapterId: chapter.id,
      isBookmarked: isBookmarked,
    );
  }
  await refresh(true);
}

Future<void> toggleChapterBookmark(WidgetRef ref, ChapterDto chapter) async {
  final bookmark = !chapter.user.isBookmarked;
  final chapters = bookmark ? [chapter] : chapterVersions(ref, [chapter]);
  // Local mode: this iPhone's marks.
  if (answeredHere(ref.read, chapter.id)) {
    final registry = ref.read(localChapterRegistryProvider);
    final actions = ref.read(localLibraryActionsProvider);
    final services = await ref.read(localCollectionServicesProvider.future);
    for (final chapter in chapters) {
      await bookmarkLocalChapter(
        services,
        registry,
        chapter.id,
        bookmarked: bookmark,
      );
    }
    actions.changed?.call();
    return;
  }
  for (final chapter in chapters) {
    await recordBookmark(ref, chapterId: chapter.id, isBookmarked: bookmark);
  }
}

Future<void> keepChapterOffline(WidgetRef ref, int chapterId) async {
  // Local mode saves through this iPhone's download queue.
  if (ref.read(localLibraryActiveProvider)) {
    final failed =
        await ref.read(localLibraryActionsProvider).downloadChapters?.call([
          chapterId,
        ]) ??
        1;
    if (failed > 0) throw StateError('The chapter could not be saved.');
    return;
  }
  await saveChapterToDevice(ref, chapterId);
}

Future<void> removeChapterFromDevice(WidgetRef ref, int chapterId) =>
    confirmDeleteChapterFromDevice(ref, chapterId);

/// Whether [chapters] are all imported files: nothing to download, and only
/// this device has them.
bool areImportedFiles(WidgetRef ref, List<ChapterDto> chapters) =>
    chapters.isNotEmpty &&
    {
      for (final chapter in chapters) chapter.mangaId,
    }.every((id) => isImportedFile(ref.read, id));

String deleteChaptersLabel(
  BuildContext context,
  WidgetRef ref,
  List<ChapterDto> chapters,
) => areImportedFiles(ref, chapters)
    ? context.l10n.removeFromDevice
    : context.l10n.deleteFromServer;

Future<void> queueServerDownload({
  required BuildContext context,
  required WidgetRef ref,
  required List<int> chapterIds,
  required AsyncValueSetter<bool> refresh,
}) async {
  if (chapterIds.isEmpty) return;
  if (chapterIds.length > kBulkDownloadConfirmThreshold &&
      !await confirmBulkDownload(
        context,
        what: context.l10n.nChapters(chapterIds.length),
        toDevice:
            ref.read(localLibraryActiveProvider) ||
            !downloadsTargetOf(ref).onServer,
      )) {
    return;
  }
  // Local mode: there is one place to save to, this iPhone.
  if (ref.read(localLibraryActiveProvider)) {
    if (!context.mounted) return;
    final toast = ref.read(toastProvider);
    final failedText = context.l10n.errorSomethingWentWrong;
    final queuedText = context.l10n.queued;
    final failed =
        await ref
            .read(localLibraryActionsProvider)
            .downloadChapters
            ?.call(chapterIds) ??
        chapterIds.length;
    if (failed > 0) {
      toast?.showError(failedText);
    } else {
      toast?.show(queuedText);
    }
    await refresh(false);
    return;
  }
  // On the server, this iPhone or both, as chosen in Sync.
  if (!context.mounted) return;
  await downloadWhereChosen(
    context,
    ref,
    chapterIds,
    onServer: () async {
      final result = await AsyncValue.guard(
        () => ref
            .read(downloadsRepositoryProvider)
            .addChaptersBatchToDownloadQueue(chapterIds),
      );
      if (context.mounted) {
        if (result.hasError) {
          result.showToastOnError(ref.read(toastProvider));
        } else {
          ref.read(toastProvider)?.show(context.l10n.queued);
        }
      }
    },
  );
  await refresh(false);
}

/// Queues missing chapters, cancels queued downloads, and confirms deletion of server copies.
Future<void> runChapterSwipeDownload({
  required BuildContext context,
  required WidgetRef ref,
  required ChapterDto chapter,
  required DownloadDto? queueEntry,
  required AsyncValueSetter<bool> refresh,
}) async {
  if (!canDownloadChapters(ref)) return;
  final toast = ref.read(toastProvider);
  if (queueEntry != null &&
      (queueEntry.state == DownloadState.QUEUED ||
          queueEntry.state == DownloadState.DOWNLOADING)) {
    final result = await AsyncValue.guard(
      () => ref
          .read(downloadsRepositoryProvider)
          .removeChapterFromDownloadQueue(chapter.id),
    );
    if (context.mounted) result.showToastOnError(toast);
  } else if (queueEntry != null) {
    final repo = ref.read(downloadsRepositoryProvider);
    final result = await AsyncValue.guard(() async {
      await repo.removeChapterFromDownloadQueue(chapter.id);
      await repo.addChaptersBatchToDownloadQueue([chapter.id]);
    });
    if (context.mounted) {
      if (result.hasError) {
        result.showToastOnError(toast);
      } else {
        toast?.show(context.l10n.queued);
      }
    }
  } else if (chapter.user.isDownloaded.ifNull()) {
    final deleted = await deleteChaptersFromServerWithConfirm(
      context: context,
      ref: ref,
      chapters: [chapter],
    );
    if (!deleted) return;
  } else {
    await queueServerDownload(
      context: context,
      ref: ref,
      chapterIds: [chapter.id],
      refresh: refresh,
    );
    return;
  }
  await refresh(false);
}

Future<bool> deleteChaptersFromServerWithConfirm({
  required BuildContext context,
  required WidgetRef ref,
  required List<ChapterDto> chapters,
}) async {
  if (chapters.isEmpty) return false;
  final containerRead = ProviderScope.containerOf(context, listen: false).read;
  final current = ref
      .read(authCredentialsStoreProvider.notifier)
      .captureSession();
  final repo = ref.read(offlineActiveProvider)
      ? ref.read(offlineRepositoryProvider)
      : null;
  final deleteIds = <int>[
    for (final entry in {for (final c in chapters) c.mangaId: true}.keys)
      ...expandIdsAcrossScanlators(
        ref,
        mangaId: entry,
        chapterIds: [
          for (final c in chapters)
            if (c.mangaId == entry) c.id,
        ],
      ),
  ];
  final onDevice =
      await repo?.deviceDownloadedCount([for (final c in chapters) c.id]) ?? 0;
  if (!context.mounted || !current()) return false;
  final ok = await confirmAction(
    context,
    title: areImportedFiles(ref, chapters)
        ? context.l10n.removeFromDevice
        : context.l10n.deleteServerDownloads,
    message: [
      context.l10n.deleteChaptersConfirm,
      if (onDevice > 0) context.l10n.offlineBulkDeleteWarning(onDevice),
    ].join('\n\n'),
    action: context.l10n.delete,
    destructive: true,
  );
  if (!ok || !context.mounted || !current()) return false;
  final result = await AsyncValue.guard(
    () => ref.read(mangaBookRepositoryProvider).deleteChapters(deleteIds),
  );
  if (context.mounted) {
    result.showToastOnError(ref.read(toastProvider));
  }
  if (!result.hasError && current()) {
    await cascadeServerDeleteToDevice(containerRead, deleteIds);
  }
  return !result.hasError;
}

void openChapterInBrowser(
  BuildContext context,
  WidgetRef ref,
  ChapterDto chapter,
  String? seriesUrl,
) {
  final url = chapter.realUrl ?? seriesUrl;
  if (url == null) return;
  launchUrlInWeb(context, url, ref.read(toastProvider));
}

bool chapterHasBrowserTarget(ChapterDto chapter, String? seriesUrl) =>
    chapter.realUrl != null || seriesUrl != null;

bool canDownloadChapters(WidgetRef ref) =>
    // Local mode saves on this iPhone; no server account to ask.
    ref.read(localLibraryActiveProvider) ||
    ref
        .read(settledAccountAccessProvider)
        .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
