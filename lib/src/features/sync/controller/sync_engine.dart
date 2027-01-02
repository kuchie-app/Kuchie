import 'dart:async';
import 'dart:math' as math;

import '../../local_collection/data/local_catalog.dart';
import '../../local_collection/data/local_collection_services.dart';
import '../../local_collection/data/local_series_reader_meta.dart';
import '../../manga_book/domain/manga/manga_edits.dart';
import '../../manga_book/domain/manga/source_group.dart';
import '../data/suwayomi/suwayomi_identity.dart';
import '../data/suwayomi/suwayomi_reachability.dart';
import '../data/sync_backend.dart';
import '../data/sync_journal.dart';
import '../data/sync_state_store.dart';
import '../domain/merge_rules.dart';
import '../domain/sync_change.dart';
import '../domain/sync_meta_keys.dart';
import '../domain/sync_method.dart';
import '../domain/sync_records.dart';
import '../domain/sync_status.dart';

// One sync cycle (design 4.3): preflight, pull, map, merge, apply here,
// push, commit. The base in `sync_base` is the truth about what both sides
// agreed on; the outbox only says where to look between full comparisons.

/// A Mihon extension on this iPhone, as the engine needs it to add a series
/// the server has.
class SyncLocalSource {
  const SyncLocalSource({
    required this.id,
    required this.catalogOrigin,
    required this.name,
  });

  /// `<package>:<source id>`.
  final String id;
  final Uri catalogOrigin;
  final String name;
}

/// What one cycle did.
class SyncReport {
  const SyncReport(
    this.outcome, {
    this.pulled = 0,
    this.pushed = 0,
    this.seriesErrors = const {},
    this.notReadableHere = 0,
    this.error,
  });

  final SyncOutcome outcome;

  /// Writes applied to this iPhone and sent to the server.
  final int pulled;
  final int pushed;

  /// Local series id → why it did not sync; retried next cycle.
  final Map<String, SyncSeriesError> seriesErrors;

  /// Server series no extension here reads: in the library as "Needs
  /// server", read through it.
  final int notReadableHere;
  final Object? error;

  @override
  String toString() =>
      'SyncReport(${outcome.name}, pulled: $pulled, pushed: $pushed, '
      'errors: $seriesErrors, error: $error)';
}

enum SyncOutcome {
  synced,

  /// Sync is off, or waiting out a backoff.
  skipped,
  unreachable,
  actionNeeded,
  failed,

  /// Stopped when the app went to the background. What was sent and what came
  /// in is kept.
  cancelled,
}

enum SyncSeriesError {
  /// The server has no manga for it and could not make one: it lacks the
  /// extension, or a regular user's restore did nothing (spike S4b) and the
  /// source search missed.
  notOnServer,

  /// A request for it failed; it goes again next cycle.
  requestFailed,

  /// The cycle ended before its turn; the next one goes on here.
  interrupted,
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class SyncEngine {
  SyncEngine({
    required Future<LocalCatalog> Function() catalog,
    required SyncStateStore store,
    required Future<SuwayomiReachability> Function() probe,
    required SyncBackend Function(String baseUrl) backendAt,
    required Future<Map<String, SyncLocalSource>> Function() localSources,
    required Future<String> Function(String baseUrl) ensureServerIdentity,
    this.readerMeta,
    this.onNewSeries,
    DateTime Function()? clock,
    this.onStatus,
    this.batchSize = 50,
    this.openFor = const Duration(seconds: 15),
  }) : _catalog = catalog,
       _store = store,
       _probe = probe,
       _backendAt = backendAt,
       _localSources = localSources,
       _ensureServerIdentity = ensureServerIdentity,
       _clock = clock ?? (() => DateTime.now().toUtc());

  final Future<LocalCatalog> Function() _catalog;
  final SyncStateStore _store;
  final Future<SuwayomiReachability> Function() _probe;
  final SyncBackend Function(String baseUrl) _backendAt;
  final Future<Map<String, SyncLocalSource>> Function() _localSources;
  final Future<String> Function(String baseUrl) _ensureServerIdentity;

  /// Per-series reader settings; without it they don't sync.
  final LocalSeriesReaderMeta? readerMeta;

  /// Told the series a cycle added to this iPhone from [baseUrl], with the
  /// server's thumbnail path, so their covers can be fetched.
  final void Function(
    String baseUrl,
    List<({String seriesId, String thumbnailUrl})> series,
  )?
  onNewSeries;
  final DateTime Function() _clock;

  /// Told each status a cycle passes through; the Sync controller listens.
  void Function(SyncStatus status)? onStatus;

  /// Told each finished cycle's report; the Sync controller refreshes the
  /// server's library screens when the cycle changed the server.
  void Function(SyncReport report)? onCycleEnd;
  final int batchSize;

  /// How long one cycle asks sources for series the server never opened. A
  /// slow site would hold back everyone's reading; the rest follow in the
  /// next cycles.
  final Duration openFor;

  /// Whether the server is told to open series at all; off for the last
  /// cycle before disconnecting, which nobody should wait for. Turning it
  /// off also stops waiting for the series the server is opening now.
  bool get opensSeries => _opensSeries;
  set opensSeries(bool value) {
    _opensSeries = value;
    if (!value && !_stopOpening.isCompleted) _stopOpening.complete();
    if (value && _stopOpening.isCompleted) _stopOpening = Completer();
  }

  bool _opensSeries = true;
  var _stopOpening = Completer<void>();

  /// Series the last cycle had no time to open.
  final _toOpen = <String>{};

  /// Waits after the server could not be reached, in order (design 3.8).
  static const backoff = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(minutes: 60),
  ];

  /// Chapter lists asked for at once on a full pass.
  static const parallelRequests = 6;

  /// How often an automatic cycle compares every chapter, not just recent
  /// reads.
  static const fullSyncEvery = Duration(hours: 24);

  Future<SyncReport>? _running;
  bool _rerun = false;
  bool _rerunManual = false;

  /// One per cycle, completed when it is stopped.
  var _stopped = Completer<void>();
  bool get _cancelled => _stopped.isCompleted;
  bool _dropped = false;
  int _failures = 0;
  DateTime? _retryAt;

  bool get isRunning => _running != null;

  /// The cycle running now, if any.
  Future<SyncReport>? get running => _running;

  /// The server answers again: the wait its silence set is over.
  void forgetFailures() {
    _failures = 0;
    _retryAt = null;
  }

  /// Whether a server is connected: a sync method is on, or a server was
  /// just connected and waits for its first sync. Paused or not.
  bool get connected =>
      _store.method == SyncMethod.suwayomi || _store.connectChoice != null;

  /// Whether sync runs: connected and not paused by the reader. Everything
  /// that talks to the server checks this.
  bool get enabled => connected && !_store.paused;

  /// Runs a cycle, or marks one more after the running one. [manual] skips
  /// the backoff and compares every chapter.
  Future<SyncReport> sync({bool manual = false}) {
    if (_running case final running?) {
      _rerun = true;
      _rerunManual |= manual;
      return running;
    }
    _stopped = Completer();
    _dropped = false;
    final run = _loop(manual);
    _running = run;
    return run.whenComplete(() => _running = null).then((report) {
      // Only after a cycle that reached the server, or this never ends.
      if (report.outcome == SyncOutcome.synced &&
          _toOpen.isNotEmpty &&
          opensSeries &&
          !_cancelled) {
        unawaited(sync());
      }
      return report;
    });
  }

