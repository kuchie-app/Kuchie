import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/db_keys.dart';
import '../../../global_providers/global_providers.dart';
import '../../../routes/router_config.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../browse_center/presentation/source/controller/source_controller.dart';
import '../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../sync/controller/placeholder_adopter.dart';
import '../../sync/controller/server_chapter_pages.dart';
import '../../sync/controller/sync_controller.dart';
import '../../sync/controller/sync_disconnect.dart';
import '../../sync/controller/sync_scheduler.dart';
import '../../sync/domain/sync_status.dart';
import '../data/local_backups.dart';
import '../data/local_catalog.dart';
import '../data/local_collection_providers.dart';
import '../data/local_collection_services.dart';
import '../data/local_cover_keeper.dart';
import '../data/local_cover_thumbnail.dart';
import '../data/local_history_bridge.dart';
import '../data/local_library_bridge.dart';
import '../data/local_reading_stats.dart';
import '../data/local_sources.dart';
import '../data/local_updates_bridge.dart';
import 'local_cloudflare_prompt.dart';
import 'local_source_actions.dart';
import 'local_ui.dart';

/// Local mode's work behind the shared screens: binds the Library's actions
/// to this iPhone's catalog, keeps the screens current as the catalog
/// changes, and starts sync, backups and the extension runtime. It wraps the
/// main shell, as the Local home did.
const _coversShrunkKey = 'local.coversShrunk.v1';

class LocalModeHost extends ConsumerStatefulWidget {
  const LocalModeHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LocalModeHost> createState() => _LocalModeHostState();
}

