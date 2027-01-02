// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/confirm_bulk_download_dialog.dart';
import '../../../../widgets/download_presets_menu.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../widgets/kuchie_character_motion.dart';
import '../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../../widgets/selection_action_bar.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/shell/update_banner_state.dart';
import '../../../account/data/account_permission.dart';
import '../../../account/data/account_providers.dart';
import '../../../auth/data/auth_credentials_store.dart';
import '../../../local_collection/data/local_collection_providers.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../manga_book/data/downloads/downloads_repository.dart';
import '../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../../manga_book/data/updates/updates_repository.dart';
import '../../../manga_book/domain/chapter/chapter_download_presets.dart';
import '../../../manga_book/domain/chapter/chapter_model.dart';
import '../../../manga_book/domain/chapter/merged_chapters.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../manga_book/presentation/manga_details/controller/scanlator_dedup.dart';
import '../../../manga_book/presentation/manga_details/widgets/edit_manga_category_dialog.dart';
import '../../../manga_book/presentation/reader/controller/recent_chapter_pages.dart';
import '../../../migration/presentation/screens/migration_window.dart';
import '../../../offline/data/offline_chapter_catchup.dart';
import '../../../offline/data/offline_database.dart';
import '../../../offline/data/offline_download_providers.dart';
import '../../../offline/data/offline_repository.dart';
import '../../../offline/data/offline_runtime_storage.dart';
import '../../../offline/data/server_reachability.dart';
import '../../../offline/presentation/keep_rule_picker.dart';
import '../../../offline/presentation/offline_action_confirmations.dart';
import '../../../offline/presentation/offline_view_loading.dart';
import '../../../tracking/domain/track_progress_gate.dart';
import 'controller/library_controller.dart';
import 'controller/library_manga_list.dart';
import 'controller/reload_server_library.dart';
import 'controller/source_groups.dart';
import 'library_navigation.dart';
import 'widgets/edit_mangas_category_dialog.dart';
import 'widgets/library_manga_grid_view.dart';
import 'widgets/sources_sheet.dart';

List<int> serverDownloadIds(
  List<ChapterDto>? chapters, {
  DownloadPreset preset = DownloadPreset.all,
  List<String> preferredScanlators = const [],
}) {
  final candidates = chapters ?? const <ChapterDto>[];
  final filtered = preset == DownloadPreset.all
      ? candidates
      : filterPreferredScanlators(candidates, preferredScanlators);
  return chaptersToQueueForPreset([
    for (final chapter in filtered)
      ChapterDownloadCandidate(
        id: chapter.id,
        chapterNumber: chapter.chapterNumber,
        isRead: chapter.user.isRead,
        isDownloaded: chapter.user.isDownloaded,
      ),
  ], preset);
}

/// Picking series before the first one is held: the Library menu's Select.
final librarySelectModeProvider =
    NotifierProvider.autoDispose<LibrarySelectMode, bool>(
      LibrarySelectMode.new,
    );

class LibrarySelectMode extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool selecting) => state = selecting;
}

class CategoryMangaList extends HookConsumerWidget {
  const CategoryMangaList({super.key, required this.categoryId});
  final int categoryId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Local mode: the same screen on this iPhone's catalog.
    final localMode = ref.watch(localLibraryActiveProvider);
    // The File tab is this iPhone's in Server mode too.
    final files = categoryId == filesTabId;
    final local = localMode || files;
    final canDownload =
        local ||
        ref
            .watch(settledAccountAccessProvider)
            .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    final provider = categoryMangaListWithQueryAndFilterProvider(
      categoryId: categoryId,
    );
    final mangaList = ref.watch(provider);
    void refresh() => local
        ? ref.invalidate(localLibraryIndexProvider)
        : ref.invalidate(categoryMangaListProvider(categoryId));
    useEffect(() {
      // Effects run during build, when provider invalidation is forbidden.
      // Local mode reloads when the catalog changes instead.
      // Waiting for the page swipe to settle keeps the regroup's grid
      // rebuild out of the slide-in.
      if (!local && mangaList.isNotLoading) {
        runAfterAnimations(() {
          if (context.mounted) refresh();
        });
      }
      return;
    }, []);

