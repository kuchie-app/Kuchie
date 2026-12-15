// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/enum.dart';
import '../../../../global_providers/global_providers.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../widgets/server_image.dart';
import '../../../browse_center/presentation/source/controller/source_controller.dart';
import '../../../library/data/default_category.dart';
import '../../../library/domain/category/category_model.dart';
import '../../../library/presentation/category/controller/edit_category_controller.dart';
import '../../../library/presentation/library/controller/library_manga_list.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../../manga_book/domain/chapter/chapter_model.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../../manga_book/presentation/manga_details/widgets/add_to_library_category.dart';
import '../../../offline/data/offline_download_providers.dart';
import '../../../offline/data/offline_server_identity_repository.dart';
import '../../controller/bulk_migration_providers.dart';
import '../../data/bulk_migration_runner.dart';
import '../../domain/bulk_migration_types.dart';
import '../migration_block_reason_text.dart';
import 'migration_config_sheet.dart';

/// Series page > Migrate > a search result: what moves to [to], then the
/// move itself. Returns [to]'s id once the series lives there.
Future<int?> showSeriesMigrateDialog(
  BuildContext context, {
  required MangaDto from,
  required MangaDto to,
}) => showDialog<int>(
  context: context,
  animationStyle: context.motionStyle,
  builder: (_) => SeriesMigrateDialog(from: from, to: to),
);

class SeriesMigrateDialog extends HookConsumerWidget {
  const SeriesMigrateDialog({super.key, required this.from, required this.to});

