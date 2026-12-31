// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../library/presentation/library/controller/source_groups.dart';
import '../../../local_collection/data/files/files_beside_server.dart';
import '../../../local_collection/data/local_collection_providers.dart';
import '../../../local_collection/data/local_history_bridge.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../manga_book/domain/chapter/chapter_model.dart';
import '../../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../../manga_book/presentation/manga_details/widgets/add_to_library_category.dart';
import '../../../manga_book/presentation/manga_details/widgets/chapter_context_menu.dart';
import '../../../manga_book/presentation/updates/widgets/updates_row_actions.dart';
import '../../../manga_book/widgets/chapter_actions/chapter_bulk_actions.dart';
import '../../../offline/data/offline_download_providers.dart';
import '../../../offline/data/offline_repository.dart';
import '../../../offline/data/offline_types.dart';
import '../../data/history_repository.dart';
import '../../domain/history_item.dart';
import '../history_controller.dart';
import 'history_item_tile.dart';

Future<void> addHistorySeriesToLibrary(
  WidgetRef ref,
  BuildContext context,
  int mangaId,
) async {
  final toast = ref.read(toastProvider);
  final result = await AsyncValue.guard(() async {
    final manga = await ref.read(mangaWithIdProvider(mangaId: mangaId).future);
    if (!context.mounted) return;
    if (manga == null) {
      toast?.showError(context.l10n.errorSomethingWentWrong);
      return;
    }
    await addMangaToLibraryWithCategory(ref, context, manga);
  });
  if (!context.mounted) return;
  result.showToastOnError(toast);
}

Future<void> _markHistoryPreviousAsRead(
  WidgetRef ref,
  BuildContext context,
  HistoryItemDto item,
) async {
  final bulk = await loadSeriesChapters(ref, item.mangaId);
  if (!context.mounted) return;
  if (bulk == null) {
    ref.read(toastProvider)?.showError(context.l10n.errorSomethingWentWrong);
    return;
  }
  await markPreviousAsRead(
    context: context,
    ref: ref,
    bulkList: bulk,
    anchor: item,
    refresh: (_) => refreshHistory(ref),
  );
}

Future<void> refreshHistory(WidgetRef ref) =>
    ref.read(_openHistory(ref).notifier).refresh();

/// The history of the library that is open: the server's or this iPhone's.
ReadingHistoryProvider _openHistory(WidgetRef ref) =>
    readingHistoryProvider(local: ref.read(localLibraryActiveProvider));

/// Takes what was read since [since], or ever, off History. Progress stays.
Future<void> forgetHistory(WidgetRef ref, {DateTime? since}) async {
  final notifier = ref.read(_openHistory(ref).notifier);
  if (ref.read(localLibraryActiveProvider)) {
    await ref
        .read(localLibraryActionsProvider)
        .clearHistory
        ?.call(since: since);
  } else {
    await _forgetFiles(ref, since: since);
    await ref.read(historyRepositoryProvider).forget(since: since);
  }
  await notifier.refresh();
}

/// Takes the series of [items] off History, with every source of a combined
/// series, as its row stands for all of them. Progress stays.
Future<void> forgetHistoryItems(
  WidgetRef ref,
  Iterable<HistoryItemDto> items,
) async {
  final notifier = ref.read(_openHistory(ref).notifier);
  final ids = {
    for (final item in items) ...[
      item.mangaId,
      ...?ref.read(sourceGroupProvider(item.mangaId))?.mangaIds,
    ],
  };
  notifier.hide(ids);
  if (ref.read(localLibraryActiveProvider)) {
    final known = ref.read(localHistoryIndexProvider).value?.series;
    final clear = ref.read(localLibraryActionsProvider).clearHistory;
    for (final id in ids) {
      if (known?[id]?.id case final seriesId?) {
        await clear?.call(seriesId: seriesId);
      }
    }
  } else {
    await _forgetFiles(ref, mangaIds: ids);
    final there = ids.where(canBeServerId).toSet();
    if (there.isNotEmpty) {
      await ref.read(historyRepositoryProvider).forget(mangaIds: there);
    }
  }
  await notifier.refresh();
}