    final selection = useState<Set<int>>(const {});
    final selectMode = ref.watch(librarySelectModeProvider);
    final selecting = selectMode || selection.value.isNotEmpty;
    void clear() {
      selection.value = const {};
      ref.read(librarySelectModeProvider.notifier).set(false);
    }

    // The other side numbers its series otherwise.
    ref.listen(localLibraryActiveProvider, (_, _) => clear());

    void toggle(int id) {
      final next = {...selection.value};
      if (!next.add(id)) next.remove(id);
      if (next.isEmpty) return clear();
      selection.value = next;
    }

    void open(MangaDto manga) {
      if (selecting) {
        toggle(manga.id);
      } else {
        openLibraryManga(context, manga, categoryId: categoryId);
      }
    }

    Future<void> markSelection(bool read) async {
      if (!await confirmAction(
            context,
            title: read ? context.l10n.markAsRead : context.l10n.markAsUnread,
            message: context.l10n.confirmSeriesReadMessage,
            action: read ? context.l10n.markAsRead : context.l10n.markAsUnread,
          ) ||
          !context.mounted) {
        return;
      }
      final picked = selection.value.toList();
      clear();
      // A combined series is marked in the list it shows, and cleared in
      // every source mixed into it.
      final combined = {
        for (final MapEntry(:key, :value) in (await _combinedChapters(
          ref,
          picked,
        )).entries)
          key: read
              ? [for (final chapter in value.chapters) chapter.id]
              : value.versions.keys.toList(),
      };
      final ids = [
        for (final id in picked)
          if (!combined.containsKey(id)) id,
      ];
      if (!context.mounted) return;
      if (local) {
        await _markLocal(context, ref, ids, combined: combined, read: read);
        return;
      }
      final repo = ref.read(mangaBookRepositoryProvider);
      final offlineDb = ref.read(offlineReadDatabaseProvider);
      // Capture container.read before awaits so tracker pushes remain valid after widget disposal.
      final containerRead = ProviderScope.containerOf(
        context,
        listen: false,
      ).read;
      var allOk = true;
      final tracked = <int>[];
      for (final id in picked) {
        List<int> cids;
        try {
          cids = combined[id] ?? await _knownChapterIds(repo, id);
        } catch (_) {
          if (offlineDb == null) {
            allOk = false;
            continue;
          }
          cids = [for (final c in await offlineDb.chaptersForManga(id)) c.id];
        }
        if (cids.isNotEmpty) {
          // Persist local read state before the server write so offline changes survive restart.
          final ok = await recordReadState(ref, chapterIds: cids, isRead: read);
          if (!ok) allOk = false;
          // Bulk mark-read bypasses the reader, so tracker progress needs an explicit push.
          if (read && ok) tracked.add(id);
        }
      }
      if (tracked.isNotEmpty) {
        unawaited(trackProgressForSeries(containerRead, tracked));
      }
      ref.read(recentChapterPagesProvider).forgetPlaces();
      // refresh() only re-buckets cached DTOs; unreadCount needs a refetch.
      ref.invalidate(libraryMangaListProvider);
      refresh();
      if (!context.mounted) return;
      // Offline failures are queued locally; otherwise a failed server write must surface.
      if (!allOk && !ref.read(offlineActiveProvider)) {
        showAppNotice(context.l10n.errorSomethingWentWrong);
        return;
      }
      showAppNotice(
        '${read ? context.l10n.markAsRead : context.l10n.markAsUnread}: '
        '${picked.length}',
      );
    }