class _LocalModeHostState extends ConsumerState<LocalModeHost> {
  LocalCollectionServices? _bound;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    // Sync runs on its own from here: on opening, when the network comes
    // back and after reading. A finished cycle shows what it pulled.
    ref.read(syncSchedulerProvider).start();
    // Disconnected, "Needs server" series whose extension is here become
    // regular ones; the library reloads whenever that happens.
    final adopter = ref.read(placeholderAdopterProvider);
    _adopter = adopter;
    adopter.adoptions.addListener(_refresh);
    unawaited(adopter.run().catchError((Object _) => 0));
    unawaited(
      ref
          .read(syncDisconnectProvider)
          .finishPendingDisconnect()
          .catchError((Object _) {}),
    );
    ref.listenManual(
      syncControllerProvider.select((overview) => overview.status),
      (previous, next) {
        if (previous is SyncInProgress && next is! SyncInProgress) _refresh();
      },
    );
    // History shows each title's reading time.
    unawaited(
      LocalReadingStats.instance.load().then((_) {
        if (mounted) ref.invalidate(localHistoryIndexProvider);
      }),
    );
    unawaited(
      ref.read(localCollectionServicesProvider.future).then((services) {
        if (mounted) _bind(services);
      }, onError: (Object _) {}),
    );
  }

  @override
  void dispose() {
    _adopter?.adoptions.removeListener(_refresh);
    unawaited(_coverAdded?.cancel());
    _coverRepaint?.cancel();
    _pendingRefresh?.cancel();
    _bound?.downloads.completed.removeListener(_refresh);
    _bound?.downloads.onSaved = null;
    super.dispose();
  }

  StreamSubscription<void>? _coverAdded;
  Timer? _coverRepaint;
  PlaceholderAdopter? _adopter;

  void _bind(LocalCollectionServices services) {
    if (identical(_bound, services)) return;
    _bound?.downloads.completed.removeListener(_refresh);
    _bound?.downloads.onSaved = null;
    _bound = services;
    // The Library screens, shared with Server mode, open series here.
    final actions = ref.read(localLibraryActionsProvider);
    actions.downloadSeries = (series) =>
        enqueueLocalSeriesDownloads(services, series);
    actions.changed = _refresh;
    actions.importManga = () => unawaited(_import(services.catalog));
    // Updates checks every source for new chapters.
    actions.clearHistory = ({seriesId, since}) async {
      await services.catalog.clearHistory(seriesId: seriesId, since: since);
      _refresh();
    };
    actions.downloadChapters = (ids) async {
      final registry = ref.read(localChapterRegistryProvider);
      var failed = 0;
      for (final id in ids) {
        final chapter = registry[id];
        if (chapter == null) {
          failed++;
          continue;
        }
        try {
          await enqueueLocalChapterRef(services, chapter);
        } catch (_) {
          failed++;
        }
      }
      return failed;
    };
    actions.trustExtension = (extension) async {
      final context = rootNavigatorKey.currentContext ?? this.context;
      if (!context.mounted) return false;
      return localConfirm(
        context,
        localText(context, 'Untrusted extension', 'Ekstensi tidak tepercaya'),
        switch (extension) {
          LocalSourceUntrustedException(
            :final name,
            :final version,
            :final signer,
            :final store?,
          ) =>
            localText(
              context,
              '$name $version is not signed by the key $store publishes. '
                  'Install it only if you trust its author.\n\n'
                  'Signer: $signer',
              '$name $version tidak ditandatangani dengan kunci yang '
                  'diterbitkan $store. Pasang hanya jika Anda memercayai '
                  'pembuatnya.\n\nPenanda tangan: $signer',
            ),
          LocalSourceUntrustedException(
            :final name,
            :final version,
            :final signer,
          ) =>
            localText(
              context,
              '$name $version is not signed by any of your stores. Install '
                  'it only if you trust its author.\n\nSigner: $signer',
              '$name $version tidak ditandatangani oleh store mana pun milik '
                  'Anda. Pasang hanya jika Anda memercayai pembuatnya.\n\n'
                  'Penanda tangan: $signer',
            ),
        },
      );
    };
    actions.checkUpdates = ([categoryId]) {
      const UpdatesRoute().go(rootNavigatorKey.currentContext ?? context);
      unawaited(
        ref
            .read(localUpdatesProvider.notifier)
            .check(force: true, categoryId: categoryId),
      );
    };
    // Covers sync keeps arrive one by one; repaint at most once a second.
    unawaited(_coverAdded?.cancel());
    _coverAdded = services.catalog.keptCoverAdded.listen((_) {
      _coverRepaint ??= Timer(const Duration(seconds: 1), () {
        _coverRepaint = null;
        // Only the covers repaint; the Library index stays as it is.
        if (mounted) ref.read(localCoverEpochProvider.notifier).state++;
      });
    });
    // Save to iPhone takes a chapter the sync server has from there.
    services.downloads.serverPages = ref.read(
      currentServerChapterPagesProvider,
    );
    // Lists read kept covers from memory; repaint once they are known.
    unawaited(
      services.catalog.loadKeptCovers().then((_) {
        if (mounted) ref.read(localCoverEpochProvider.notifier).state++;
      }),
    );
    services.downloads.completed.addListener(_refresh);
    // A finished chapter ticks off at once on an open series page.
    services.downloads.onSaved = (request) {
      final chapters = mangaChapterListProvider(
        mangaId: localLibraryId(request.seriesId),
      );
      if (!mounted || !ref.read(chapters.exists)) return;
      ref
          .read(chapters.notifier)
          .markDownloaded(
            localChapterNumber(request.seriesId, request.chapterId),
          );
    };
    unawaited(_warmUpRuntime(services));
    unawaited(_seedSourceLanguages(services));
    // Scheduled backups run when Kuchie opens, as iOS gives no timer.
    unawaited(
      LocalBackups.instance
          .runIfDue(services.catalog)
          .catchError((Object _) {}),
    );
  }

  /// Browse lists sources in the languages chosen in Local mode's own
  /// Browse, or those of the installed sources, until changed there.
  Future<void> _seedSourceLanguages(LocalCollectionServices services) async {
    final preferences = ref.read(sharedPreferencesProvider);
    // Only until the reader picks languages in Browse themself; the
    // untouched default counts as not picked.
    final defaults = [
      for (final code in DBKeys.sourceLanguageFilter.initial as List) '$code',
    ];

    final saved = preferences.getStringList(DBKeys.sourceLanguageFilter.name);
    if (saved != null &&
        !(saved.length == defaults.length &&
            saved.toSet().containsAll(defaults))) {
      return;
    }
    final chosen = preferences.getStringList('localBrowseLanguages');
    final languages =
        chosen ??
        [
          // A multi-language extension's own language is "all", so this
          // names only the languages the reader installed sources for.
          for (final extension in await services.sources.extensions())
            if (extension.enabled) extension.packageLanguage,
        ];
    if (!mounted) return;
    ref
        .read(sourceLanguageFilterProvider.notifier)
        .update({...defaults, ...languages}.toList());
  }

  /// Boots the extension runtime after launch and loads the extensions behind
  /// the latest History entries, as the server app keeps its server running.
  Future<void> _warmUpRuntime(LocalCollectionServices services) async {
    // Let the first screen settle before the interpreter competes for CPU.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    try {
      await services.sources.warmUpRuntime();
      final reads = await services.catalog.remoteHistory();
      await services.sources.preloadRuntimeSources([
        for (final read in reads.take(20)) ?read.source?.sourceId,
      ]);
    } on Exception {
      // Opening a source reports runtime problems.
    }
    // Library series that never got a cover ask their source for it; the
    // Library repaints as each arrives.
    try {
      final missing = await localCoversToAsk(
        await localSeriesMissingCovers(services.catalog),
        File(
          '${services.catalog.sourceCoverDirectory.parent.parent.path}/cover-attempts.json',
        ),
      );
      if (missing.isNotEmpty && mounted) {
        await fillMissingLocalCovers(
          services,
          missing,
          stopped: () => !mounted,
        );
      }
    } on Exception {
      // The placeholder stays until the next launch.
    }
    // Covers kept before they were saved small shrink once, in the
    // background; new ones are saved small.
    final preferences = ref.read(sharedPreferencesProvider);
    if (!mounted || (preferences.getBool(_coversShrunkKey) ?? false)) return;
    await shrinkCoverFolder(
      services.catalog.sourceCoverDirectory,
      stopped: () => !mounted,
    );
    if (mounted) await preferences.setBool(_coversShrunkKey, true);
  }

  Timer? _pendingRefresh;

  /// Reloads the shared screens once for a burst of changes (a batch of
  /// downloads finishing), rather than once per change.
  void _refresh() {
    if (!mounted) return;
    _pendingRefresh ??= Timer(const Duration(milliseconds: 250), () {
      _pendingRefresh = null;
      if (!mounted) return;
      // The shared screens read the catalog through bridges.
      ref.invalidate(localLibraryIndexProvider);
      ref.invalidate(localHistoryIndexProvider);
      // Open series pages show saved chapters and marks as they change.
      ref.invalidate(mangaChapterListProvider);
    });
  }

  Future<void> _import(LocalCatalog catalog) async {
    if (_importing) return;
    _importing = true;
    try {
      if (await _importManga(context, catalog) && mounted) {
        _refresh();
        _showImportSuccess(context);
      }
    } catch (error) {
      if (mounted) localFailure(context, error);
    } finally {
      _importing = false;
    }
  }

  @override
  Widget build(BuildContext context) =>
      LocalCloudflarePromptHost(child: widget.child);
}

Future<bool> _importManga(
  BuildContext context,
  LocalCatalog catalog, {
  String? seriesId,
}) async {
  // The Darwin picker imports both types as copies, so Files providers retain
  // ownership of the originals and no security-scoped bookmark is needed.
  final paths = await FilePicker.pickFileAndDirectoryPaths();
  if (paths.isEmpty || !context.mounted) return false;
  for (final path in paths) {
    if (await FileSystemEntity.type(path) == FileSystemEntityType.directory) {
      await catalog.importFolder(Directory(path), seriesId: seriesId);
    } else {
      await catalog.importArchive(File(path), seriesId: seriesId);
    }
  }
  return true;
}

void _showImportSuccess(BuildContext context) {
  showAppNotice(localText(context, 'Import complete.', 'Impor selesai.'));
}