  final MangaDto from;
  final MangaDto to;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context, listen: false);
    final chapters = useState(true);
    final categories = useState(true);
    final tracking = useState(true);
    final keepOriginal = useState(false);
    final deleteDownloads = useState(false);
    final running = useState(false);
    final error = useState<String?>(null);

    final authType = ref.watch(authTypeKeyProvider);
    final local = ref.watch(localLibraryActiveProvider);
    final identity = local || authType == AuthType.uiLogin
        ? null
        : ref.watch(serverInstanceIdProvider);
    final identityReady =
        identity == null ||
        (identity.asData?.value.isNotEmpty ?? false) && !identity.isLoading;
    final identityFailed =
        identity != null &&
        (identity.hasError || (identity.asData?.value.isEmpty ?? false));

    final sourceName =
        to.source?.displayName ??
        ref
            .watch(searchableSourcesProvider)
            .value
            ?.where((s) => s.id == to.sourceId)
            .firstOrNull
            ?.displayName ??
        l10n.unknownSource;

    // One-series run of the same engine as bulk migration: progress is
    // copied first and the original only leaves once that worked.
    final runner = useMemoized<BulkMigrationRunner?>(() {
      if (!identityReady) return null;
      try {
        final r = buildBulkMigrationRunner(
          container: container,
          entries: [
            BulkMigrationEntry(
              fromMangaId: from.id,
              fromTitle: from.title,
              fromSourceId: from.sourceId,
              fromThumbnailUrl: from.thumbnailUrl,
              fromSourceName: from.source?.displayName,
              fromChapterCount: from.chapters.totalCount,
            ),
          ],
          targetSourceIds: [to.sourceId],
          options: MigrationRunConfig.defaults.toOption(deleteSource: true),
          onSourceRemoved: (id) => reconcileMangaContainer(container, id),
        );
        final cover = to.displayCoverUrl;
        r.overrideTarget(
          from.id,
          to.id,
          to.title,
          toThumbnailUrl: cover.isEmpty ? to.thumbnailUrl : cover,
          toSourceName: sourceName,
          toSourceId: to.sourceId,
        );
        Future<void>(() async {
          await r.preflight();
          await r.inspectTarget(from.id);
        });
        return r;
      } catch (_) {
        return null;
      }
    }, [identityReady]);
    useEffect(
      () => runner == null
          ? null
          : () {
              runner.cancel();
              runner.dispose();
            },
      [runner],
    );
    useListenable(runner);
    final entry = runner?.entries.single;

    // The original's chapters: how many it has, and which are downloaded
    // for the delete choice.
    final stored = useFuture(
      useMemoized(
        () => ref
            .read(mangaBookRepositoryProvider)
            .getStoredChapterList(from.id)
            .catchError((_) => null),
      ),
    ).data;
    final downloaded = [
      for (final c in stored ?? const <ChapterDto>[])
        if (c.user.isDownloaded.ifNull()) c.id,
    ];
    final fromChapterCount = stored?.length ?? from.chapters.totalCount;
    final downloadedCount = downloaded.length;

    final inspected = entry?.targetInspected ?? false;
    final blockReason = entry == null || keepOriginal.value
        ? null
        : migrationBlockReasonText(l10n, entry);
    final canStart =
        runner != null && inspected && blockReason == null && !running.value;

    Future<void> start() async {
      final r = runner;
      if (r == null) return;
      running.value = true;
      error.value = null;
      final deleteSource = !keepOriginal.value;
      final removeDownloads = deleteDownloads.value
          ? downloaded
          : const <int>[];
      r.options = MigrationRunConfig.defaults
          .copyWith(
            migrateChapters: chapters.value,
            migrateCategories: categories.value,
            migrateTracking: tracking.value,
          )
          .toOption(deleteSource: deleteSource);
      await r.commitOne(from.id, deleteSource: deleteSource);
      final e = r.entries.single;
      if (!context.mounted) return;
      if (e.phase != BulkEntryPhase.done) {
        running.value = false;
        error.value =
            migrationFailureText(l10n, e) ??
            migrationBlockReasonText(l10n, e) ??
            l10n.migrationFailedGeneric;
        return;
      }
      if (removeDownloads.isNotEmpty) {
        try {
          await container
              .read(mangaBookRepositoryProvider)
              .deleteChapters(removeDownloads);
          await cascadeServerDeleteToDevice(container.read, removeDownloads);
        } catch (_) {
          container
              .read(toastProvider)
              ?.showError(l10n.seriesMigrateDownloadsNotDeleted);
        }
      }
      for (final id in [from.id, to.id]) {
        container.invalidate(mangaWithIdProvider(mangaId: id));
        container.invalidate(mangaChapterListProvider(mangaId: id));
        container.invalidate(mangaCategoryListProvider(id));
      }
      container.invalidate(libraryMangaListProvider);
      container.invalidate(librarySourceGroupsProvider);
      if (!context.mounted) return;
      // Categories left behind: ask where the new series goes.
      if (!categories.value) await _offerCategories(context, container, to);
      if (context.mounted) Navigator.of(context).pop(to.id);
    }

    final cover = to.displayCoverUrl.isEmpty
        ? to.thumbnailUrl ?? ''
        : to.displayCoverUrl;
    final theme = context.theme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget check(ValueNotifier<bool> value, String title, {String? subtitle}) =>
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          value: value.value,
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          onChanged: running.value ? null : (v) => value.value = v ?? false,
        );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 2),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    final summary = [
      keepOriginal.value
          ? l10n.seriesMigrateSummaryCopy
          : l10n.seriesMigrateSummaryMove,
      if (deleteDownloads.value && downloadedCount > 0)
        l10n.seriesMigrateSummaryDownloads(downloadedCount),
    ].join(' ');

    return AppDialogPanel(
      title: l10n.seriesMigrateTitle,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ServerImage(
                  imageUrl: cover,
                  size: const Size(56, 80),
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      to.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(sourceName, style: muted),
                    const SizedBox(height: 2),
                    Text(
                      !inspected
                          ? l10n.seriesMigrateChecking
                          : entry!.toChaptersLoaded
                          ? '${l10n.seriesMigrateChapterCount(fromChapterCount)}'
                                ' → '
                                '${l10n.seriesMigrateChapterCount(entry.toChapterCount)}'
                          : '',
                      style: muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: running.value
                  ? null
                  : () {
                      // Over the search, so back returns to the results.
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.push(MangaRoute(mangaId: to.id).location);
                    },
              iconAlignment: IconAlignment.end,
              icon: const Icon(FluentIcons.arrow_right_24_regular, size: 18),
              label: Text(l10n.seriesMigrateShowEntry),
            ),
          ),
          heading(l10n.migrationDataToMigrateHeader),
          check(
            chapters,
            l10n.seriesMigrateChapters,
            subtitle: l10n.seriesMigrateChaptersSubtitle,
          ),
          check(categories, l10n.categories),
          check(tracking, l10n.tracking),
          heading(l10n.seriesMigrateOriginalHeader),
          check(keepOriginal, l10n.seriesMigrateKeepOriginal),
          if (downloadedCount > 0)
            check(
              deleteDownloads,
              l10n.seriesMigrateDeleteDownloads,
              subtitle: l10n.seriesMigrateDownloadedCount(downloadedCount),
            ),
          const SizedBox(height: 8),
          Text(summary, style: muted),
          if (identityFailed || (identityReady && runner == null))
            _Problem(l10n.migrationIdentityUnavailable)
          else if (blockReason != null)
            _Problem(blockReason)
          else if (error.value case final message?)
            _Problem(message),
        ],
      ),
      actions: [
        TextButton(
          onPressed: running.value ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: canStart ? start : null,
          child: running.value
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  keepOriginal.value
                      ? l10n.migrationActionCopy
                      : l10n.migrationActionMigrate,
                ),
        ),
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      style: context.textTheme.bodySmall?.copyWith(
        color: context.colorScheme.error,
      ),
    ),
  );
}

/// "Set categories" for [to] when the reader chose not to bring the old
/// ones; cancelling keeps it in the default category.
Future<void> _offerCategories(
  BuildContext context,
  ProviderContainer container,
  MangaDto to,
) async {
  final (defaultId, all) = await (
    container.read(defaultCategoryIdProvider.future),
    container.read(categoryControllerProvider.future),
  ).wait;
  final options = [
    for (final c in all ?? const <CategoryDto>[])
      if (c.id != defaultId) (id: c.id, name: c.name),
  ];
  if (options.isEmpty || !context.mounted) return;
  final picked = await showLibraryCategoryPicker<int>(
    context,
    options: options,
    initial: const {},
    inLibrary: false,
    subtitle: to.title,
  );
  if (picked == null || picked.isEmpty) return;
  await container.read(mangaBookRepositoryProvider).updateMangasCategories([
    to.id,
  ], addTo: picked.toList());
  container.invalidate(mangaCategoryListProvider(to.id));
  container.invalidate(libraryMangaListProvider);
}