    return mangaList.showUiWhenData(
      // A reload keeps the grid, and with it the scroll position.
      skipLoadingOnReload: true,
      // Each tab loads independently and needs its own offline escape hatch.
      loadingWidget: const OfflineViewLoading(),
      offlineEscapeHatch: true,
      context,
      (data) {
        if (data.isBlank) {
          final searching = ref.watch(libraryQueryProvider).isNotBlank;
          final reload = TextButton(
            // Re-bucketing the cached list cannot find a category made
            // elsewhere; ask the server again.
            onPressed: local
                ? refresh
                : () => reloadServerLibrary(ref.invalidate),
            child: Text(context.l10n.refresh),
          );
          final empty = Emoticons(
            illustration: searching
                ? KuchieCharacterPhase.noResults
                : KuchieCharacterPhase.empty,
            title: context.l10n.noCategoryMangaFound,
            // Outside a search the way forward is adding series, so a new
            // library points at Browse first.
            button: searching
                ? reload
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => const BrowseSourceRoute().go(context),
                        child: Text(context.l10n.browse),
                      ),
                      const SizedBox(height: 4),
                      reload,
                    ],
                  ),
          );
          return searching ? empty : EmptyUnlessFilling.library(child: empty);
        }
        final items = data!;
        final Widget grid = LibraryMangaGridView(
          // A new search starts at its first result; a reload of the same
          // search keeps its place.
          key: ValueKey(ref.watch(libraryQueryDebouncedProvider) ?? ''),
          items: items,
          selection: selection.value,
          selecting: selecting,
          onOpen: open,
          onLongPress: (manga) {
            // Its numbers are about to change.
            if (!ref.read(libraryListsOtherSideProvider)) toggle(manga.id);
          },
          linkLocationFor: (manga) =>
              MangaRoute(mangaId: manga.id, categoryId: categoryId).location,
        );

        final list = RefreshIndicator(
          // Below the title bar and category track that float over the grid.
          edgeOffset: LibraryCoverInset.paddingOf(context),
          // The spinner waits for the immediate re-read; update completion triggers another refresh.
          onRefresh: () async {
            if (local) {
              // Unchanged since it was read: what shows is current.
              if (!await localLibraryChanged(ref.read)) return;
              ref.invalidate(localLibraryIndexProvider);
              // The rebuilt Library lays out while the spinner still
              // shows, not during the slide back, which it made stutter.
              await ref.read(libraryMangaListProvider.future);
              await SchedulerBinding.instance.endOfFrame;
              return;
            }
            // Only a user gesture may clear the offline pin, never the mount effect.
            ref.read(viewOfflineNowProvider.notifier).set(false);
            ref.read(serverUnreachableProvider.notifier).set(false);
            ref.read(updateOptimisticProvider.notifier).arm();
            unawaited(
              ref
                  .read(updatesRepositoryProvider)
                  .fetchUpdates(categoryId: categoryId)
                  .catchError((Object _) {}),
            );
            reloadServerLibrary(ref.invalidate);
            await ref.read(libraryMangaListProvider.future);
          },
          child: grid,
        );

        return SelectionBarHost(
          selecting: selecting,
          onClear: clear,
          bar: !selecting
              ? null
              : _SelectionBar(
                  count: selection.value.length,
                  onSelectAll: () =>
                      selection.value = {for (final m in items) m.id},
                  onClear: clear,
                  onMarkRead: () => markSelection(true),
                  onMarkUnread: () => markSelection(false),
                  // Files are here already.
                  onDownloadHere: !local || files
                      ? null
                      : (preset) async {
                          final ids = selection.value.toList();
                          if (ids.length > 1 &&
                              !await confirmBulkDownload(
                                context,
                                what: context.l10n.migrationSeriesCount(
                                  ids.length,
                                ),
                                toDevice: true,
                                note: context.l10n
                                    .bulkDownloadPresetDescription(
                                      downloadPresetLabel(context, preset),
                                    ),
                              )) {
                            return;
                          }
                          clear();
                          if (context.mounted) {
                            await _downloadLocal(context, ref, ids, preset);
                          }
                        },
                  onKeepOffline: local || !canDownload
                      ? null
                      : () async {
                          final current = ref
                              .read(authCredentialsStoreProvider.notifier)
                              .captureSession();
                          final ids = selection.value.toList();
                          // Capture the container while context is mounted, before opening dialogs.
                          final container = ProviderScope.containerOf(
                            context,
                            listen: false,
                          );
                          final picked = await pickOfflineKeepRule(context);
                          if (picked == null) return;

                          if (picked.remove) {
                            if (!context.mounted) return;
                            final ok =
                                await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AdaptiveAppAlert(
                                    icon: Icon(
                                      FluentIcons.delete_24_regular,
                                      color: ctx.theme.colorScheme.error,
                                    ),
                                    title: Text(
                                      ctx.l10n.manageDownloadsStopDelete,
                                    ),
                                    content: Text(
                                      ctx.l10n.manageDownloadsDeleteConfirm(
                                        ids.length,
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: Text(ctx.l10n.cancel),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              ctx.theme.colorScheme.error,
                                        ),
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: Text(ctx.l10n.delete),
                                      ),
                                    ],
                                  ),
                                  animationStyle: context.motionStyle,
                                ) ??
                                false;
                            if (!ok || !current()) return;
                            clear();
                            for (final id in ids) {
                              if (!current()) return;
                              await removeKeepRuleAndDelete(ref, id);
                            }
                            return;
                          }

                          if (!await confirmKeepRuleChanges(
                                ref,
                                ids,
                                picked.rule,
                                picked.count,
                              ) ||
                              !context.mounted ||
                              !current()) {
                            return;
                          }
                          if (picked.rule == OfflineKeepRule.off) {
                            // changeKeepRule also rewrites background work; bare setKeepRule leaves downloads scheduled.
                            if (!current()) return;
                            clear();
                            for (final id in ids) {
                              if (!current()) return;
                              await changeKeepRule(
                                ref,
                                id,
                                OfflineKeepRule.off,
                                5,
                              );
                            }
                            return;
                          }

                          if (ids.length > 1 &&
                              context.mounted &&
                              !await confirmBulkDownload(
                                context,
                                what: context.l10n.migrationSeriesCount(
                                  ids.length,
                                ),
                                toDevice: true,
                              )) {
                            return;
                          }
                          if (!context.mounted || !current()) return;
                          clear();
                          ref
                              .read(accountPermissionGuardProvider)
                              .require(Enum$UserPermission.DOWNLOAD_CHAPTERS);
                          final db = ref.read(offlineDatabaseProvider);
                          final sync = ref.read(offlineSyncProvider);
                          final runtime = ref.read(
                            offlineRuntimeStorageProvider.notifier,
                          );
                          // setKeepRule only updates existing rows; mirror selected manga before setting their rules.
                          final selected = items
                              .where((m) => ids.contains(m.id))
                              .toList();
                          for (final manga in selected) {
                            if (!current()) return;
                            await runtime.track(() async {
                              await sync?.syncManga(
                                manga,
                                fetchedAtGen: sync.syncGeneration,
                              );
                              await db.setKeepRule(
                                manga.id,
                                picked.rule,
                                picked.count,
                              );
                            });
                          }
                          if (!current()) return;
                          // Refresh serverIsDownloaded before reconciliation so downloads take the correct server/device route.
                          unawaited(
                            syncAndReconcileMangaSet(
                              container,
                              ids.toSet(),
                              userInitiated: true,
                            ),
                          );
                          if (context.mounted) {
                            showAppNotice(
                              '${context.l10n.keepOffline}: '
                              '${context.l10n.migrationSeriesCount(ids.length)}',
                            );
                          }
                        },
                  onDownloadToServer: local || !canDownload
                      ? null
                      : (preset) async {
                          final current = ref
                              .read(authCredentialsStoreProvider.notifier)
                              .captureSession();
                          final ids = selection.value.toList();
                          final library =
                              ref.read(libraryMangaListProvider).value ?? items;
                          final preferences = {
                            for (final manga in library)
                              if (ids.contains(manga.id))
                                manga.id:
                                    manga.metaData.effectivePreferredScanlators,
                          };
                          if (ids.length > 1 &&
                              !await confirmBulkDownload(
                                context,
                                what: context.l10n.migrationSeriesCount(
                                  ids.length,
                                ),
                                toDevice: false,
                                note: context.l10n
                                    .bulkDownloadPresetDescription(
                                      downloadPresetLabel(context, preset),
                                    ),
                              )) {
                            return;
                          }
                          if (!context.mounted || !current()) return;
                          clear();
                          final repo = ref.read(mangaBookRepositoryProvider);
                          final dl = ref.read(downloadsRepositoryProvider);
                          if (!context.mounted || !current()) return;
                          var queuedAny = false;
                          final result = await AsyncValue.guard(() async {
                            final combined = await _combinedChapters(ref, ids);
                            for (final id in ids) {
                              if (!context.mounted || !current()) return;
                              final chapters =
                                  combined[id]?.chapters ??
                                  await repo.getChapterList(id);
                              if (!context.mounted || !current()) return;
                              final chapterIds = serverDownloadIds(
                                chapters,
                                preset: preset,
                                preferredScanlators:
                                    preferences[id] ?? const [],
                              );
                              if (chapterIds.isNotEmpty) {
                                await dl.addChaptersBatchToDownloadQueue(
                                  chapterIds,
                                );
                                queuedAny = true;
                              }
                            }
                          });
                          if (!context.mounted || !current()) return;
                          if (result.hasError) {
                            result.showToastOnError(ref.read(toastProvider));
                            return;
                          }
                          showAppNotice(
                            queuedAny
                                ? '${context.l10n.downloading}: '
                                      '${context.l10n.migrationSeriesCount(ids.length)}'
                                : context.l10n.nothingToDownload,
                          );
                        },
                  // Server mode's categories are the server's.
                  onEditCategories: files && !localMode
                      ? null
                      : () async {
                          final selected = items
                              .where((m) => selection.value.contains(m.id))
                              .toList();
                          if (selected.isEmpty) return;
                          // This one saves every tap, and has only Close.
                          final single = selected.length == 1 && !local;
                          final saved = await showDialog<bool>(
                            context: context,
                            builder: (context) => single
                                ? EditMangaCategoryDialog(
                                    mangaId: selected.first.id,
                                    title: selected.first.title,
                                  )
                                : EditMangasCategoryDialog(mangas: selected),
                            animationStyle: context.motionStyle,
                          );
                          if (!context.mounted ||
                              !(single || (saved ?? false))) {
                            return;
                          }
                          clear();
                          // The other one refreshes once it has saved.
                          if (single) refresh();
                        },
                  onCombine:
                      files && !localMode ||
                          selection.value.length < 2 &&
                              !selection.value.any(
                                ref.watch(sourceGroupsProvider).containsKey,
                              )
                      ? null
                      : () async {
                          final picked = [
                            for (final id in selection.value)
                              ?items.where((m) => m.id == id).firstOrNull,
                          ];
                          final group = ref.read(
                            sourceGroupsProvider,
                          )[picked.firstOrNull?.id];
                          final done = picked.length == 1 && group != null
                              ? await editSources(context, group)
                              : await combineSources(context, picked);
                          if (done) clear();
                        },
                  combineLabel: selection.value.length == 1
                      ? localText(context, 'Edit sources', 'Edit source')
                      : localText(
                          context,
                          'Combine sources',
                          'Gabungkan source',
                        ),
                  onMigrate: files && !localMode
                      ? null
                      : () {
                          final ids = selection.value.toList();
                          if (ids.isEmpty) return;
                          clear();
                          startMigration(context, mangaIds: ids);
                        },
                ),
          child: list,
        );
      },
      refresh: refresh,
    );
  }
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.onSelectAll,
    required this.onClear,
    required this.onMarkRead,
    required this.onMarkUnread,
    required this.onDownloadHere,
    required this.onKeepOffline,
    required this.onDownloadToServer,
    required this.onEditCategories,
    required this.onCombine,
    required this.combineLabel,
    required this.onMigrate,
  });

  final int count;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;
  final VoidCallback onMarkRead;
  final VoidCallback onMarkUnread;
  final ValueChanged<DownloadPreset>? onDownloadHere;
  final VoidCallback? onKeepOffline;
  final ValueChanged<DownloadPreset>? onDownloadToServer;
  final VoidCallback? onEditCategories;
  final VoidCallback? onCombine;
  final String combineLabel;
  final VoidCallback? onMigrate;

  @override
  Widget build(BuildContext context) {
    final none = count == 0;
    return SelectionActionBar(
      count: count,
      onClear: onClear,
      onSelectAll: onSelectAll,
      actions: [
        AppleGlassToolbarAction(
          id: 'selection-read',
          symbol: 'eye',
          label: context.l10n.markAsRead,
          fallbackIcon: FluentIcons.eye_24_regular,
          onPressed: none ? null : onMarkRead,
        ),
        if (onEditCategories != null)
          AppleGlassToolbarAction(
            id: 'selection-categories',
            symbol: 'tag',
            label: context.l10n.setCategories,
            fallbackIcon: FluentIcons.tag_24_regular,
            onPressed: none ? null : onEditCategories,
          ),
        if (onDownloadHere != null && !none)
          AppleGlassToolbarAction(
            id: 'selection-download',
            symbol: 'arrow.down.circle',
            label: localText(context, 'Download', 'Unduh'),
            fallback: DownloadPresetsMenu(
              onSelected: onDownloadHere,
              onDevice: true,
              tooltip: localText(context, 'Download', 'Unduh'),
            ),
            onPressed: null,
            menu: downloadPresetMenuItems(context, onDownloadHere),
          ),
        if (onDownloadToServer != null && !none)
          AppleGlassToolbarAction(
            id: 'selection-download-to-server',
            symbol: 'icloud.and.arrow.down',
            label: context.l10n.downloadToServer,
            fallback: DownloadPresetsMenu(onSelected: onDownloadToServer),
            onPressed: null,
            menu: downloadPresetMenuItems(context, onDownloadToServer),
          ),
        AppleGlassToolbarAction(
          id: 'selection-more',
          symbol: 'ellipsis',
          label: MaterialLocalizations.of(context).moreButtonTooltip,
          fallbackIcon: FluentIcons.more_vertical_24_regular,
          onPressed: null,
          menu: [
            AppleGlassToolbarMenuItem(
              id: 'mark-unread',
              title: context.l10n.markAsUnread,
              symbol: 'eye.slash',
              fallbackIcon: FluentIcons.eye_off_24_regular,
              onSelected: none ? null : onMarkUnread,
            ),
            if (onCombine != null)
              AppleGlassToolbarMenuItem(
                id: 'combine',
                title: combineLabel,
                symbol: 'square.stack.3d.up',
                fallbackIcon: FluentIcons.layer_24_regular,
                onSelected: onCombine,
              ),
            if (onKeepOffline != null && !none)
              AppleGlassToolbarMenuItem(
                id: 'keep-offline',
                title: localText(
                  context,
                  'Download to this device',
                  'Unduh ke perangkat ini',
                ),
                symbol: 'square.and.arrow.down',
                fallbackIcon: FluentIcons.arrow_circle_down_24_regular,
                onSelected: onKeepOffline,
              ),
            if (onMigrate != null && !none)
              AppleGlassToolbarMenuItem(
                id: 'migrate',
                title: context.l10n.bulkMigrationTitle,
                symbol: 'arrow.left.arrow.right',
                fallbackIcon: FluentIcons.arrow_swap_24_regular,
                onSelected: onMigrate,
              ),
          ],
        ),
      ],
    );
  }
}