  /// Turns the outbox on while sync is on, so changes made before the next
  /// cycle are not missed.
  Future<void> prepare() async {
    // Paused too: changes made meanwhile go out when sync is back on.
    if (connected) (await _catalog()).journalEnabled = true;
  }

  /// Stops the running cycle: it asks the server for nothing more, keeps what
  /// came in and leaves the rest for the next one. A sync asked for after this
  /// follows as soon as it ended. Without [keep] nothing more is written.
  void cancel({bool keep = true}) {
    if (!_cancelled) _stopped.complete();
    _dropped = !keep;
    _rerun = _rerunManual = false;
  }

  Future<SyncReport> _loop(bool manual) async {
    var report = await _guarded(manual);
    while (_rerun &&
        (report.outcome == SyncOutcome.synced ||
            report.outcome == SyncOutcome.cancelled)) {
      _stopped = Completer();
      _rerun = _dropped = false;
      final rerunManual = _rerunManual;
      _rerunManual = false;
      report = await _guarded(rerunManual);
    }
    _rerun = false;
    _rerunManual = false;
    return report;
  }

  Future<SyncReport> _guarded(bool manual) async {
    if (!enabled) {
      onStatus?.call(const SyncOff());
      return const SyncReport(SyncOutcome.skipped);
    }
    // The reader chose not to keep the library on this iPhone: the server's
    // screens show it, and nothing is copied here.
    if (!_store.keeps(KeepOnIphone.library)) {
      // Connected all the same: the Sync page and icon follow the status.
      onStatus?.call(SyncIdle(lastSuccessAt: _store.lastSuccessAt));
      return const SyncReport(SyncOutcome.skipped);
    }
    final now = _clock();
    if (!manual && _retryAt != null && now.isBefore(_retryAt!)) {
      return const SyncReport(SyncOutcome.skipped);
    }
    onStatus?.call(const SyncInProgress());
    final report = await _attempt(manual);
    try {
      await _record(report);
    } catch (_) {
      // The log is for reading later; a full disk must not fail the sync.
    }
    onCycleEnd?.call(report);
    return report;
  }

  Future<SyncReport> _attempt(bool manual) async {
    try {
      final report = await _cycle(manual);
      if (report.outcome == SyncOutcome.synced) {
        _failures = 0;
        _retryAt = null;
      }
      return report;
    } on _Cancelled {
      onStatus?.call(await _restingStatus());
      return const SyncReport(SyncOutcome.cancelled);
    } catch (error) {
      if (isSyncAuthFailure(error)) {
        onStatus?.call(const SyncActionNeeded(SyncActionReason.loginExpired));
        return SyncReport(SyncOutcome.actionNeeded, error: error);
      }
      await _store.recordError('$error');
      _scheduleRetry();
      onStatus?.call(await _waitingStatus());
      return SyncReport(
        isSyncConnectionError(error)
            ? SyncOutcome.unreachable
            : SyncOutcome.failed,
        error: error,
      );
    }
  }

  /// Adds [report] to the sync log.
  Future<void> _record(SyncReport report) async {
    await _store.appendLog(
      SyncLogEntry(
        at: _clock(),
        outcome: report.outcome.name,
        pulled: report.pulled,
        pushed: report.pushed,
        seriesErrors: report.seriesErrors.length,
        serverOnly: report.notReadableHere,
        message: report.error == null ? null : '${report.error}',
      ),
    );
  }

  void _scheduleRetry() {
    final wait = backoff[math.min(_failures, backoff.length - 1)];
    _failures++;
    _retryAt = _clock().add(wait);
  }

  /// Changes waiting to be sent. Those of series that could not sync wait for
  /// that series instead: the Suwayomi page lists them.
  Future<int> _pendingCount() async {
    final catalog = await _catalog();
    final held = {
      for (final MapEntry(:key, :value) in _store.seriesErrors.entries)
        if (value != SyncSeriesError.interrupted.name) key,
    };
    final journal = SyncJournal(catalog);
    final changes = await journal.coalesced();
    // Imported files stay on this device: nothing of theirs waits.
    held.addAll(
      await journal.onlyHere({...changes.map(syncChangeSeries).nonNulls}),
    );
    return changes
        .where((change) => !held.contains(syncChangeSeries(change)))
        .length;
  }

  Future<SyncStatus> _waitingStatus() async => SyncWaitingForServer(
    lastSuccessAt: _store.lastSuccessAt,
    pending: await _pendingCount(),
  );

  Future<SyncStatus> _restingStatus() async {
    final pending = await _pendingCount();
    return pending > 0
        ? SyncPending(pending)
        : SyncIdle(lastSuccessAt: _store.lastSuccessAt);
  }

  void _checkDropped() {
    if (_dropped) throw const _Cancelled();
  }

  Future<SyncReport> _cycle(bool manual) async {
    final catalog = await _catalog();
    catalog.journalEnabled = true;
    final journal = SyncJournal(catalog);

    // 1. Preflight.
    final reachability = await _probe();
    switch (reachability) {
      case SuwayomiUnreachable(:final lastError):
        _scheduleRetry();
        onStatus?.call(await _waitingStatus());
        return SyncReport(SyncOutcome.unreachable, error: lastError);
      case SuwayomiAuthFailed():
        onStatus?.call(const SyncActionNeeded(SyncActionReason.loginExpired));
        return const SyncReport(SyncOutcome.actionNeeded);
      case SuwayomiIdentityChanged():
        onStatus?.call(const SyncActionNeeded(SyncActionReason.serverChanged));
        return const SyncReport(SyncOutcome.actionNeeded);
      case SuwayomiReachable():
    }
    final baseUrl = reachability.baseUrl;
    // The probe may have been built before the identity was saved.
    if (_store.serverIdentity case final expected?
        when reachability.serverIdentity != expected) {
      onStatus?.call(const SyncActionNeeded(SyncActionReason.serverChanged));
      return const SyncReport(SyncOutcome.actionNeeded);
    }
    if (_store.serverIdentity == null) {
      await _store.setServerIdentity(
        reachability.serverIdentity ?? await _ensureServerIdentity(baseUrl),
      );
    }
    final backend = _backendAt(baseUrl);
    final run = _Cycle(
      engine: this,
      catalog: catalog,
      journal: journal,
      backend: backend,
      manual: manual,
      baseUrl: baseUrl,
    );
    final report = await run.run();
    final now = _clock();
    final whole = report.outcome == SyncOutcome.synced;
    // Why series did not sync, for Needs attention and the next cycle.
    if (whole || report.seriesErrors.isNotEmpty) {
      await _store.setSeriesErrors({
        for (final MapEntry(:key, :value) in report.seriesErrors.entries)
          key: value.name,
      });
    }
    // Broken off, it leaves the time of the last whole one: that tells what
    // was read since. A first one is over, though: starting it again would
    // drop what was added here meanwhile. Only this iPhone's library as the
    // choice starts again, as the server isn't like it yet.
    if (whole || (run.firstSync && run.choice != ConnectChoice.useLocal)) {
      await _store.recordSuccess(now);
    }
    if (run.thorough) await _store.setLastFullSyncAt(now);
    if (run.cursor case final cursor?) await _store.setChapterCursor(cursor);
    if (_store.method != SyncMethod.suwayomi) {
      await _store.setMethod(SyncMethod.suwayomi);
    }
    if (!whole && report.outcome != SyncOutcome.cancelled) {
      await _store.recordError('${report.error}');
      _scheduleRetry();
      onStatus?.call(await _waitingStatus());
      return report;
    }
    onStatus?.call(await _restingStatus());
    return report;
  }
}

