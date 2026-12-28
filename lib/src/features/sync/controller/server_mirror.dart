import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../utils/network/graphql_errors.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_download_queue.dart';
import '../data/sync_state_store.dart';
import 'extension_sync.dart';
import 'save_to_iphone.dart';
import 'sync_disconnect.dart';
import 'sync_engine.dart';
import 'sync_engine_provider.dart';
import 'sync_scheduler.dart';

/// How one part of the copy on this iPhone is going.
enum MirrorStep { waiting, running, done, failed, off }

/// What the copy on this iPhone is doing, for the connect flow.
@immutable
class MirrorProgress {
  const MirrorProgress({
    this.library = MirrorStep.waiting,
    this.librarySeries = 0,
    this.extensions = MirrorStep.waiting,
    this.extensionsDone = 0,
    this.extensionsTotal = 0,
    this.extensionsInstalled = 0,
    this.extensionName,
    this.extensionsFailed = const [],
  });

  final MirrorStep library;

  /// Series copied by the first sync.
  final int librarySeries;
  final MirrorStep extensions;

  /// Gone through so far, installed or not.
  final int extensionsDone;
  final int extensionsTotal;
  final int extensionsInstalled;

  /// The extension installing now.
  final String? extensionName;
  final List<String> extensionsFailed;

  MirrorProgress copyWith({
    MirrorStep? library,
    int? librarySeries,
    MirrorStep? extensions,
    int? extensionsDone,
    int? extensionsTotal,
    int? extensionsInstalled,
    String? Function()? extensionName,
    List<String>? extensionsFailed,
  }) => MirrorProgress(
    library: library ?? this.library,
    librarySeries: librarySeries ?? this.librarySeries,
    extensions: extensions ?? this.extensions,
    extensionsDone: extensionsDone ?? this.extensionsDone,
    extensionsTotal: extensionsTotal ?? this.extensionsTotal,
    extensionsInstalled: extensionsInstalled ?? this.extensionsInstalled,
    extensionName: extensionName == null ? this.extensionName : extensionName(),
    extensionsFailed: extensionsFailed ?? this.extensionsFailed,
  );
}

/// Keeps what the reader chose on this iPhone while a server is connected
/// (Kuchie 2.1): the library and History through sync, the server's stores
/// and extensions, and optionally its downloaded chapters. Runs in the
/// background; the server's own screens never wait for it.
class ServerMirror {
  ServerMirror(this._ref);

  final Ref _ref;
  final progress = ValueNotifier(const MirrorProgress());
  Future<bool>? _extensions;
  DateTime? _extensionsAt;
  DateTime? _downloadsAt;

  /// Goes on with extensions the network broke off, later each time.
  Timer? _goOn;
  int _brokenOff = 0;

  SyncStateStore get _store => _ref.read(syncStateStoreProvider);
  SyncEngine get _engine => _ref.read(syncEngineProvider);

  /// Right after connecting: copies everything chosen, the library and the
  /// extensions side by side.
  Future<void> start() async {
    progress.value = MirrorProgress(
      library: _store.keeps(KeepOnIphone.library)
          ? MirrorStep.running
          : MirrorStep.off,
      extensions:
          _store.keeps(KeepOnIphone.stores) ||
              _store.keeps(KeepOnIphone.extensions)
          ? MirrorStep.running
          : MirrorStep.off,
    );
    final (_, installed) = await (
      _firstSync(),
      _mirrorExtensions(force: true),
    ).wait;
    if (installed) _readHere();
    unawaited(_mirrorDownloads(force: true));
  }

  /// Extensions just installed turn their "Needs server" series into regular
  /// ones.
  void _readHere() => unawaited(_engine.sync());

  /// After every sync: keeps extensions and downloads current, at most every
  /// half hour and six hours.
  Future<void> maintain() async {
    if (!_engine.enabled) return;
    if (progress.value.library == MirrorStep.failed) await _countLibrary();
    // One already installing them sees to the rest.
    if (_extensions == null && await _mirrorExtensions()) _readHere();
    await _mirrorDownloads();
  }

  Future<void> _firstSync() async {
    // Kept apart, this copies nothing and only tells the app it is connected.
    var report = await _engine.sync(manual: true);
    if (!_store.keeps(KeepOnIphone.library)) return;
    // A busy moment (another sync, the background) gets one more try.
    if (_failed(report)) {
      await Future<void>.delayed(const Duration(seconds: 3));
      // By itself, so it goes on where the first one ended.
      _engine.forgetFailures();
      report = await _engine.sync();
    }
    await _countLibrary();
    if (report.outcome == SyncOutcome.unreachable) {
      unawaited(_ref.read(syncSchedulerProvider).goOn());
    }
  }