/// The chapters the server lists for series [mangaId]. Its site is asked only
/// when the server has none yet: that takes seconds for every series picked.
Future<List<int>> _knownChapterIds(
  MangaBookRepository repo,
  int mangaId,
) async {
  final stored = await repo.getStoredChapterList(mangaId);
  final chapters = stored.isBlank ? await repo.getChapterList(mangaId) : stored;
  return [for (final chapter in chapters ?? const <ChapterDto>[]) chapter.id];
}

/// The one chapter list of each combined series among [ids].
Future<Map<int, MergedChapters>> _combinedChapters(
  WidgetRef ref,
  List<int> ids,
) async {
  final groups = ref.read(sourceGroupsProvider);
  if (!ids.any(groups.containsKey)) return const {};
  final known = await ref.read(combinedChaptersProvider.future);
  return {
    for (final id in ids)
      if (groups[id] case final group?)
        id: CombinedSeries(group, known).chapters,
  };
}

/// Marks the Local series [ids] and the chapters of [combined] ones read or
/// unread, then reloads the library.
Future<void> _markLocal(
  BuildContext context,
  WidgetRef ref,
  List<int> ids, {
  required Map<int, List<int>> combined,
  required bool read,
}) async {
  final l10n = context.l10n;
  // Read before awaiting: the selection UI may be gone by then.
  final containerRead = ProviderScope.containerOf(context, listen: false).read;
  final index = await ref.read(localLibraryIndexProvider.future);
  final services = await ref.read(localCollectionServicesProvider.future);
  for (final id in ids) {
    final series = index.series[id];
    if (series != null) {
      await markLocalSeriesRead(services, series, read: read);
    }
  }
  for (final chapters in combined.values) {
    await markLocalChaptersRead(
      services,
      ref.read(localChapterRegistryProvider),
      chapters,
      read: read,
    );
  }
  final count = ids.length + combined.length;
  ref.read(recentChapterPagesProvider).forgetPlaces();
  ref.read(localLibraryActionsProvider).changed?.call();
  ref.invalidate(localLibraryIndexProvider);
  // As in Server mode: marking read skips the reader, so trackers are told.
  if (read) {
    unawaited(
      trackProgressForSeries(containerRead, [...ids, ...combined.keys]),
    );
  }
  showAppNotice(
    read ? '${l10n.markAsRead}: $count' : '${l10n.markAsUnread}: $count',
  );
}

