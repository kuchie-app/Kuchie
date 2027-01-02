// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../graphql/__generated__/schema.graphql.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../widgets/custom_circular_progress_indicator.dart';
import '../../../widgets/popup_widgets/confirm_action.dart';
import '../../account/data/account_providers.dart';
import '../../auth/data/auth_credentials_store.dart';
import '../../local_collection/data/files/files_beside_server.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_download_queue.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../offline/data/offline_download_providers.dart';
import '../../sync/data/sync_state_store.dart';
import '../../sync/presentation/save_to_iphone_actions.dart';
import '../data/downloads/downloads_repository.dart';
import '../data/manga_book/manga_book_repository.dart';
import '../domain/chapter/chapter_model.dart';
import '../domain/downloads/downloads_model.dart';
import '../presentation/downloads/controller/downloads_controller.dart';
import '../presentation/manga_details/controller/scanlator_propagation.dart';
import '../presentation/manga_details/controller/shown_marks.dart';

class DownloadStatusIcon extends HookConsumerWidget {
  const DownloadStatusIcon({
    super.key,
    required this.updateData,
    required this.chapter,
    required this.mangaId,
    required this.isDownloaded,
  });
  final AsyncCallback updateData;
  final ChapterDto chapter;
  final int mangaId;
  final bool isDownloaded;

  Future<void> newUpdatePair(
    WidgetRef ref,
    ValueSetter<bool> setIsLoading,
  ) async {
    if (!ref.context.mounted) return;
    final current = ref
        .read(authCredentialsStoreProvider.notifier)
        .captureSession();
    if (!current()) return;
    try {
      setIsLoading(true);
      await updateData();
    } catch (_) {
    } finally {
      if (ref.context.mounted && current()) setIsLoading(false);
    }
  }

  Future<bool> toggleChapterToQueue(
    Toast? toast,
    WidgetRef ref, {
    bool isAdd = false,
    bool isRemove = false,
    bool isError = false,
  }) async {
    try {
      final current = ref
          .read(authCredentialsStoreProvider.notifier)
          .captureSession();
      final result = await AsyncValue.guard(() async {
        final repo = ref.read(downloadsRepositoryProvider);
        if (isRemove || isError) {
          await repo.removeChapterFromDownloadQueue(chapter.id);
          if (!current()) return;
        }
        if (isAdd && downloadsTargetOf(ref).onIphone) {
          // This iPhone or Both, as chosen in Sync.
          if (ref.context.mounted) {
            await saveChaptersToIphone(ref.context, ref, [chapter]);
          }
          if (!downloadsTargetOf(ref).onServer) return;
        }
        if (isAdd || isError) {
          await repo.addChaptersBatchToDownloadQueue([chapter.id]);
          if (!ref.context.mounted || !current()) return;
          await updateData();
        }
      });
      result.showToastOnError(toast);
      return !result.hasError;
    } catch (e) {
      return false;
    }
  }

  /// A queued chapter in Local mode: a clock while it waits, a ring that
  /// fills as pages arrive, retry after a failure, resume while paused.
  /// Tapping the clock or ring cancels.
  Widget _localQueued(BuildContext context, WidgetRef ref, LocalDownload item) {
    Future<LocalDownloadQueue> queue() async =>
        (await ref.read(localCollectionServicesProvider.future)).downloads;
    final request = item.request;
    final color = context.iconColor;
    return switch (item.state) {
      LocalDownloadState.failed => IconButton(
        tooltip: context.l10n.retry,
        onPressed: () async =>
            (await queue()).resume(request.seriesId, request.chapterId),
        icon: const Icon(FluentIcons.replay_24_regular),
      ),
      LocalDownloadState.paused => IconButton(
        tooltip: context.l10n.resume,
        onPressed: () async =>
            (await queue()).resume(request.seriesId, request.chapterId),
        icon: Icon(FluentIcons.pause_circle_24_regular, color: color),
      ),
      // Waiting for a free slot, told apart from one already downloading,
      // as Server mode's queue does.
      LocalDownloadState.queued => IconButton(
        tooltip: context.l10n.cancel,
        onPressed: () async =>
            (await queue()).remove(request.seriesId, request.chapterId),
        icon: Icon(FluentIcons.clock_24_regular, color: color),
      ),
      _ => IconButton(
        tooltip: context.l10n.cancel,
        onPressed: () async =>
            (await queue()).remove(request.seriesId, request.chapterId),
        icon: MiniCircularProgressIndicator(
          // Spins until the page count is known, then fills.
          value: item.pageCount > 0 && item.done > 0
              ? item.done / item.pageCount
              : null,
          color: color,
        ),
      ),
    };
  }