/// A linked pair and what this cycle knows of each side.
class _Pair {
  _Pair({
    required this.localId,
    required this.remoteId,
    this.local,
    this.remote,
    this.newSource,
  });

  final String localId;
  final String remoteId;
  LocalSyncSeries? local;
  RemoteSeries? remote;

  /// Set for a series the server has and this iPhone doesn't yet.
  LocalSeriesSource? newSource;

  /// Server chapters pulled this cycle, and whether they are all of them.
  List<RemoteChapter> chapters = const [];
  bool allChapters = false;

  String get title => local?.title ?? remote?.title ?? localId;
  LocalSeriesSource? get source => local?.source ?? newSource;
}

LocalSeriesSource _serverOnlySource(
  RemoteSeries series, [
  LocalSeriesSource? current,
]) {
  final source = LocalSeriesSource(
    sourceId: serverOnlySourceId,
    mangaId: series.id,
    locator: serverOnlyLocator(series.sourceId, series.url),
    cover: current?.cover,
    genres: current?.genres ?? const [],
    sourceName: series.sourceName,
    webUrl: Uri.tryParse(series.webUrl ?? ''),
  );
  // As the catalog reads it back, so an unchanged series compares equal.
  return LocalSeriesSource.fromJson(source.toJson()) ?? source;
}

class _ChapterPush {
  const _ChapterPush(this.pair, this.chapter, this.key);

  final _Pair pair;
  final RemoteChapter chapter;
  final String key;
}

class _Cycle {
  _Cycle({
    required this.engine,
    required this.catalog,
    required this.journal,
    required this.backend,
    required this.manual,
    required this.baseUrl,
  });

  final String baseUrl;
  final SyncEngine engine;
  final LocalCatalog catalog;
  final SyncJournal journal;
  final SyncBackend backend;
  final bool manual;

  SyncStateStore get store => engine._store;

  late final bool firstSync = store.lastSuccessAt == null;
  late final ConnectChoice choice = firstSync
      ? store.connectChoice ?? ConnectChoice.merge
      : ConnectChoice.merge;

  /// Asked for by hand, or the daily comparison.
  late final bool thorough =
      manual ||
      switch (store.lastFullSyncAt) {
        final at? => engine._clock().difference(at) >= SyncEngine.fullSyncEvery,
        null => true,
      };
  late final bool full = thorough || firstSync || store.chapterCursor == null;

  /// Server seconds of the newest read seen, for the next incremental pull.
  int? cursor;

  final _errors = <String, SyncSeriesError>{};
  var _pulled = 0;
  var _pushed = 0;

  String get _key => backend.key;

  /// The error that showed the server had gone silent in this cycle. What
  /// came in before it is kept, and the rest left for the next cycle.
  Object? _silence;
  Future<SuwayomiReachability>? _probing;

  /// Whether the server went silent or Kuchie was left: nothing more is asked
  /// in this cycle.
  bool get _brokenOff => _silence != null || engine._cancelled;

  /// What [request] brings, or null when Kuchie is left first: the system may
  /// give what came in only seconds to be written.
  Future<T?> _unlessLeft<T extends Object>(Future<T> request) =>
      Future.any<T?>([request, engine._stopped.future.then((_) => null)]);

  /// The answer to [request], or null once the cycle was broken off.
  Future<T?> _unlessBrokenOff<T extends Object>(
    Future<T> Function() request,
  ) async {
    if (_brokenOff) return null;
    try {
      return await request();
    } catch (error) {
      if (await _wentSilent(error)) return null;
      rethrow;
    }
  }

  /// Whether [error] came from the server going silent, or answering at its
  /// other address now, not from one series: every request left would fail
  /// the same way. So it does from the system closing the connections of an
  /// app that was left.
  Future<bool> _wentSilent(Object error) async {
    if (!isSyncConnectionError(error)) return false;
    if (engine._cancelled) return true;
    if (_silence == null) {
      final answer = await (_probing ??= engine._probe().whenComplete(
        () => _probing = null,
      ));
      if (answer is! SuwayomiReachable || answer.baseUrl != baseUrl) {
        _silence ??= error;
      }
    }
    return _silence != null;
  }

  void _seen(DateTime? readAt) {
    if (readAt == null) return;
    final seconds = readAt.millisecondsSinceEpoch ~/ 1000;
    cursor = math.max(cursor ?? store.chapterCursor ?? 0, seconds);
  }

  /// "Needs server" series are stored under their server's manga id. One kept
  /// from another server moves to the id this one gives the same manga, or
  /// aside when this one gives its id to a different manga; otherwise the two
  /// would share a title, categories and reading. Returns whether any moved.
  Future<bool> _settlePlaceholders(
    List<LocalSyncSeries> localSeries,
    List<SyncLink> links,
    List<RemoteSeries> remoteLibrary,
    Map<String, SyncLocalSource> sources,
  ) async {
    final linked = {
      for (final link in links)
        if (link.kind == SyncLinkKind.series) ...[link.localKey, link.remoteId],
    };
    final placeholders = [
      for (final series in localSeries)
        if (isServerOnlySeriesId(series.id) && !linked.contains(series.id))
          series,
    ];
    if (placeholders.isEmpty) return false;
    final urlById = <String, (String, String)>{};
    final idByUrl = <(String, String), String>{};
    for (final series in remoteLibrary) {
      if (linked.contains(series.id) || sources.containsKey(series.sourceId)) {
        continue;
      }
      final id = serverOnlySeriesId(series.id);
      urlById[id] = (series.sourceId, series.url);
      idByUrl[(series.sourceId, series.url)] = id;
    }
    final moves = <(LocalSyncSeries, String)>[];
    for (final series in placeholders) {
      final locator = series.source?.locator;
      if (locator == null) continue;
      final (:sourceId, :url) = parseServerOnlyLocator(locator);
      final here = urlById[series.id];
      // Series made before Kuchie 2.1.1 have only the URL.
      if (here != null &&
          here.$2 == url &&
          (sourceId == null || here.$1 == sourceId)) {
        continue;
      }
      if (sourceId == null ? null : idByUrl[(sourceId, url)] case final id?) {
        moves.add((series, id));
      } else if (here != null) {
        moves.add((series, keptServerOnlySeriesId(locator)));
      }
    }
    if (moves.isEmpty) return false;
    Future<void> move(LocalSyncSeries series, String from, String to) async {
      await catalog.adoptSyncPlaceholder(
        from,
        seriesId: to,
        source: series.source!,
      );
      if (engine.readerMeta case final readerMeta?) {
        final values = readerMeta.read(from);
        if (values.isEmpty) return;
        await readerMeta.replaceSynced(to, {
          for (final MapEntry(:key, :value) in values.entries) key: '$value',
        });
        await readerMeta.replaceSynced(from, const {});
      }
    }

    // Two may trade ids: those in the way step aside first.
    final targets = {for (final (_, to) in moves) to};
    for (final (series, to) in moves) {
      final aside = keptServerOnlySeriesId(series.source!.locator);
      final steps = targets.contains(series.id) && to != aside;
      if (steps || to == aside) await move(series, series.id, aside);
    }
    for (final (series, to) in moves) {
      final aside = keptServerOnlySeriesId(series.source!.locator);
      if (to == aside) continue;
      await move(series, targets.contains(series.id) ? aside : series.id, to);
    }
    return true;
  }

