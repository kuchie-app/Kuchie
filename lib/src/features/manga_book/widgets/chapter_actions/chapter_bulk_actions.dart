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
import '../../../auth/data/auth_credentials_store.dart';
import '../../../local_collection/data/files/files_beside_server.dart';
import '../../../local_collection/data/local_collection_providers.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../offline/data/offline_download_providers.dart';
import '../../../offline/data/offline_repository.dart';
import '../../../offline/data/offline_runtime_storage.dart';
import '../../../offline/presentation/offline_action_confirmations.dart';
import '../../../sync/data/sync_state_store.dart';
import '../../../sync/presentation/save_to_iphone_actions.dart';
import '../../../tracking/domain/track_progress_gate.dart';
import '../../data/downloads/downloads_repository.dart';
import '../../data/manga_book/manga_book_repository.dart';
import '../../domain/chapter/chapter_bookmarks.dart';
import '../../domain/chapter/chapter_model.dart';
import '../../domain/chapter_batch/chapter_batch_model.dart';
import '../../domain/downloads/downloads_model.dart';
import '../../presentation/downloads/controller/downloads_controller.dart';
import '../../presentation/manga_details/controller/manga_details_controller.dart';
import '../../presentation/manga_details/controller/resume_chapter.dart';
import '../../presentation/manga_details/controller/scanlator_propagation.dart';
import '../../presentation/manga_details/controller/series_chapters.dart';
import '../../presentation/manga_details/controller/shown_marks.dart';
import '../../presentation/reader/bookmarks/bookmark_thumbnails.dart';
import '../../presentation/reader/controller/reader_controller.dart';

/// Chapters that change together, by series.
typedef _Chosen = Map<int, List<int>>;

/// The chapters of [chosen] as their lists show them now, by id; [rows] are
/// those the action was asked for.
Map<int, ChapterDto> _rowsNow(
  ProviderContainer container,
  _Chosen chosen,
  List<ChapterDto> rows,
) {
  final wanted = {for (final ids in chosen.values) ...ids};
  return {
    for (final row in rows)
      if (wanted.contains(row.id)) row.id: row,
    // A combined row also shows what was read in its other sources; the
    // source's own list has the chapter as it is stored.
    for (final mangaId in chosen.keys)
      if (container.read(mangaChapterListProvider(mangaId: mangaId).exists))
        for (final row
            in container
                    .read(mangaChapterListProvider(mangaId: mangaId))
                    .value ??
                const <ChapterDto>[])
          if (wanted.contains(row.id)) row.id: row,
  };
}

/// Shows [marks] on every list at once and then saves them with [save], so
/// hundreds of chapters change with the tap and nobody waits for the device
/// or the server. What was not saved goes back to how it was, with a notice.
/// Completes with whether it was saved.
Future<bool> _showThenSave(
  ProviderContainer container, {
  required _Chosen chosen,
  required Map<int, ChapterMarks> before,
  required Map<int, ChapterMarks> marks,
  required String failedText,
  required Future<bool> Function() save,
}) async {
  final shown = container.read(shownMarksProvider.notifier);
  final toast = container.read(toastProvider);
  final change = shown.show(chosen.keys, marks);
  var saved = false;
  try {
    saved = await save();
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stack),
    );
  }
  if (saved) {
    shown.saved(change);
    _refreshSeries(container, chosen.keys);
  } else {
    shown.takeBack(change, chosen.keys, before);
    toast?.showError(failedText);
  }
  return saved;
}

/// The server's own unread count of the series already open: the Library
/// compares itself with it once the page closes. This iPhone's library
/// reloads by itself.
void _refreshSeries(ProviderContainer container, Iterable<int> mangaIds) {
  for (final id in mangaIds) {
    if (answeredHere(container.read, id)) continue;
    final series = mangaWithIdProvider(mangaId: id);
    if (container.read(series.exists)) container.invalidate(series);
  }
}