/// Takes imported files off Server mode's History, all or [mangaIds].
Future<void> _forgetFiles(
  WidgetRef ref, {
  DateTime? since,
  Set<int>? mangaIds,
}) async {
  final read = await ref.read(fileHistoryProvider.future);
  final gone = [
    for (final item in read)
      if (mangaIds?.contains(item.mangaId) ?? true) item.mangaId,
  ];
  if (gone.isEmpty) return;
  final index = await ref.read(localHistoryIndexProvider.future);
  final services = await ref.read(localCollectionServicesProvider.future);
  for (final id in gone) {
    // Without a series it would clear everyone's.
    if (index.series[id]?.id case final seriesId?) {
      await services.catalog.clearHistory(seriesId: seriesId, since: since);
    }
  }
  ref.invalidate(localHistoryIndexProvider);
  await ref.read(fileHistoryProvider.future);
}

Future<void> showHistoryChapterMenu({
  required BuildContext context,
  required WidgetRef ref,
  required RelativeRect position,
  required HistoryItemDto item,
  void Function()? refocus,
}) => showChapterContextMenu(
  context: context,
  ref: ref,
  position: position,
  seriesUrl: null,
  chapter: item,
  selectedChapters: ValueNotifier<Map<int, ChapterDto>>({}),
  selectionAnchor: ValueNotifier<int?>(null),
  orderedChapters: const [],
  bulkChapters: const [],
  loadBulkChapters: () => loadSeriesChapters(ref, item.mangaId),
  refresh: () => refreshHistory(ref),
  refocus: refocus,
  historyMenu: true,
  onViewManga: () async {
    await MangaRoute(mangaId: item.mangaId).push(context);
    if (!context.mounted) return;
    await refreshHistory(ref);
  },
  onAddToLibrary: item.manga.user.inLibrary
      ? null
      : () => addHistorySeriesToLibrary(ref, context, item.mangaId),
);