  Future<SyncReport> run() async {
    final changes = await journal.coalesced();
    final lastSeq = changes.map((change) => change.seq).fold(0, math.max);
    final changedAt = <String, DateTime>{
      for (final change in changes)
        if (change.kind == SyncRecordKind.series ||
            change.kind == SyncRecordKind.membership)
          change.key: change.changedAt,
    };
    final changedHere = {
      for (final change in changes)
        if (change.kind == SyncRecordKind.chapterState) change.key,
    };
    final changedChapters = <String>{
      for (final change in changes)
        if (change.kind == SyncRecordKind.chapterState)
          if (parseChapterStateKey(change.key) case (final seriesId, _))
            seriesId,
    };

    // 2. Pull. One request at a time, so an Unauthorized answer reaches
    // the auth check as itself.
    final remoteLibrary = await backend.library();
    final remoteCategories = await backend.categories();
    var localSeries = await catalog.syncSeries();
    final sources = await engine._localSources();
    final links = await journal.links(_key);
    if (await _settlePlaceholders(localSeries, links, remoteLibrary, sources)) {
      localSeries = await catalog.syncSeries();
    }
    engine._checkDropped();

    // 3. Map.
    final localById = {for (final series in localSeries) series.id: series};
    final remoteById = {for (final series in remoteLibrary) series.id: series};
    final remoteByUrl = {
      for (final series in remoteLibrary) (series.sourceId, series.url): series,
    };
    final pairs = <String, _Pair>{};
    final linkedRemote = <String>{};
    final retired = <String>[];
    for (final link in links) {
      if (link.kind != SyncLinkKind.series) continue;
      // A "Needs server" series whose extension is here now becomes the
      // real Mihon series below; the server keeps its reading state.
      final linkedRemoteSeries = remoteById[link.remoteId];
      if (isServerOnlySeriesId(link.localKey) &&
          linkedRemoteSeries != null &&
          sources.containsKey(linkedRemoteSeries.sourceId)) {
        retired.add(link.localKey);
        continue;
      }
      pairs[link.localKey] = _Pair(
        localId: link.localKey,
        remoteId: link.remoteId,
        local: localById[link.localKey],
        remote: remoteById[link.remoteId],
      );
      linkedRemote.add(link.remoteId);
    }
    final newLinks = <_Pair>[];
    final lookups = <(LocalSyncSeries, String sourceId, String url)>[];
    final dropLocal = <LocalSyncSeries>[];
    for (final series in localSeries) {
      if (!series.inLibrary || pairs.containsKey(series.id)) continue;
      final source = series.source;
      final key = source == null
          ? null
          : suwayomiKeyOf(
              sourceId: source.sourceId,
              mangaId: source.mangaId,
              locator: source.locator,
            );
      // Imports and Kuchie repo sources stay on this iPhone.
      if (key == null) continue;
      final (:sourceId, :url) = key;
      final match = remoteByUrl[(sourceId, url)];
      if (match != null && linkedRemote.add(match.id)) {
        newLinks.add(
          _Pair(
            localId: series.id,
            remoteId: match.id,
            local: series,
            remote: match,
          ),
        );
      } else if (firstSync && choice == ConnectChoice.useServer) {
        dropLocal.add(series);
      } else {
        lookups.add((series, sourceId, url));
      }
    }
    final dropRemote = <String>[];
    for (final series in remoteLibrary) {
      if (linkedRemote.contains(series.id)) continue;
      final source = sources[series.sourceId];
      if (source == null) {
        final kept = localById[serverOnlySeriesId(series.id)];
        if (firstSync &&
            choice == ConnectChoice.useLocal &&
            !(kept?.inLibrary ?? false)) {
          dropRemote.add(series.id);
          continue;
        }
        // No extension here: the series still joins the library, read
        // through the server ("Needs server", design 3.5).
        linkedRemote.add(series.id);
        newLinks.add(
          _Pair(
            localId: serverOnlySeriesId(series.id),
            remoteId: series.id,
            local: kept,
            remote: series,
            newSource: _serverOnlySource(series),
          ),
        );
        continue;
      }
      final mangaId = kuchieLocatorId(series.url);
      final localId = localSeriesIdFor(
        origin: source.catalogOrigin,
        sourceId: source.id,
        mangaId: mangaId,
      );
      if (pairs.containsKey(localId) ||
          newLinks.any((pair) => pair.localId == localId)) {
        continue;
      }
      linkedRemote.add(series.id);
      newLinks.add(
        _Pair(
          localId: localId,
          remoteId: series.id,
          local: localById[localId],
          remote: series,
          newSource: LocalSeriesSource(
            sourceId: source.id,
            mangaId: mangaId,
            locator: series.url,
            sourceName: source.name,
          ),
        ),
      );
    }
    void linkFound(LocalSyncSeries series, RemoteSeries? found) {
      if (found == null || !linkedRemote.add(found.id)) {
        _errors[series.id] = SyncSeriesError.notOnServer;
        return;
      }
      _errors.remove(series.id);
      newLinks.add(
        _Pair(
          localId: series.id,
          remoteId: found.id,
          local: series,
          remote: found,
        ),
      );
    }

    final create = <(LocalSyncSeries, String sourceId, String url)>[];
    // A series whose extension the server lacks stays here, as the connect
    // report says: the server would list it without a cover or chapters.
    final serverSources = lookups.isEmpty
        ? const <String>{}
        : await _unlessBrokenOff(backend.sourceIds);
    for (final lookup in lookups) {
      final (series, sourceId, url) = lookup;
      if (serverSources != null && !serverSources.contains(sourceId)) {
        _errors[series.id] = SyncSeriesError.notOnServer;
        continue;
      }
      final answer = serverSources == null
          ? null
          : await _unlessBrokenOff(
              () async => (await backend.findSeries(sourceId, url),),
            );
      switch (answer) {
        case null:
          _errors[series.id] = SyncSeriesError.interrupted;
        case (final found?,):
          linkFound(series, found);
        case (null,):
          create.add(lookup);
      }
    }
    if (create.isNotEmpty) {
      final answer = await _unlessBrokenOff(
        () => backend.createSeries([
          for (final (series, sourceId, url) in create)
            NewRemoteSeries(
              sourceId: sourceId,
              url: url,
              title: series.title,
              sourceName: series.source?.sourceName ?? '',
            ),
        ]),
      );
      final created = {
        for (final series in answer ?? const <RemoteSeries>[])
          (series.sourceId, series.url): series,
      };
      for (final (series, sourceId, url) in create) {
        if (answer == null) {
          _errors[series.id] = SyncSeriesError.interrupted;
        } else {
          linkFound(series, created[(sourceId, url)]);
        }
      }
    }
    engine._checkDropped();
    // Those the last cycle ended before.
    final interrupted = {
      for (final MapEntry(:key, :value) in store.seriesErrors.entries)
        if (value == SyncSeriesError.interrupted.name) key,
    };
    // Linked once, a series counts as known: whatever ends this cycle, the
    // next one still asks for its chapters. A full pass does in any case.
    if (newLinks.isNotEmpty && store.lastFullSyncAt != null) {
      await store.setSeriesErrors({
        ...store.seriesErrors,
        for (final pair in newLinks)
          pair.localId: SyncSeriesError.interrupted.name,
      });
    }
    for (final id in retired) {
      await journal.removeLink(_key, SyncLinkKind.series, id);
      await catalog.forgetSyncPlaceholder(id);
    }
    for (final pair in newLinks) {
      await journal.putLink(
        _key,
        SyncLink(
          kind: SyncLinkKind.series,
          localKey: pair.localId,
          remoteId: pair.remoteId,
        ),
      );
      pairs[pair.localId] = pair;
    }

    // Chapters: every chapter on a full pass, else recent reads on the
    // server and series with reads here.
    final active = [
      for (final pair in pairs.values)
        if ((pair.local?.inLibrary ?? false) ||
            (pair.remote?.inLibrary ?? false))
          pair,
    ];
    final fresh = {for (final pair in newLinks) pair.localId};
    final byRemote = {for (final pair in active) pair.remoteId: pair};
    if (!full) {
      final since = DateTime.fromMillisecondsSinceEpoch(
        (store.chapterCursor ?? 0) * 1000,
        isUtc: true,
      );
      final recent = await backend.chaptersReadSince(
        byRemote.keys.toSet(),
        since,
      );
      final grouped = <String, List<RemoteChapter>>{};
      for (final chapter in recent) {
        grouped.putIfAbsent(chapter.seriesId, () => []).add(chapter);
      }
      for (final MapEntry(:key, :value) in grouped.entries) {
        byRemote[key]?.chapters = value;
      }
    }
    // Series whose source did not answer the server before: their reading
    // waits here until it does.
    final waiting = {
      for (final MapEntry(:key, :value) in store.seriesErrors.entries)
        if (value == SyncSeriesError.requestFailed.name) key,
    };
    final toOpen = {...engine._toOpen};
    engine._toOpen.clear();
    final opening = Stopwatch()..start();
    var opened = 0, arrived = 0;
    final unanswered = <String>{};
    // A few at a time: a full pass of a large library is one request per
    // series, and the server answers several at once.
    await _forEachLimited(
      [
        for (final pair in active)
          if (full ||
              fresh.contains(pair.localId) ||
              waiting.contains(pair.localId) ||
              interrupted.contains(pair.localId) ||
              changedChapters.contains(pair.localId))
            pair,
      ],
      SyncEngine.parallelRequests,
      (pair) async {
        engine._checkDropped();
        if (_brokenOff) {
          _errors[pair.localId] = SyncSeriesError.interrupted;
          return;
        }
        List<RemoteChapter> chapters;
        try {
          final held = await _unlessLeft(backend.chaptersOf(pair.remoteId));
          if (held == null) {
            _errors[pair.localId] = SyncSeriesError.interrupted;
            return;
          }
          chapters = held;
          // A manga the server never opened has no chapters yet (spike S3).
          // One whose source failed is asked again by hand or once a day.
          final failed = waiting.contains(pair.localId);
          final open =
              fresh.contains(pair.localId) ||
              interrupted.contains(pair.localId) ||
              toOpen.contains(pair.localId) ||
              (failed && thorough);
          if (chapters.isEmpty && (open || failed)) {
            final later =
                opened >= SyncEngine.parallelRequests &&
                opening.elapsed >= engine.openFor;
            if (open && later) engine._toOpen.add(pair.localId);
            if (!open || later || !engine.opensSeries) {
              _errors[pair.localId] = SyncSeriesError.requestFailed;
              return;
            }
            opened++;
            unanswered.add(pair.localId);
            final answer = await Future.any<List<RemoteChapter>?>([
              _unlessLeft(backend.refreshChapters(pair.remoteId)),
              engine._stopOpening.future.then((_) => null),
            ]);
            if (answer == null) {
              // Left or disconnecting: the server goes on asking the source
              // alone.
              _errors[pair.localId] = engine._cancelled
                  ? SyncSeriesError.interrupted
                  : SyncSeriesError.requestFailed;
              return;
            }
            chapters = answer;
            unanswered.remove(pair.localId);
          }
          if (open || failed) arrived++;
        } catch (error) {
          if (isSyncAuthFailure(error)) rethrow;
          // Else its source is down on the server; the library still syncs.
          _errors[pair.localId] = await _wentSilent(error)
              ? SyncSeriesError.interrupted
              : SyncSeriesError.requestFailed;
          return;
        }
        pair
          ..chapters = chapters
          ..allChapters = true;
      },
    );
    // A slow site answers the server after Kuchie stopped waiting. Looked at
    // again while others still arrive, so a dead site ends this.
    if (arrived > 0) engine._toOpen.addAll(unanswered);

    // 4. Merge.
    final categoryKeyById = {
      for (final category in remoteCategories)
        category.id: categoryKey(category.name),
    };
    final remoteCategoryByKey = {
      for (final category in remoteCategories)
        categoryKey(category.name): category,
    };
    final localCategoryNames = {
      for (final name in await catalog.categories()) categoryKey(name): name,
    };
    final seriesWrites = <LocalSyncSeriesWrite>[];
    final memberships = <String, Set<String>>{};
    final newCategories = <String>{};
    final chapterWrites = <LocalSyncChapterWrite>[];
    final seriesBase = <String, SeriesState>{};
    final chapterBase = <String, ChapterState>{};
    final addRemote = <_Pair>[];
    final removeRemote = <String>[...dropRemote];
    final categoryChanges = <_Pair, ({Set<String> add, Set<String> remove})>{};
    final chapterPushes = <ChapterPatch, List<_ChapterPush>>{};
    final pagePushes =
        <({_ChapterPush push, String? pages, ChapterState? agreed})>[];
    final lastSuccessAt = store.lastSuccessAt;
    final chapterBases = await journal.bases(_key, SyncRecordKind.chapterState);
    // Whose reading progress the reader chose to keep. A first sync broken off
    // leaves it standing for the series it never compared.
    final progressChoice = store.progressChoice;
    final progressSeries = store.progressSeries;
    final compared = {
      if (!firstSync &&
          interrupted.isNotEmpty &&
          progressChoice != ConnectChoice.merge)
        for (final key in chapterBases.keys) ?parseChapterStateKey(key)?.$1,
    };
    final chosen = {
      if (progressChoice != ConnectChoice.merge)
        for (final pair in active)
          if (progressSeries.contains(pair.remoteId) &&
              (firstSync ||
                  interrupted.contains(pair.localId) &&
                      !compared.contains(pair.localId)))
            pair.localId,
    };
    final seriesBases = await journal.bases(_key, SyncRecordKind.series);
    final syncsLibrary = store.includes(SyncDataKind.library);
    final syncsProgress = store.includes(SyncDataKind.progress);
    final syncsBookmarks = store.includes(SyncDataKind.bookmarks);
    // Rating, tags, notes and edits start off, unless the server holds them
    // already, as after Server mode (design 3.4).
    if (!store.choseIncludes(SyncDataKind.seriesMeta) &&
        remoteLibrary.any(
          (series) =>
              series.meta.containsKey(ratingMetaKey) ||
              series.meta.containsKey(tagsMetaKey) ||
              MangaEditKey.keys.any(series.meta.containsKey),
        )) {
      await store.setIncludes(SyncDataKind.seriesMeta, true);
    }
    final syncsSeriesMeta = store.includes(SyncDataKind.seriesMeta);
    final readerMeta = store.includes(SyncDataKind.readerMeta)
        ? engine.readerMeta
        : null;
    final seriesMetaBases = await journal.bases(
      _key,
      SyncRecordKind.seriesMeta,
    );
    final readerMetaBases = await journal.bases(
      _key,
      SyncRecordKind.readerMeta,
    );
    final metaChangedAt = <(SyncRecordKind, String), DateTime>{
      for (final change in changes) (change.kind, change.key): change.changedAt,
    };
    final seriesMetaWrites = <String, SeriesMeta>{};
    final readerMetaWrites = <String, Map<String, String>>{};
    final metaSets = <_Pair, Map<String, String>>{};
    final metaDeletes = <_Pair, Set<String>>{};
    final seriesMetaBase = <String, SeriesMeta>{};
    final readerMetaBase = <String, ReaderMeta>{};

    for (final series in dropLocal) {
      seriesWrites.add(
        LocalSyncSeriesWrite(
          id: series.id,
          title: series.title,
          inLibrary: false,
        ),
      );
    }

    for (final pair in active) {
      // What was read never came: nothing is decided about it now.
      if (_errors[pair.localId] == SyncSeriesError.interrupted &&
          seriesBases.containsKey(pair.localId)) {
        continue;
      }
      // Chapters first: reading since the last sync decides a removal.
      var localReadSince = false, remoteReadSince = false;
      if (pair.chapters.isNotEmpty) {
        final localStates = await catalog.syncChapterStates(pair.localId);
        for (final chapter in pair.chapters) {
          _seen(chapter.state.readAt);
          final chapterId = kuchieLocatorId(chapter.url);
          final key = chapterStateKey(pair.localId, chapterId);
          final base = switch (chapterBases[key]) {
            final json? => ChapterState.fromJson(json),
            null => null,
          };
          var local = localStates[chapterId] ?? const ChapterState();
          // This iPhone keeps a page only with a read time (History). A page
          // the server holds without one was never changed here: keep it,
          // instead of sending page 0 back.
          if (local.readAt == null &&
              local.page == 0 &&
              base != null &&
              base.readAt == null) {
            local = local.copyWith(page: base.page);
          }
          var remote = chapter.state;
          // The read time the server stamped on Kuchie's own update stands
          // for the iPhone's; only a newer one is a read elsewhere.
          if (base != null && remote.readAt == base.readAt) {
            remote = remote.copyWith(readAt: () => local.readAt);
          }
          if (!syncsProgress) {
            remote = remote.copyWith(
              read: local.read,
              page: local.page,
              readAt: () => local.readAt,
            );
          }
          if (!syncsBookmarks) {
            remote = remote.copyWith(bookmarks: local.bookmarks);
          }
          if (lastSuccessAt != null) {
            localReadSince |= local.readAt?.isAfter(lastSuccessAt) ?? false;
            remoteReadSince |=
                chapter.state.readAt?.isAfter(lastSuccessAt) ?? false;
          }
          final both = mergeChapter(
            base: base,
            local: local,
            remote: remote,
          ).value;
          // Reading progress has its own choice; bookmarks always merge.
          // So does what was read here since the first sync was broken off.
          final merged = switch (chosen.contains(pair.localId) &&
                  (firstSync || !changedHere.contains(key))
              ? progressChoice
              : ConnectChoice.merge) {
            ConnectChoice.useServer => remote,
            ConnectChoice.useLocal => local,
            ConnectChoice.merge => both,
          }.copyWith(bookmarks: both.bookmarks);
          if (merged != local) {
            chapterWrites.add(
              LocalSyncChapterWrite(
                seriesId: pair.localId,
                seriesTitle: pair.title,
                source: pair.source,
                chapterId: chapterId,
                chapterTitle: chapter.name.trim().isEmpty
                    ? chapterId
                    : chapter.name,
                state: merged,
              ),
            );
          }
          final server = chapter.state;
          final patch = ChapterPatch(
            read: syncsProgress && merged.read != server.read
                ? merged.read
                : null,
            page: syncsProgress && merged.page != server.page
                ? merged.page
                : null,
            bookmarked: syncsBookmarks && merged.bookmarked != server.bookmarked
                ? merged.bookmarked
                : null,
          );
          final push = _ChapterPush(pair, chapter, key);
          final pagesDiffer =
              syncsBookmarks &&
              (merged.bookmarkPages != server.bookmarkPages ||
                  merged.bookmarked && chapter.hasStaleBookmarkPages);
          // Stored as the next pull will see it: the server's read time,
          // and the server's values for kinds left out, so turning one
          // back on sends what changed here meanwhile.
          final agreed = merged.copyWith(
            read: syncsProgress ? null : server.read,
            page: syncsProgress ? null : server.page,
            bookmarks: syncsBookmarks ? null : server.bookmarks,
            readAt: () => server.readAt,
          );
          if (pagesDiffer) {
            pagePushes.add((
              push: push,
              pages: merged.bookmarkPages,
              // What else changed is answered with the whole chapter.
              agreed: patch.isEmpty ? agreed : null,
            ));
          }
          if (!patch.isEmpty) {
            chapterPushes.putIfAbsent(patch, () => []).add(push);
          } else if (!pagesDiffer &&
              agreed != base &&
              !(base == null && agreed.isBlank)) {
            chapterBase[key] = agreed;
          }
        }
      }

      // Rating, tags, notes and reader settings, per key (design 4.2).
      if (pair.remote case final remote?) {
        void push(Map<String, String?> merged, Map<String, String> server) {
          for (final MapEntry(:key, :value) in merged.entries) {
            if (value == null) {
              if (server.containsKey(key)) {
                metaDeletes.putIfAbsent(pair, () => {}).add(key);
              }
            } else if (server[key] != value) {
              metaSets.putIfAbsent(pair, () => {})[key] = value;
            }
          }
        }

        if (syncsSeriesMeta || syncsLibrary) {
          // Which sources are combined belongs to the library: without the
          // rest of the series' data, only that takes part.
          SeriesMeta shared(SeriesMeta meta) => syncsSeriesMeta
              ? meta
              : const SeriesMeta().withSourceLink(meta.sourceLink);
          SeriesMeta whole(SeriesMeta meta, SeriesMeta merged) =>
              syncsSeriesMeta ? merged : meta.withSourceLink(merged.sourceLink);
          final stored = await catalog.seriesMeta(pair.localId);
          final here = SeriesMeta(
            rating: stored.rating == 0 ? null : stored.rating,
            tags: stored.tags,
            notes: stored.notes.isEmpty ? null : stored.notes,
            edits: stored.edits,
          );
          final local = shared(here);
          final server = shared(seriesMetaFromServer(remote.meta));
          final agreed = switch (seriesMetaBases[pair.localId]) {
            final json? => SeriesMeta.fromJson(json),
            null => null,
          };
          final base = agreed == null && syncsSeriesMeta
              ? null
              : shared(agreed ?? const SeriesMeta());
          final merged = switch (choice) {
            // Without times a conflict goes to `local`: the chosen side.
            ConnectChoice.useServer => mergeSeriesMeta(
              base: const SeriesMeta(),
              local: server,
              remote: local,
            ).value,
            ConnectChoice.useLocal => mergeSeriesMeta(
              base: const SeriesMeta(),
              local: local,
              remote: server,
            ).value,
            // Without a base, a field only one side set is an addition,
            // not a conflict: start from empty.
            ConnectChoice.merge => mergeSeriesMeta(
              base: base ?? const SeriesMeta(),
              local: local,
              remote: server,
              localChangedAt:
                  metaChangedAt[(SyncRecordKind.seriesMeta, pair.localId)],
            ).value,
          };
          if (merged != local) {
            seriesMetaWrites[pair.localId] = whole(here, merged);
          }
          if (merged != server) {
            push(
              syncsSeriesMeta
                  ? seriesMetaToServer(merged)
                  : {sourceGroupMetaKey: merged.sourceLink},
              remote.meta,
            );
          }
          if (merged != base) {
            seriesMetaBase[pair.localId] = whole(
              agreed ?? const SeriesMeta(),
              merged,
            );
          }
        }
        if (readerMeta != null) {
          final stored = readerMeta.read(pair.localId);
          final local = ReaderMeta({
            for (final MapEntry(:key, :value) in stored.entries)
              if (value != null) key: '$value',
          });
          final server = ReaderMeta(remote.meta);
          final base = switch (readerMetaBases[pair.localId]) {
            final json? => ReaderMeta.fromJson(json),
            null => null,
          };
          ReaderMeta owned(ReaderMeta meta) => ReaderMeta({
            for (final MapEntry(:key, :value) in meta.values.entries)
              if (ownsReaderMetaKey(key)) key: value,
          });
          final merged = switch (choice) {
            ConnectChoice.useServer => mergeReaderMeta(
              base: const ReaderMeta(),
              local: server,
              remote: local,
              owns: ownsReaderMetaKey,
            ).value,
            ConnectChoice.useLocal => mergeReaderMeta(
              base: const ReaderMeta(),
              local: local,
              remote: server,
              owns: ownsReaderMetaKey,
            ).value,
            ConnectChoice.merge => mergeReaderMeta(
              base: base ?? const ReaderMeta(),
              local: local,
              remote: server,
              owns: ownsReaderMetaKey,
              localChangedAt:
                  metaChangedAt[(SyncRecordKind.readerMeta, pair.localId)],
            ).value,
          };
          if (merged != owned(local)) {
            readerMetaWrites[pair.localId] = {
              for (final MapEntry(:key, :value) in local.values.entries)
                if (!ownsReaderMetaKey(key)) key: value,
              ...merged.values,
            };
          }
          if (merged != owned(server)) {
            push({
              for (final key in owned(server).values.keys) key: null,
              ...merged.values,
            }, remote.meta);
          }
          if (merged != base) readerMetaBase[pair.localId] = merged;
        }
      }

      if (!syncsLibrary) continue;
      final base = switch (seriesBases[pair.localId]) {
        final json? => SeriesState.fromJson(json),
        null => null,
      };
      final unknown = base?.categories ?? const <String>{};
      final local = pair.local?.inLibrary ?? false
          ? SeriesState(
              inLibrary: true,
              categories: pair.local!.categories.map(categoryKey).toSet(),
              changedAt: changedAt[pair.localId],
            )
          : SeriesState(inLibrary: false, categories: unknown);
      final remoteCategories = {
        for (final id in pair.remote?.categoryIds ?? const <String>{})
          ?categoryKeyById[id],
      };
      final remote = pair.remote?.inLibrary ?? false
          ? SeriesState(
              inLibrary: true,
              categories: remoteCategories,
              changedAt: pair.remote!.inLibraryAt,
            )
          : SeriesState(inLibrary: false, categories: unknown);
      final merged = switch (choice) {
        ConnectChoice.useServer => remote,
        ConnectChoice.useLocal => local,
        ConnectChoice.merge =>
          mergeSeries(
                base: base,
                local: local,
                remote: remote,
                localReadSinceBase: localReadSince,
                remoteReadSinceBase: remoteReadSince,
              ).value ??
              SeriesState.absent,
      };
      if (merged.inLibrary != local.inLibrary) {
        seriesWrites.add(
          LocalSyncSeriesWrite(
            id: pair.localId,
            title: pair.title,
            inLibrary: merged.inLibrary,
            source: pair.source,
          ),
        );
      }
      if (merged.inLibrary &&
          !_sameSet(merged.categories, {
            if (pair.local?.inLibrary ?? false)
              ...pair.local!.categories.map(categoryKey),
          })) {
        memberships[pair.localId] = {
          for (final key in merged.categories)
            localCategoryNames[key] ?? remoteCategoryByKey[key]?.name ?? key,
        };
        for (final key in merged.categories) {
          if (!localCategoryNames.containsKey(key)) {
            newCategories.add(remoteCategoryByKey[key]?.name ?? key);
          }
        }
      }
      if (merged.inLibrary != (pair.remote?.inLibrary ?? false)) {
        if (merged.inLibrary) {
          addRemote.add(pair);
        } else {
          removeRemote.add(pair.remoteId);
        }
      }
      if (merged.inLibrary) {
        final current = pair.remote?.inLibrary ?? false
            ? remoteCategories
            : const <String>{};
        final add = merged.categories.difference(current);
        final remove = current.difference(merged.categories);
        if (add.isNotEmpty || remove.isNotEmpty) {
          categoryChanges[pair] = (add: add, remove: remove);
        }
      }
      final agreed = SeriesState(
        inLibrary: merged.inLibrary,
        categories: merged.categories,
      );
      if (base == null || !base.sameAs(agreed)) {
        seriesBase[pair.localId] = agreed;
      }
    }
    engine._checkDropped();

    // "Needs server" series follow the name and site the server gives.
    final renamed = [
      for (final pair in pairs.values)
        if ((pair.local, pair.remote) case (final local?, final remote?)
            when isServerOnlySeriesId(pair.localId) &&
                local.inLibrary &&
                !seriesWrites.any((write) => write.id == pair.localId))
          if (_serverOnlySource(remote, local.source) case final source
              when source.sourceName != local.source?.sourceName ||
                  source.webUrl != local.source?.webUrl)
            LocalSyncSeriesWrite(
              id: pair.localId,
              title: pair.title,
              inLibrary: true,
              source: source,
            ),
    ];

    // 5. Apply here, in one transaction.
    final write = LocalSyncWrite(
      series: [...seriesWrites, ...renamed],
      categories: newCategories,
      memberships: memberships,
      chapters: chapterWrites,
      seriesMeta: seriesMetaWrites,
    );
    await catalog.applySync(write);
    // New series, and on a full pass every one still without a cover.
    final added = [
      for (final pair in active)
        if (pair.remote?.thumbnailUrl case final thumbnail?)
          if (full || interrupted.isNotEmpty
              ? pair.remote!.inLibrary
              : pair.local == null &&
                    seriesWrites.any(
                      (series) => series.id == pair.localId && series.inLibrary,
                    ))
            (seriesId: pair.localId, thumbnailUrl: thumbnail),
    ];
    // A cycle broken off leaves the covers to the one that goes on from it.
    if (added.isNotEmpty &&
        !_errors.containsValue(SyncSeriesError.interrupted)) {
      engine.onNewSeries?.call(baseUrl, added);
    }
    for (final MapEntry(key: id, value: values) in readerMetaWrites.entries) {
      await readerMeta?.replaceSynced(id, values);
    }
    _pulled =
        seriesWrites.length +
        memberships.length +
        chapterWrites.length +
        seriesMetaWrites.length +
        readerMetaWrites.length;
    await journal.putBases(_key, SyncRecordKind.chapterState, {
      for (final MapEntry(:key, :value) in chapterBase.entries)
        key: value.toJson(),
    });

    // 6. Push, in batches. A series' base waits for its own requests.
    final seriesFailed = <String>{};
    Future<void> attempt(
      Iterable<String> localIds,
      Future<void> Function() request,
    ) async {
      engine._checkDropped();
      var reason = SyncSeriesError.interrupted;
      if (!_brokenOff) {
        try {
          return await request();
        } catch (error) {
          if (isSyncAuthFailure(error)) rethrow;
          if (!await _wentSilent(error)) reason = SyncSeriesError.requestFailed;
        }
      }
      for (final id in localIds) {
        seriesFailed.add(id);
        _errors[id] = reason;
      }
    }

    final remoteCategoryIds = {
      for (final category in remoteCategories)
        categoryKey(category.name): category.id,
    };
    final neededCategories = {
      for (final change in categoryChanges.values) ...change.add,
    }.where((key) => !remoteCategoryIds.containsKey(key));
    for (final key in neededCategories) {
      final users = [
        for (final MapEntry(key: pair, value: change)
            in categoryChanges.entries)
          if (change.add.contains(key)) pair.localId,
      ];
      await attempt(users, () async {
        final created = await backend.createCategory(
          localCategoryNames[key] ?? key,
        );
        remoteCategoryIds[key] = created.id;
        // A write of its own: the server's library shows it even when
        // moving series into it fails below.
        _pushed++;
      });
    }

    for (final batch in _batches(addRemote, engine.batchSize)) {
      await attempt(batch.map((pair) => pair.localId), () async {
        await backend.setInLibrary([
          for (final pair in batch) pair.remoteId,
        ], inLibrary: true);
        _pushed += batch.length;
      });
    }
    final localByRemote = {
      for (final pair in pairs.values) pair.remoteId: pair.localId,
    };
    for (final batch in _batches(removeRemote, engine.batchSize)) {
      await attempt([for (final id in batch) ?localByRemote[id]], () async {
        await backend.setInLibrary(batch, inLibrary: false);
        _pushed += batch.length;
      });
    }

    final groupedCategories = <String, List<_Pair>>{};
    for (final MapEntry(key: pair, value: change) in categoryChanges.entries) {
      final label = [
        ...(change.add.toList()..sort()).map((key) => '+$key'),
        ...(change.remove.toList()..sort()).map((key) => '-$key'),
      ].join('\n');
      groupedCategories.putIfAbsent(label, () => []).add(pair);
    }
    for (final group in groupedCategories.values) {
      final change = categoryChanges[group.first]!;
      final add = {for (final key in change.add) ?remoteCategoryIds[key]};
      final remove = {for (final key in change.remove) ?remoteCategoryIds[key]};
      if (add.length != change.add.length) {
        // Creating a category failed; those series retry next cycle.
        for (final pair in group) {
          seriesFailed.add(pair.localId);
          _errors[pair.localId] ??= SyncSeriesError.requestFailed;
        }
        continue;
      }
      for (final batch in _batches(group, engine.batchSize)) {
        await attempt(batch.map((pair) => pair.localId), () async {
          await backend.changeCategories(
            [for (final pair in batch) pair.remoteId],
            add: add,
            remove: remove,
          );
          _pushed += batch.length;
        });
      }
    }

    await journal.putBases(_key, SyncRecordKind.series, {
      for (final MapEntry(key: id, value: state) in seriesBase.entries)
        if (!seriesFailed.contains(id)) id: state.toJson(),
    });

    final metaPairs = {...metaSets.keys, ...metaDeletes.keys}.toList();
    for (final batch in _batches(metaPairs, engine.batchSize)) {
      await attempt(batch.map((pair) => pair.localId), () async {
        await backend.setMetas({
          for (final pair in batch) pair.remoteId: ?metaSets[pair],
        });
        await backend.deleteMetas({
          for (final pair in batch) pair.remoteId: ?metaDeletes[pair],
        });
        _pushed += batch.length;
      });
    }
    await journal.putBases(_key, SyncRecordKind.seriesMeta, {
      for (final MapEntry(key: id, value: meta) in seriesMetaBase.entries)
        if (!seriesFailed.contains(id)) id: meta.toJson(),
    });
    await journal.putBases(_key, SyncRecordKind.readerMeta, {
      for (final MapEntry(key: id, value: meta) in readerMetaBase.entries)
        if (!seriesFailed.contains(id)) id: meta.toJson(),
    });

    // Bookmarked pages first: what follows answers with them on the chapter.
    for (final batch in _batches(pagePushes, engine.batchSize)) {
      await attempt(batch.map((entry) => entry.push.pair.localId), () async {
        await backend.setBookmarkPages({
          for (final entry in batch) entry.push.chapter.id: entry.pages,
        });
        _pushed += batch.length;
        await journal.putBases(_key, SyncRecordKind.chapterState, {
          for (final entry in batch)
            if (entry.agreed case final agreed?)
              entry.push.key: agreed.toJson(),
        });
      });
    }

    // Read marks go in bulk; a page makes the server open its chapter first.
    final quickFirst = [
      for (final slow in const [false, true])
        for (final entry in chapterPushes.entries)
          if (((entry.key.page ?? 0) > 0) == slow) entry,
    ];
    for (final MapEntry(key: patch, value: pushes) in quickFirst) {
      for (final batch in _batches(pushes, engine.batchSize)) {
        await attempt(batch.map((push) => push.pair.localId), () async {
          final updated = {
            for (final chapter in await backend.updateChapters([
              for (final push in batch) push.chapter.id,
            ], patch))
              chapter.id: chapter,
          };
          _pushed += batch.length;
          // Stored as the server now holds it, which may still differ from
          // what was sent (spike S2); the next cycle sends it again.
          for (final chapter in updated.values) {
            _seen(chapter.state.readAt);
          }
          await journal.putBases(_key, SyncRecordKind.chapterState, {
            for (final push in batch)
              if (updated[push.chapter.id]?.state case final held?)
                push.key: held.toJson(),
          });
        });
      }
    }

    // 7. Commit. A series that did not sync keeps its entries: a failed
    // request goes again, and one the server cannot take keeps what changed
    // here for the day it can. The rest leave, whatever those series do.
    await journal.trimThrough(
      lastSeq,
      keep: {
        for (final change in changes)
          if (_errors.containsKey(syncChangeSeries(change))) change.seq,
      },
    );
    return SyncReport(
      _silence != null
          ? SyncOutcome.unreachable
          : _errors.containsValue(SyncSeriesError.interrupted)
          ? SyncOutcome.cancelled
          : SyncOutcome.synced,
      error: _silence,
      pulled: _pulled,
      pushed: _pushed,
      seriesErrors: Map.unmodifiable(_errors),
      notReadableHere: active
          .where(
            (pair) =>
                isServerOnlySeriesId(pair.localId) &&
                (pair.remote?.inLibrary ?? false),
          )
          .length,
    );
  }
}

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

/// Runs [action] for every item, at most [limit] at a time. The first error
/// is thrown once the running ones settle.
Future<void> _forEachLimited<T>(
  List<T> items,
  int limit,
  Future<void> Function(T item) action,
) async {
  var next = 0;
  Object? failure;
  StackTrace? stack;
  Future<void> worker() async {
    while (failure == null && next < items.length) {
      final item = items[next++];
      try {
        await action(item);
      } catch (error, trace) {
        failure ??= error;
        stack ??= trace;
      }
    }
  }

  await Future.wait([
    for (var i = 0; i < math.min(limit, items.length); i++) worker(),
  ]);
  if (failure case final error?) Error.throwWithStackTrace(error, stack!);
}

Iterable<List<T>> _batches<T>(List<T> items, int size) sync* {
  for (var start = 0; start < items.length; start += size) {
    yield items.sublist(start, math.min(start + size, items.length));
  }
}