_Chosen _bySeries(List<ChapterDto> chapters) {
  final chosen = <int, List<int>>{};
  for (final chapter in chapters) {
    (chosen[chapter.mangaId] ??= []).add(chapter.id);
  }
  return chosen;
}

/// Marks [chapters] read or unread. The change shows at once; [onShown] then
/// closes the selection, and [refresh] reads the lists again once it is saved.
Future<void> markChaptersRead({
  required BuildContext context,
  required WidgetRef ref,
  required List<ChapterDto> chapters,
  required bool isRead,
  required AsyncValueSetter<bool> refresh,
  VoidCallback? onShown,
  bool resetPosition = true,
  bool showUndoToast = true,
}) async {
  if (chapters.isEmpty) return;
  final count = chapters.length;
  // Read in any source counts as read, so unread has to be so in all.
  if (!isRead) chapters = chapterVersions(ref, chapters);
  // The selection bar closes with the tap, so nothing below uses its ref or
  // context after the first await.
  final container = ProviderScope.containerOf(context, listen: false);
  final toast = ref.read(toastProvider);
  final failedText = context.l10n.errorSomethingWentWrong;
  final undoLabel = context.l10n.undo;
  final message = isRead
      ? context.l10n.markedAsRead(count)
      : context.l10n.markedAsUnread(count);
  // Local mode: this iPhone's marks.
  final here = answeredHere(ref.read, chapters.first.id);
  var chosen = _bySeries(chapters);
  if (!here) {
    chosen = {
      for (final MapEntry(key: mangaId, value: ids) in chosen.entries)
        mangaId: expandIdsAcrossScanlators(
          ref,
          mangaId: mangaId,
          chapterIds: ids,
        ),
    };
  }
  final ids = [for (final ids in chosen.values) ...ids];
  final rows = _rowsNow(container, chosen, chapters);
  final before = {for (final row in rows.values) row.id: marksOf(row)};
  // This iPhone keeps the place in a chapter when only its mark changes.
  final resets = resetPosition && !here;
  final ChapterMarks mark = (
    isRead: isRead,
    lastPageRead: resets ? 0 : null,
    bookmarks: null,
  );
  final Future<bool> Function() save;
  if (here) {
    final registry = ref.read(localChapterRegistryProvider);
    final actions = ref.read(localLibraryActionsProvider);
    save = () async {
      final services = await container.read(
        localCollectionServicesProvider.future,
      );
      await markLocalChaptersRead(services, registry, ids, read: isRead);
      actions.changed?.call();
      return true;
    };
  } else {
    save = () => recordReadState(
      ref,
      chapterIds: ids,
      isRead: isRead,
      resetPosition: resetPosition,
    );
  }
  // Without the server the change waits on this device for the next sync.
  final keepsUnsent = !here && ref.read(offlineActiveProvider);
  var sent = false;
  final saving = _showThenSave(
    container,
    chosen: chosen,
    before: before,
    marks: {for (final id in ids) id: mark},
    failedText: failedText,
    save: () async {
      sent = await save();
      return sent || keepsUnsent;
    },
  );
  onShown?.call();
  // Read on this iPhone more was cleared than the row tapped, so there is a
  // way back; on the server there always is.
  if (showUndoToast && (!here || !isRead && chapters.length > count)) {
    final changed = {
      for (final MapEntry(key: id, value: marks) in before.entries)
        if (marks.isRead != isRead || resets && marks.lastPageRead != 0)
          id: marks,
    };
    toast?.showWithAction(
      message,
      actionLabel: undoLabel,
      onAction: () => unawaited(
        _undoRead(
          container,
          chosen: chosen,
          before: changed,
          failedText: failedText,
          after: saving,
          here: here,
          refresh: refresh,
        ),
      ),
    );
  }
  final saved = await saving;
  if (isRead && !here) {
    unawaited(_deleteAfterMarkedRead(container, chosen, onServer: sent));
  }
  if (isRead && saved && (here || sent)) {
    unawaited(trackProgressForSeries(container.read, chosen.keys));
  }
  await refresh(true);
}