/// Saves the chapters [preset] picks of each Local series [ids] on this
/// iPhone.
Future<void> _downloadLocal(
  BuildContext context,
  WidgetRef ref,
  List<int> ids,
  DownloadPreset preset,
) async {
  final l10n = context.l10n;
  final save = ref.read(localLibraryActionsProvider).downloadChapters;
  if (save == null) return;
  final repo = ref.read(mangaBookRepositoryProvider);
  final combined = await _combinedChapters(ref, ids);
  var queued = 0;
  var failed = 0;
  for (final id in ids) {
    try {
      final chapters =
          combined[id]?.chapters ?? await repo.getChapterList(id) ?? const [];
      final picked = chaptersToQueueForPreset([
        for (final chapter in chapters)
          ChapterDownloadCandidate(
            id: chapter.id,
            chapterNumber: chapter.chapterNumber,
            isRead: chapter.user.isRead,
            isDownloaded: chapter.user.isDownloaded,
          ),
      ], preset);
      final lost = await save(picked);
      queued += picked.length - lost;
      if (lost > 0) failed++;
    } on Object {
      failed++;
    }
  }
  if (queued == 0 && failed == 0) {
    showAppNotice(l10n.nothingToDownload);
    return;
  }
  showAppNotice(
    [
      if (queued > 0) '${l10n.downloading}: ${l10n.nChapters(queued)}',
      if (failed > 0) l10n.migrationFailedCount(failed),
    ].join(' · '),
  );
}