  bool _failed(SyncReport report) =>
      report.outcome == SyncOutcome.failed ||
      report.outcome == SyncOutcome.unreachable;

  /// The library here is done once a cycle went through, this or a later one.
  Future<void> _countLibrary() async {
    final services = await _ref.read(localCollectionServicesProvider.future);
    final series = (await services.catalog.syncSeries())
        .where((series) => series.inLibrary)
        .length;
    progress.value = progress.value.copyWith(
      library:
          _store.lastSuccessAt == null ||
              _store.seriesErrors.containsValue(
                SyncSeriesError.interrupted.name,
              )
          ? MirrorStep.failed
          : MirrorStep.done,
      librarySeries: series,
    );
  }

  /// Whether any was installed.
  Future<bool> _mirrorExtensions({bool force = false}) {
    final stores = _store.keeps(KeepOnIphone.stores);
    final extensions = _store.keeps(KeepOnIphone.extensions);
    if (!stores && !extensions) return Future.value(false);
    final last = _extensionsAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 30)) {
      return Future.value(false);
    }
    return _extensions ??= () async {
      _goOn?.cancel();
      _extensionsAt = DateTime.now();
      try {
        final sync = _ref.read(extensionSyncProvider);
        final suggestions = await sync.suggestions();
        if (suggestions == null) {
          _extensionsAt = null;
          if (force) _setExtensions(MirrorStep.failed);
          return false;
        }
        final report = await sync.installFromServer(
          suggestions,
          syncAfter: false,
          extensions: extensions,
          onStep: (name) => progress.value = progress.value.copyWith(
            extensionName: () => name,
          ),
          onProgress: (done, total) => progress.value = progress.value.copyWith(
            extensions: done < total ? MirrorStep.running : null,
            extensionsDone: done,
            extensionsTotal: total,
          ),
        );
        // What the network broke off goes on by itself, not in half an hour.
        if (report.unfinished) {
          _extensionsAt = null;
          final wait = Duration(minutes: math.min(30, 1 << _brokenOff));
          if (_brokenOff < 5) _brokenOff++;
          _goOn = Timer(wait, () => unawaited(maintain()));
        } else {
          _brokenOff = 0;
        }
        progress.value = progress.value.copyWith(
          extensions: report.unfinished ? MirrorStep.failed : MirrorStep.done,
          extensionName: () => null,
          extensionsInstalled:
              progress.value.extensionsInstalled + report.installed.length,
          extensionsFailed: report.failed.keys.toList(),
        );
        return report.installed.isNotEmpty;
      } catch (error) {
        final brokenOff = isConnectionError(error);
        if (brokenOff) _extensionsAt = null;
        _setExtensions(
          force || brokenOff ? MirrorStep.failed : MirrorStep.done,
        );
        return false;
      } finally {
        _extensions = null;
      }
    }();
  }

  void dispose() {
    _goOn?.cancel();
    progress.dispose();
  }

  void _setExtensions(MirrorStep step) => progress.value = progress.value
      .copyWith(extensions: step, extensionName: () => null);

  /// Saves the server's downloaded chapters here too, when chosen.
  Future<void> _mirrorDownloads({bool force = false}) async {
    if (_store.downloadsTarget != DownloadsTarget.both) return;
    final last = _downloadsAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(hours: 6)) {
      return;
    }
    _downloadsAt = DateTime.now();
    try {
      final chapters = await _ref.read(syncDisconnectProvider).serverChapters();
      if (chapters == null || chapters.isEmpty) return;
      final services = await _ref.read(localCollectionServicesProvider.future);
      attachServerPages(_ref, services.downloads);
      for (final chapter in chapters) {
        final series = await services.catalog.find(chapter.seriesId);
        await services.downloads.enqueue(
          LocalDownloadRequest(
            seriesId: chapter.seriesId,
            title: chapter.seriesTitle,
            chapterId: chapter.chapterId,
            chapterTitle: chapter.chapterTitle,
            pages: const [],
            source: series?.source,
          ),
        );
      }
    } catch (_) {
      // Next time; the server keeps them meanwhile.
    }
  }
}

final serverMirrorProvider = Provider<ServerMirror>((ref) {
  final mirror = ServerMirror(ref);
  ref.onDispose(mirror.dispose);
  return mirror;
});