/// Copies that go once their chapter is marked read, one series at a time.
Future<void> _deleteAfterMarkedRead(
  ProviderContainer container,
  _Chosen chosen, {
  required bool onServer,
}) async {
  for (final MapEntry(key: mangaId, value: ids) in chosen.entries) {
    await maybeDeleteOnManualLocal(
      container.read,
      mangaId: mangaId,
      chapterIds: ids,
    );
    if (!onServer) continue;
    await maybeDeleteOnManualServer(
      container.read,
      mangaId: mangaId,
      chapterIds: ids,
    );
  }
}

/// Puts chapters back as [before] had them, which shows at once; saved only
/// [after] the change it undoes, so the two can't cross.
Future<void> _undoRead(
  ProviderContainer container, {
  required _Chosen chosen,
  required Map<int, ChapterMarks> before,
  required String failedText,
  required Future<bool> after,
  required bool here,
  required AsyncValueSetter<bool> refresh,
}) async {
  if (before.isEmpty) return;
  final undone = <int, List<int>>{
    for (final MapEntry(key: mangaId, value: ids) in chosen.entries)
      mangaId: [
        for (final id in ids)
          if (before.containsKey(id)) id,
      ],
  };
  final now = {
    for (final row in _rowsNow(container, undone, const []).values)
      row.id: marksOf(row),
  };
  await _showThenSave(
    container,
    chosen: undone,
    before: now,
    marks: {
      for (final MapEntry(key: id, value: marks) in before.entries)
        id: (
          isRead: marks.isRead,
          lastPageRead: here ? null : marks.lastPageRead,
          bookmarks: null,
        ),
    },
    failedText: failedText,
    save: () async {
      // Not saved: the chapters are already as they were.
      if (!await after) return true;
      if (here) {
        final services = await container.read(
          localCollectionServicesProvider.future,
        );
        final registry = container.read(localChapterRegistryProvider);
        for (final read in const [true, false]) {
          await markLocalChaptersRead(services, registry, [
            for (final MapEntry(key: id, value: marks) in before.entries)
              if (marks.isRead == read) id,
          ], read: read);
        }
        container.read(localLibraryActionsProvider).changed?.call();
        return true;
      }
      return _restoreChapterReadStates(container, before);
    },
  );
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

/// Restores [before] locally first, marked dirty for sync, then pushes it to
/// the server: chapters that go back to the same place in one request.
Future<bool> _restoreChapterReadStates(
  ProviderContainer container,
  Map<int, ChapterMarks> before,
) async {
  final current = container
      .read(authCredentialsStoreProvider.notifier)
      .captureSession();
  if (!current()) return false;
  final offline = container.read(offlineActiveProvider);
  final db = offline ? container.read(offlineDatabaseProvider) : null;
  final repository = container.read(mangaBookRepositoryProvider);
  final groups = <(bool, int), List<int>>{};
  for (final MapEntry(key: id, value: marks) in before.entries) {
    (groups[(marks.isRead ?? false, marks.lastPageRead ?? 0)] ??= []).add(id);
  }
  return container.read(offlineRuntimeStorageProvider.notifier).track(() async {
    await db?.transaction(() async {
      for (final MapEntry(key: (isRead, page), value: ids) in groups.entries) {
        for (final id in ids) {
          await db.setChapterProgress(
            id,
            lastPageRead: page,
            isRead: isRead,
            manual: true,
          );
        }
      }
    });
    var sent = true;
    for (final MapEntry(key: (isRead, page), value: ids) in groups.entries) {
      if (!current()) return false;
      final result = await AsyncValue.guard(
        () => repository.modifyBulkChapters(
          ChapterBatch(
            ids: ids,
            patch: ChapterChange(isRead: isRead, lastPageRead: page),
          ),
        ),
      );
      if (!current()) return false;
      if (result.hasError) {
        sent = false;
        continue;
      }
      await db?.transaction(() async {
        for (final id in ids) {
          await db.clearReadStateDirtyIfUnchanged(id, isRead: isRead);
          await db.clearProgressDirtyIfUnchanged(id, lastPageRead: page);
        }
      });
    }
    return sent || db != null;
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
  VoidCallback? onShown,
}) => markChaptersRead(
  context: context,
  ref: ref,
  chapters: previousChapters(bulkList, anchor),
  isRead: true,
  refresh: refresh,
  onShown: onShown,
);

/// Bookmarks [chapters] or takes their bookmarks off, shown at once as
/// [markChaptersRead] does.
Future<void> setChaptersBookmark({
  required WidgetRef ref,
  required List<ChapterDto> chapters,
  required bool isBookmarked,
  required AsyncValueSetter<bool> refresh,
  VoidCallback? onShown,
}) async {
  if (chapters.isEmpty) return;
  // A combined list shows a bookmark any source's version has.
  if (!isBookmarked) {
    chapters = chapterVersions(ref, chapters);
    if (!await bookmarkedPagesMayGo(ref, chapters)) return;
  }
  final saving = _bookmark(ref, chapters, isBookmarked);
  onShown?.call();
  await saving;
  await refresh(true);
}

Future<void> toggleChapterBookmark(WidgetRef ref, ChapterDto chapter) async {
  final bookmarked = chapter.user.isBookmarked;
  final chapters = bookmarked ? chapterVersions(ref, [chapter]) : [chapter];
  if (bookmarked && !await bookmarkedPagesMayGo(ref, chapters)) return;
  await _bookmark(ref, chapters, !bookmarked);
}

/// Whether the bookmarks of [chapters] may go. Only asked where pages were
/// bookmarked one by one: nothing brings those back.
FutureOr<bool> bookmarkedPagesMayGo(WidgetRef ref, List<ChapterDto> chapters) {
  final context = ref.context;
  Future<bool> ask(int pages) => confirmAction(
    context,
    title: localText(context, 'Remove bookmarks?', 'Hapus penanda?'),
    message: pages == 1
        ? localText(
            context,
            '1 bookmarked page goes too.',
            '1 halaman yang ditandai ikut terhapus.',
          )
        : localText(
            context,
            '$pages bookmarked pages go too.',
            '$pages halaman yang ditandai ikut terhapus.',
          ),
    action: context.l10n.remove,
    destructive: true,
  );
  if (!answeredHere(ref.read, chapters.first.id)) {
    final pages = chapters.fold(0, (sum, c) => sum + c.bookmarkedPages.length);
    return pages == 0 ? true : ask(pages);
  }
  // Rows of Updates and History only know whether there is a bookmark.
  final registry = ref.read(localChapterRegistryProvider);
  final bySeries = <String, Set<String>>{};
  for (final chapter in chapters) {
    final here = registry[chapter.id];
    if (here != null) (bySeries[here.seriesId] ??= {}).add(here.chapterId);
  }
  return () async {
    final services = await ref.read(localCollectionServicesProvider.future);
    var pages = 0;
    for (final MapEntry(key: series, value: ids) in bySeries.entries) {
      final marked = await services.catalog.bookmarkPages(series);
      for (final id in ids) {
        pages += bookmarkPagesOf(
          marked[id],
        ).where((page) => page != wholeChapter).length;
      }
    }
    return pages == 0 || context.mounted && await ask(pages);
  }();
}

/// Bookmarks the pages [add] of [chapter] and takes the bookmarks of
/// [remove] off, shown at once in the reader and every list.
Future<void> changeChapterBookmarks(
  WidgetRef ref,
  ChapterDto chapter, {
  Set<int> add = const {},
  Set<int> remove = const {},
}) {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final before = chapter.bookmarks;
  final now = {...before.difference(remove), ...add};
  final open = chapterProvider(chapterId: chapter.id);
  // On what it has by then: pages can be marked faster than they are saved.
  void show({required Set<int> add, required Set<int> remove}) {
    if (!container.read(open.exists)) return;
    final shown = container.read(open).value?.bookmarks;
    if (shown == null) return;
    container.read(open.notifier).showBookmarks({
      ...shown.difference(remove),
      ...add,
    });
  }

  show(add: add, remove: remove);
  final thumbnails = ref.read(bookmarkThumbnailsProvider);
  final gone = [
    for (final page in before.difference(now))
      if (page != wholeChapter)
        BookmarkThumbnails.nameOf(ref, chapter.id, page),
  ];
  void dropThumbnails() {
    if (gone.isNotEmpty) thumbnails.drop(gone).ignore();
  }

  final Future<bool> Function() save;
  if (answeredHere(ref.read, chapter.id)) {
    final repository = ref.read(mangaBookRepositoryProvider);
    save = () async {
      await repository.changeBookmarks(
        chapterId: chapter.id,
        add: add,
        remove: remove,
      );
      return true;
    };
  } else {
    // Without the server the change waits on this device for the next sync.
    final keepsUnsent = ref.read(offlineActiveProvider);
    final sent = recordBookmarkPages(
      ref,
      chapterId: chapter.id,
      before: before,
      now: now,
    );
    save = () async => await sent || keepsUnsent;
  }
  return _showThenSave(
    container,
    chosen: _bySeries([chapter]),
    before: {
      chapter.id: (isRead: null, lastPageRead: null, bookmarks: before),
    },
    marks: {chapter.id: (isRead: null, lastPageRead: null, bookmarks: now)},
    failedText: ref.context.l10n.errorSomethingWentWrong,
    save: save,
  ).then((saved) {
    if (saved) return dropThumbnails();
    show(add: before.difference(now), remove: now.difference(before));
  });
}

Future<void> _bookmark(
  WidgetRef ref,
  List<ChapterDto> chapters,
  bool isBookmarked,
) {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final chosen = _bySeries(chapters);
  final ids = [for (final chapter in chapters) chapter.id];
  final dropThumbnails = isBookmarked ? null : dropBookmarkThumbnails(ref, ids);
  final Future<bool> Function() save;
  // Local mode: this iPhone's marks.
  if (answeredHere(ref.read, chapters.first.id)) {
    final registry = ref.read(localChapterRegistryProvider);
    final actions = ref.read(localLibraryActionsProvider);
    save = () async {
      final services = await container.read(
        localCollectionServicesProvider.future,
      );
      await bookmarkLocalChapters(
        services,
        registry,
        ids,
        bookmarked: isBookmarked,
      );
      actions.changed?.call();
      return true;
    };
  } else {
    // Without the server the change waits on this device for the next sync.
    final keepsUnsent = ref.read(offlineActiveProvider);
    save = () async =>
        await recordBookmarks(
          ref,
          chapterIds: ids,
          isBookmarked: isBookmarked,
          withPages: [
            for (final chapter in chapters)
              if (chapter.hasBookmarkPages &&
                  isBookmarked != chapter.user.isBookmarked)
                chapter.id,
          ],
        ) ||
        keepsUnsent;
  }
  return _showThenSave(
    container,
    chosen: chosen,
    before: {
      for (final row in _rowsNow(container, chosen, chapters).values)
        row.id: marksOf(row),
    },
    marks: {
      for (final chapter in chapters)
        chapter.id: (
          isRead: null,
          lastPageRead: null,
          bookmarks: !isBookmarked
              ? const {}
              : chapter.user.isBookmarked
              ? chapter.bookmarks
              : const {wholeChapter},
        ),
    },
    failedText: ref.context.l10n.errorSomethingWentWrong,
    save: save,
  ).then((saved) {
    if (saved) dropThumbnails?.call();
  });
}

/// Drops the small pictures of the pages bookmarked in [chapterIds].
VoidCallback dropBookmarkThumbnails(WidgetRef ref, List<int> chapterIds) {
  final thumbnails = ref.read(bookmarkThumbnailsProvider);
  final chapters = {
    for (final id in chapterIds) BookmarkThumbnails.chapterOf(ref, id),
  };
  return () => unawaited(thumbnails.dropChapters(chapters));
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

/// Whether deleting [chapters] touches this device alone: it holds the
/// files in Local mode, and imported ones always.
bool _savedHereOnly(WidgetRef ref, List<ChapterDto> chapters) =>
    ref.read(localLibraryActiveProvider) || areImportedFiles(ref, chapters);

String deleteChaptersLabel(
  BuildContext context,
  WidgetRef ref,
  List<ChapterDto> chapters,
) => _savedHereOnly(ref, chapters)
    ? context.l10n.removeFromDevice
    : context.l10n.deleteFromServer;

Future<void> queueServerDownload({
  required BuildContext context,
  required WidgetRef ref,
  required List<int> chapterIds,
  required AsyncValueSetter<bool> refresh,
  VoidCallback? onShown,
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
  if (!context.mounted) return;
  // The rows wait with the queue's clock from here on, and the selection bar
  // closes: nothing below may need its context or ref.
  final container = ProviderScope.containerOf(context, listen: false);
  final toast = ref.read(toastProvider);
  final failedText = context.l10n.errorSomethingWentWrong;
  final queuedText = context.l10n.queued;
  final local = ref.read(localLibraryActiveProvider);
  final queueing = container.read(chaptersQueueingProvider.notifier)
    ..start(
      chapterIds,
      // Local mode: there is one place to save to, this iPhone.
      local ? DownloadsTarget.iphone : downloadsTargetOf(ref),
    );
  var onServer = false;
  final Future<void> sending;
  if (local) {
    final download = ref.read(localLibraryActionsProvider).downloadChapters;
    sending = () async {
      final failed = await download?.call(chapterIds) ?? chapterIds.length;
      if (failed > 0) {
        toast?.showError(failedText);
      } else {
        toast?.show(queuedText);
      }
    }();
  } else {
    // On the server, this iPhone or both, as chosen in Sync.
    final downloads = ref.read(downloadsRepositoryProvider);
    sending = downloadWhereChosen(
      context,
      ref,
      chapterIds,
      onServer: () async {
        final result = await AsyncValue.guard(
          () => downloads.addChaptersBatchToDownloadQueue(chapterIds),
        );
        if (result.hasError) {
          result.showToastOnError(toast);
          // Nothing waits there; a copy for this iPhone still might.
          queueing.finish(chapterIds);
        } else {
          onServer = true;
          toast?.show(queuedText);
        }
      },
    );
  }
  onShown?.call();
  try {
    await sending;
    if (onServer) unawaited(_untilListed(container, chapterIds));
  } finally {
    // This device's queue lists them by now. Not after the reload below: that
    // starts over as chapters finish, and saved rows looked busy meanwhile.
    if (!onServer) queueing.finish(chapterIds);
  }
  await refresh(false);
}

/// Lets go of each chapter's clock once the server's queue lists it. The
/// queue's feed may be cut off, or skip a chapter the server has already, so
/// none is held for more than ten seconds.
Future<void> _untilListed(ProviderContainer container, List<int> ids) async {
  final queueing = container.read(chaptersQueueingProvider.notifier);
  final waiting = ids.toSet();
  final listed = Completer<void>();
  final queue = container.listen(downloadsMapProvider, (_, queue) {
    final found = waiting.where(queue.containsKey).toList();
    if (found.isEmpty) return;
    waiting.removeAll(found);
    queueing.finish(found);
    if (waiting.isEmpty && !listed.isCompleted) listed.complete();
  }, fireImmediately: true);
  await listed.future.timeout(const Duration(seconds: 10), onTimeout: () {});
  queue.close();
  queueing.finish(waiting);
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
    title: _savedHereOnly(ref, chapters)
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

/// Whether chapters may be saved.
final canDownloadChaptersProvider = Provider<bool>(
  (ref) => ref
      .watch(modeAccessProvider)
      .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS),
);

bool canDownloadChapters(WidgetRef ref) =>
    ref.read(canDownloadChaptersProvider);