  /// Sent with others for download, before the queue lists it.
  Widget _waiting(BuildContext context) => IconButton(
    onPressed: null,
    icon: Icon(
      FluentIcons.clock_24_regular,
      color: context.iconColor,
      semanticLabel: context.l10n.queued,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sentTo = ref.watch(
      chaptersQueueingProvider.select((queueing) => queueing[chapter.id]),
    );
    // Local mode: this iPhone's queue, then saved or not.
    if (answeredHere(ref.watch, chapter.id)) {
      final local = ref.read(localChapterRegistryProvider)[chapter.id];
      final queued = local == null
          ? null
          : ref.watch(
              localDownloadQueueProvider.select(
                (queue) => queue[(local.seriesId, local.chapterId)],
              ),
            );
      if (queued != null && !isDownloaded) {
        return _localQueued(context, ref, queued);
      }
      if (sentTo != null && !isDownloaded) return _waiting(context);
      return isDownloaded
          ? IconButton(
              onPressed: null,
              icon: Icon(
                FluentIcons.checkmark_circle_24_filled,
                color: context.iconColor,
                semanticLabel: context.l10n.downloaded,
              ),
            )
          : IconButton(
              tooltip: context.l10n.download,
              onPressed: () async {
                final toast = ref.read(toastProvider);
                final queued = context.l10n.queued;
                final failedText = context.l10n.errorSomethingWentWrong;
                final download = ref
                    .read(localLibraryActionsProvider)
                    .downloadChapters;
                final queueing = ref.read(chaptersQueueingProvider.notifier)
                  ..start([chapter.id], DownloadsTarget.iphone);
                final int failed;
                try {
                  failed = await download?.call([chapter.id]) ?? 1;
                } finally {
                  queueing.finish([chapter.id]);
                }
                if (failed > 0) {
                  toast?.showError(failedText);
                } else {
                  toast?.show(queued);
                }
                await updateData();
              },
              icon: Icon(
                FluentIcons.arrow_circle_down_24_regular,
                color: context.iconColor,
              ),
            );
    }
    final canDownload = ref
        .watch(settledAccountAccessProvider)
        .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    final isLoading = useState(false);
    final isEnqueuing = useState(false);

    final toast = ref.watch(toastProvider);
    final downloadUpdate = ref.watch(downloadsFromIdProvider(chapter.id));
    ref.listen(downloadUpdatesProvider, (_, next) {
      final finished =
          next.value?.updates.any(
            (update) =>
                update.type == DownloadUpdateType.FINISHED &&
                update.download.chapter.id == chapter.id,
          ) ??
          false;
      if (!finished) return;
      final current = ref
          .read(authCredentialsStoreProvider.notifier)
          .captureSession();
      Future.microtask(() async {
        if (!ref.context.mounted || !current()) return;
        await newUpdatePair(ref, (value) => isLoading.value = value);
      });
    });
    useEffect(() {
      if (downloadUpdate != null) {
        Future.microtask(() {
          if (context.mounted) isEnqueuing.value = false;
        });
      }
      return;
    }, [downloadUpdate != null]);

    if (isLoading.value) {
      final box = resolveIconButtonBox(context);
      return SizedBox(
        width: box.width,
        height: box.height,
        child: Center(
          child: MiniCircularProgressIndicator(color: context.iconColor),
        ),
      );
    } else {
      if (downloadUpdate != null) {
        if (downloadUpdate.state == DownloadState.ERROR) {
          return IconButton(
            tooltip: canDownload ? null : context.l10n.accountPermissionDenied,
            onPressed: !canDownload
                ? null
                : () => toggleChapterToQueue(toast, ref, isError: true),
            icon: Icon(
              FluentIcons.replay_24_regular,
              semanticLabel: context.l10n.retry,
            ),
          );
        } else if (downloadUpdate.state == DownloadState.QUEUED) {
          // Use a determinate ring for queued chapters to avoid per-frame animation on every visible row.
          return IconButton(
            tooltip: canDownload ? null : context.l10n.accountPermissionDenied,
            onPressed: !canDownload
                ? null
                : () => toggleChapterToQueue(toast, ref, isRemove: true),
            icon: Semantics(
              label: context.l10n.cancel,
              child: downloadUpdate.progress > 0
                  ? MiniCircularProgressIndicator(
                      value: downloadUpdate.progress,
                      color: context.iconColor,
                    )
                  : Icon(
                      FluentIcons.clock_24_regular,
                      color: context.iconColor,
                    ),
            ),
          );
        } else {
          return IconButton(
            tooltip: canDownload ? null : context.l10n.accountPermissionDenied,
            onPressed: !canDownload
                ? null
                : () => toggleChapterToQueue(toast, ref, isRemove: true),
            icon: Semantics(
              label: context.l10n.cancel,
              child: MiniCircularProgressIndicator(
                value: downloadUpdate.progress == 0
                    ? null
                    : downloadUpdate.progress,
                color: context.iconColor,
              ),
            ),
          );
        }
      } else {
        if (isDownloaded) {
          return IconButton(
            icon: Icon(
              FluentIcons.cloud_checkmark_24_filled,
              color: context.theme.colorScheme.primary,
              semanticLabel: context.l10n.deleteServerDownloads,
            ),
            onPressed: () async {
              final current = ref
                  .read(authCredentialsStoreProvider.notifier)
                  .captureSession();
              if (!await confirmAction(
                    context,
                    title: context.l10n.deleteServerDownloads,
                    message: context.l10n.confirmDeleteBothDownloadsMessage,
                    action: context.l10n.delete,
                    destructive: true,
                  ) ||
                  !context.mounted ||
                  !current()) {
                return;
              }
              // Capture the container before awaiting deletion; the chapter row and its ref may disappear.
              final containerRead = ProviderScope.containerOf(
                context,
                listen: false,
              ).read;
              final deleteIds = expandIdsAcrossScanlators(
                ref,
                mangaId: chapter.mangaId,
                chapterIds: [chapter.id],
              );
              final result = await AsyncValue.guard(
                () => ref
                    .read(mangaBookRepositoryProvider)
                    .deleteChapters(deleteIds),
              );
              result.showToastOnError(toast);
              if (!result.hasError && current()) {
                await cascadeServerDeleteToDevice(containerRead, deleteIds);
              }
              await newUpdatePair(ref, (value) => isLoading.value = value);
            },
          );
        } else {
          if (sentTo?.onServer ?? false) return _waiting(context);
          if (isEnqueuing.value) {
            return IconButton(
              onPressed: null,
              icon: Semantics(
                label: context.l10n.queued,
                child: MiniCircularProgressIndicator(color: context.iconColor),
              ),
            );
          }
          return IconButton(
            icon: Icon(
              FluentIcons.cloud_arrow_down_24_regular,
              color: context.theme.colorScheme.onSurfaceVariant,
              // Not a tooltip: a long press on the icon selects the chapter.
              semanticLabel: context.l10n.downloadToServer,
            ),
            tooltip: canDownload ? null : context.l10n.accountPermissionDenied,
            onPressed: !canDownload
                ? null
                : () async {
                    isEnqueuing.value = true;
                    // Wait for the queue feed, bounded to handle a disconnected feed or a skipped chapter.
                    if (await toggleChapterToQueue(toast, ref, isAdd: true)) {
                      await Future.delayed(const Duration(seconds: 10));
                    }
                    if (context.mounted) isEnqueuing.value = false;
                  },
          );
        }
      }
    }
  }
}
