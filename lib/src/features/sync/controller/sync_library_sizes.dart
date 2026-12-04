import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_collection_providers.dart';
import '../data/sync_journal.dart';
import '../domain/sync_change.dart';
import '../domain/sync_method.dart';
import '../domain/sync_status.dart';
import 'sync_controller.dart';

/// Series in the Local library, and how many of them the server holds too
/// (null while none is connected), counted again after each sync and while
/// one runs (see [recountAfter]). Counted together, so the page never shows
/// one without the other.
final syncLibrarySizesProvider =
    FutureProvider.autoDispose<({int library, int? server})>((ref) async {
      final overview = ref.watch(syncControllerProvider);
      if (recountAfter(overview.status) case final delay?) {
        final again = Timer(delay, ref.invalidateSelf);
        ref.onDispose(again.cancel);
      }
      final services = await ref.watch(localCollectionServicesProvider.future);
      final series = await services.catalog.list();
      final library = series.where((item) => item.inLibrary).length;
      if (overview.method != SyncMethod.suwayomi) {
        return (library: library, server: null);
      }
      final linked = {
        for (final link in await SyncJournal(
          services.catalog,
        ).links('suwayomi'))
          if (link.kind == SyncLinkKind.series) link.localKey,
      };
      final shared = (await services.catalog.syncSeries()).where(
        (series) => series.inLibrary && linked.contains(series.id),
      );
      return (library: library, server: shared.length);
    });

/// When to count again without a new status. A sync links series as it goes
/// while its status stays the same, so the counts follow it only by asking
/// again; only while a screen shows them, since the provider is autoDispose.
Duration? recountAfter(SyncStatus status) =>
    status is SyncInProgress ? const Duration(seconds: 5) : null;