Future<void> showHistoryActionsSheet({
  required BuildContext context,
  required WidgetRef ref,
  required HistoryItemDto item,
}) {
  // Local mode: this iPhone's history and pages. So are imported files.
  if (answeredHere(ref.read, item.mangaId)) {
    return _showLocalHistorySheet(context: context, ref: ref, item: item);
  }
  final read = item.user.isRead;
  final bookmarked = item.user.isBookmarked;
  final downloaded = item.user.isDownloaded;
  final inLibrary = item.manga.user.inLibrary;
  final canDownload = canDownloadChapters(ref);
  final offlineEnabled = ref.read(offlineEnabledProvider);
  final onDevice =
      ref.read(offlineChapterStateProvider(item.id)).value ==
      OfflineDeviceState.downloaded;
  final hasBrowserTarget = chapterHasBrowserTarget(item, null);

  Future<void> afterSheet(Future<void> Function() action) async {
    if (!context.mounted) return;
    await action();
  }

  return showAppBottomSheet<void>(
    context: context,
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetHeader(title: item.manga.title),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              ListTile(
                leading: const Icon(FluentIcons.book_open_24_regular),
                title: Text(context.l10n.viewManga),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await MangaRoute(mangaId: item.mangaId).push(context);
                  await afterSheet(() => refreshHistory(ref));
                },
              ),
              if (!inLibrary)
                ListTile(
                  leading: const Icon(FluentIcons.heart_24_regular),
                  title: Text(context.l10n.addToLibrary),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await afterSheet(() async {
                      await addHistorySeriesToLibrary(
                        ref,
                        context,
                        item.mangaId,
                      );
                      await refreshHistory(ref);
                    });
                  },
                ),
              ListTile(
                leading: Icon(
                  bookmarked
                      ? FluentIcons.bookmark_24_filled
                      : FluentIcons.bookmark_24_regular,
                ),
                title: Text(
                  bookmarked
                      ? context.l10n.removeBookmark
                      : context.l10n.bookmark,
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await afterSheet(() async {
                    await toggleChapterBookmark(ref, item);
                    await refreshHistory(ref);
                  });
                },
              ),
              ListTile(
                leading: const Icon(Icons.done_rounded),
                title: Text(
                  read ? context.l10n.markAsUnread : context.l10n.markAsRead,
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await afterSheet(
                    () => markChaptersRead(
                      context: context,
                      ref: ref,
                      chapters: [item],
                      isRead: !read,
                      refresh: (_) => refreshHistory(ref),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  FluentIcons.text_bullet_list_checkmark_20_regular,
                ),
                title: Text(context.l10n.markPreviousAsRead),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await afterSheet(
                    () => _markHistoryPreviousAsRead(ref, context, item),
                  );
                },
              ),
              if (hasBrowserTarget)
                ListTile(
                  leading: const Icon(FluentIcons.globe_24_regular),
                  title: Text(context.l10n.openInBrowser),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    openChapterInBrowser(context, ref, item, null);
                  },
                ),
              // Only removing a copy already on the device; downloads go
              // through the server.
              if (offlineEnabled && onDevice)
                ListTile(
                  leading: Icon(
                    onDevice
                        ? FluentIcons.checkmark_circle_24_filled
                        : FluentIcons.arrow_circle_down_24_regular,
                  ),
                  title: Text(
                    onDevice
                        ? context.l10n.removeFromDevice
                        : context.l10n.keepOffline,
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await afterSheet(() async {
                      if (onDevice) {
                        await removeChapterFromDevice(ref, item.id);
                      } else {
                        try {
                          await keepChapterOffline(ref, item.id);
                        } catch (_) {
                          if (context.mounted) {
                            ref
                                .read(toastProvider)
                                ?.showError(
                                  context.l10n.errorSomethingWentWrong,
                                );
                          }
                        }
                      }
                      await refreshHistory(ref);
                    });
                  },
                ),
              if (!downloaded)
                ListTile(
                  leading: const Icon(FluentIcons.cloud_arrow_down_24_regular),
                  title: Text(context.l10n.download),
                  enabled: canDownload,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await afterSheet(
                      () => queueServerDownload(
                        context: context,
                        ref: ref,
                        chapterIds: [item.id],
                        refresh: (_) => refreshHistory(ref),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The History sheet in Local mode: the same actions on this iPhone's
/// catalog.
Future<void> _showLocalHistorySheet({
  required BuildContext context,
  required WidgetRef ref,
  required HistoryItemDto item,
}) async {
  final entry = ref.read(localHistoryIndexProvider).value?.entryFor(item);
  if (entry == null) return;
  final actions = ref.read(localLibraryActionsProvider);
  final services = await ref.read(localCollectionServicesProvider.future);
  if (!context.mounted) return;
  final bookmarked = entry.chapter.bookmarked;
  Future<void> changed() async {
    actions.changed?.call();
    ref.invalidate(localHistoryIndexProvider);
  }

  await showAppBottomSheet<void>(
    context: context,
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetHeader(title: item.manga.title),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              ListTile(
                leading: const Icon(FluentIcons.play_24_regular),
                title: Text(context.l10n.resume),
                onTap: () {
                  Navigator.pop(sheetContext);
                  navigateHistoryItemToReader(context, ref, item);
                },
              ),
              ListTile(
                leading: const Icon(FluentIcons.book_open_24_regular),
                title: Text(context.l10n.viewManga),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(MangaRoute(mangaId: item.mangaId).push(context));
                },
              ),
              ListTile(
                leading: Icon(
                  bookmarked
                      ? FluentIcons.bookmark_24_filled
                      : FluentIcons.bookmark_24_regular,
                ),
                title: Text(
                  bookmarked
                      ? context.l10n.removeBookmark
                      : context.l10n.bookmark,
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await services.catalog.setChapterMarks(entry.book.id, [
                    entry.chapter.id,
                  ], bookmarked: !bookmarked);
                  await changed();
                },
              ),
              ListTile(
                leading: const Icon(Icons.done_rounded),
                title: Text(context.l10n.markAsRead),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await services.catalog.setChapterMarks(entry.book.id, [
                    entry.chapter.id,
                  ], read: true);
                  await changed();
                },
              ),
              ListTile(
                leading: const Icon(FluentIcons.delete_24_regular),
                title: Text(context.l10n.delete),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(forgetHistoryItems(ref, [item]));
                },
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
