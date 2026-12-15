import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/cover_cache/cover_cache.dart';
import '../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../widgets/popup_widgets/confirm_action.dart';
import '../../../../account/data/account_providers.dart';
import '../../../../local_collection/data/local_collection_providers.dart';
import '../../../../local_collection/data/local_collection_services.dart';
import '../../../../local_collection/data/local_cover_keeper.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../local_collection/data/local_updates.dart';
import '../../../search/settings_highlight_target.dart';
import '../../server/widget/images/data/images_repository.dart';

/// Fetches the library's covers again. The state is how far a run in Local
/// mode is, null while none runs; it goes on after the page is closed.
class LibraryCoverRefresh extends Notifier<({int done, int total})?> {
  @override
  ({int done, int total})? build() => null;

  var _stopped = false;

  void stop() => _stopped = true;

  /// Asks every title's source; null when a run is already going.
  Future<({int refreshed, int failed})?> refreshLocal() async {
    if (state != null) return null;
    state = (done: 0, total: 0);
    _stopped = false;
    final mode = ref.listen(localLibraryActiveProvider, (_, local) {
      if (!local) stop();
    });
    try {
      final services = await ref.read(localCollectionServicesProvider.future);
      final books = [
        for (final book in await services.catalog.list())
          if (book.inLibrary && localSeriesReference(book) != null) book,
      ];
      state = (done: 0, total: books.length);
      var refreshed = 0;
      var failed = 0;
      await askLocalSources(
        books,
        (book) async {
          var kept = false;
          try {
            final found = await services.sources.resolveSeries(
              localSeriesReference(book)!,
              book.title,
            );
            kept = await refreshLocalDetails(
              services,
              book,
              found.extension,
              found.manga,
              sameCover: true,
            );
          } finally {
            kept ? refreshed++ : failed++;
          }
        },
        perSource: 8,
        onProgress: (done, total) => state = (done: done, total: total),
        stopped: () => _stopped,
      );
      return (refreshed: refreshed, failed: failed);
    } finally {
      mode.close();
      state = null;
    }
  }

  /// Clears the covers the server keeps, so it fetches them again as they are
  /// shown. Here the old ones stay up until the new ones arrive.
  Future<void> refreshServer() async {
    await ref.read(imagesRepositoryProvider).clearCovers();
    await ref.read(coverRefreshesProvider.notifier).add();
  }
}

final libraryCoverRefreshProvider =
    NotifierProvider<LibraryCoverRefresh, ({int done, int total})?>(
      LibraryCoverRefresh.new,
    );

/// "Refresh library covers", on both Library settings pages.
class RefreshLibraryCoversTile extends ConsumerWidget {
  const RefreshLibraryCoversTile({super.key, this.icon});

  /// For pages whose rows carry icons (the Local collection's).
  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final local = ref.watch(localLibraryActiveProvider);
    final progress = ref.watch(libraryCoverRefreshProvider);
    final canManage =
        local ||
        ref
            .watch(settledAccountAccessProvider)
            .allows(Enum$UserPermission.MANAGE_SETTINGS);
    final refresh = ref.read(libraryCoverRefreshProvider.notifier);

    Future<void> start() async {
      // In Local mode nothing is lost, so it starts at once.
      if (!local &&
          (!await confirmAction(
                context,
                title: l10n.refreshLibraryCovers,
                message: l10n.refreshLibraryCoversServerMessage,
                action: l10n.refresh,
              ) ||
              !context.mounted)) {
        return;
      }
      final toast = ref.read(toastProvider);
      if (!local) {
        await AppUtils.guard(() async {
          await refresh.refreshServer();
          toast?.show(l10n.refreshLibraryCoversStarted);
        }, toast);
        return;
      }
      await AppUtils.guard(() async {
        final result = await refresh.refreshLocal();
        if (result == null) return;
        toast?.show(
          [
            l10n.refreshLibraryCoversDone(result.refreshed),
            if (result.failed > 0)
              l10n.refreshLibraryCoversFailed(result.failed),
          ].join(' · '),
        );
      }, toast);
    }

    return SettingsHighlightTarget(
      id: 'refreshLibraryCovers',
      child: ListTile(
        leading: icon == null || IOSSettingsGroupScope.of(context)
            ? null
            : Icon(icon, color: context.theme.colorScheme.onSurfaceVariant),
        title: Text(l10n.refreshLibraryCovers),
        subtitle: Text(
          !canManage
              ? l10n.manageSettingsPermissionRequired
              : progress == null
              ? l10n.refreshLibraryCoversSubtitle
              : l10n.refreshLibraryCoversProgress(
                  progress.done,
                  progress.total,
                ),
        ),
        trailing: progress == null
            ? null
            : const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
        onTap: !canManage
            ? null
            : progress != null
            ? refresh.stop
            : () => unawaited(start()),
      ),
    );
  }
}
