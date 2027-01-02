import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_collection_services.dart';
import '../../local_collection/data/local_download_queue.dart';
import '../data/suwayomi/suwayomi_backend.dart';
import '../data/suwayomi/suwayomi_identity.dart';
import '../data/suwayomi/suwayomi_sync_client.dart';
import '../data/sync_journal.dart';
import '../data/sync_state_store.dart';
import '../domain/sync_change.dart';
import 'placeholder_adopter.dart';
import 'server_chapter_pages.dart';
import 'server_mode.dart';
import 'sync_background.dart';
import 'sync_engine_provider.dart';

/// A chapter the server keeps for a Local series.
typedef ServerKeptChapter = ({
  String seriesId,
  String seriesTitle,
  String chapterId,
  String chapterTitle,
});

/// [chapters] as the queue saves them here, pages from the server.
Future<List<LocalDownloadRequest>> keptChapterRequests(
  LocalCollectionServices services,
  List<ServerKeptChapter> chapters,
) async {
  final sources = {
    for (final id in {for (final chapter in chapters) chapter.seriesId})
      id: (await services.catalog.find(id))?.source,
  };
  return [
    for (final chapter in chapters)
      LocalDownloadRequest(
        seriesId: chapter.seriesId,
        title: chapter.seriesTitle,
        chapterId: chapter.chapterId,
        chapterTitle: chapter.chapterTitle,
        pages: const [],
        source: sources[chapter.seriesId],
      ),
  ];
}

/// Disconnect (design 3.6, PR 17): the server keeps its chapters, and the
/// library here stays as it is. Only links, agreed state and queues go.
class SyncDisconnect {
  SyncDisconnect(this._ref);

  final Ref _ref;

  Future<LocalCollectionServices> _services() =>
      _ref.read(localCollectionServicesProvider.future);

  /// Chapters the server has downloaded for series here; null when it
  /// can't be reached.
  Future<List<ServerKeptChapter>?> serverChapters() async {
    // Known to be silent: the dialog opens at once instead of waiting for it.
    if (_ref.read(serverModeProvider.notifier).away) {
      // Signed out, it has nothing to offer, but it isn't out of reach.
      return _ref.read(serverAwayWatcherProvider).signInNeeded
          ? const []
          : null;
    }
    final pages = _ref.read(serverChapterPagesProvider);
    final baseUrl = await pages.baseUrl();
    if (baseUrl == null) return null;
    final services = await _services();
    final titles = {
      for (final series in await services.catalog.syncSeries())
        series.id: series.title,
    };
    final saved = {
      for (final series in await services.catalog.list())
        for (final chapter in series.chapters) (series.id, chapter.id),
    };
    final backend = SuwayomiBackend(
      _ref.read(suwayomiSyncClientProvider).at(baseUrl),
    );
    final links = [
      for (final link in await SyncJournal(services.catalog).links('suwayomi'))
        if (link.kind == SyncLinkKind.series) link,
    ];
    final kept = <ServerKeptChapter>[];
    // A thousand series one by one takes minutes; eight at a time keeps the
    // dialog short without crowding the server.
    const parallel = 8;
    for (var start = 0; start < links.length; start += parallel) {
      final batch = links.skip(start).take(parallel).toList();
      final chapters = await Future.wait([
        for (final link in batch) backend.chaptersOf(link.remoteId),
      ]);
      for (var i = 0; i < batch.length; i++) {
        final link = batch[i];
        for (final chapter in chapters[i]) {
          final id = kuchieLocatorId(chapter.url);
          if (!chapter.downloaded || saved.contains((link.localKey, id))) {
            continue;
          }
          kept.add((
            seriesId: link.localKey,
            seriesTitle: titles[link.localKey] ?? link.localKey,
            chapterId: id,
            chapterTitle: chapter.name.trim().isEmpty ? id : chapter.name,
          ));
        }
      }
    }
    return kept;
  }

  Future<void>? _disconnecting;

  /// Completes once a disconnect running in the background has finished.
  Future<void> get settled => _disconnecting ?? Future.value();

  /// Turns sync off and forgets the server. The screens show the Local
  /// library at once; the rest finishes behind them.
  Future<void> disconnect() => _disconnecting ??= _disconnect().whenComplete(
    () => _disconnecting = null,
  );

  Future<void> _disconnect() async {
    final leaving = _ref.read(syncLeavingProvider.notifier)..set(true);
    _ref.read(serverModeProvider.notifier).refresh();
    try {
      await _forget();
    } finally {
      leaving.set(false);
      _ref.read(serverModeProvider.notifier).refresh();
    }
  }

  Future<void> _forget() async {
    // A last cycle first: "Needs server" series whose extension is here now
    // become regular ones while the server can still say which is which.
    // It opens nothing, and stops waiting for series being opened now.
    try {
      final engine = _ref.read(syncEngineProvider)..opensSeries = false;
      if (engine.enabled) await engine.sync(manual: true);
    } catch (_) {
      // Unreachable: the adopter below and later ones try without it.
    }
    final services = await _services();
    final journal = SyncJournal(services.catalog);
    _ref.read(syncEngineProvider).cancel(keep: false);
    await journal.clearBackend('suwayomi');
    await journal.clearChanges();
    for (final transfer in await journal.transfers()) {
      await journal.removeTransfer(transfer.seriesId, transfer.chapterId);
    }
    services.catalog.journalEnabled = false;
    services.downloads.serverPages = null;
    await _ref.read(syncStateStoreProvider).forgetServer();
    try {
      await scheduleBackgroundSync(false);
    } catch (_) {
      // Nothing was scheduled.
    }
    _ref.invalidate(syncEngineProvider);
    // Back to the Local library, with what was kept on this iPhone.
    _ref.read(serverModeProvider.notifier).refresh();
    unawaited(_ref.read(placeholderAdopterProvider).run().catchError((_) => 0));
  }

  /// Queues [chapters] for saving here from the server, then disconnects
  /// once the queue has finished them; a relaunch resumes the wait.
  Future<void> saveThenDisconnect(List<ServerKeptChapter> chapters) async {
    final services = await _services();
    await services.downloads.enqueueAll(
      await keptChapterRequests(services, chapters),
    );
    await _ref.read(syncStateStoreProvider).setDisconnectAfterSaving();
    await finishPendingDisconnect();
  }

  /// Disconnects once Save everything has left the queue.
  Future<void> finishPendingDisconnect() async {
    if (!_ref.read(syncStateStoreProvider).disconnectAfterSaving) return;
    final queue = (await _services()).downloads;
    if (!queue.running) return disconnect();
    final done = Completer<void>();
    void check() {
      if (!queue.running && !done.isCompleted) done.complete();
    }

    queue.addListener(check);
    try {
      await done.future;
    } finally {
      queue.removeListener(check);
    }
    await disconnect();
  }
}

final syncDisconnectProvider = Provider<SyncDisconnect>(SyncDisconnect.new);
