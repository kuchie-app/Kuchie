import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../global_providers/global_providers.dart';
import '../domain/sync_method.dart';

/// What the reader chose to sync (Sync → Suwayomi → What to sync).
enum SyncDataKind {
  library,
  progress,
  bookmarks,
  readerMeta,
  seriesMeta;

  String get preferenceKey => 'sync.prefs.$name';
}

/// What a server connection keeps on this iPhone, for when the server
/// can't be reached or is disconnected (Kuchie 2.1).
enum KeepOnIphone {
  stores(true),
  extensions(true),
  library(true);

  const KeepOnIphone(this.byDefault);

  /// Ticked when connecting.
  final bool byDefault;

  String get preferenceKey => 'sync.keep.$name';
}

/// Where chapters downloaded from the server's screens are kept, chosen
/// when connecting and in Sync settings.
enum DownloadsTarget {
  /// On the server only, as Suwayomi downloads. The default.
  server,

  /// On this iPhone only, in the Local library, readable without the server.
  iphone,

  /// On the server, with a copy on this iPhone; the server's own downloads
  /// are copied here too.
  both;

  static DownloadsTarget? fromName(String? name) =>
      values.where((target) => target.name == name).firstOrNull;

  bool get onServer => this != iphone;
  bool get onIphone => this != server;
}

/// What the first sync does with two different libraries (design 3.3).
/// Reading progress has its own ([SyncStateStore.progressChoice]). Bookmarks,
/// rating, tags, notes and reader settings merge; the chosen side wins where
/// both have a value.
enum ConnectChoice {
  /// Keep everything from both.
  merge,

  /// The server's library replaces this iPhone's. Downloads stay.
  useServer,

  /// This iPhone's library replaces the server's.
  useLocal;

  static ConnectChoice? fromName(String? name) =>
      values.where((choice) => choice.name == name).firstOrNull;
}

/// Sync's own small state, kept in SharedPreferences under `sync.`.
///
/// The server's address and credentials are not here: Sync uses the same
/// connection settings as the rest of the app (design decision 9.2). The
/// backup address is the existing LAN/external pair (`ServerLanUrl`,
/// `ServerExternalUrl`).
class SyncStateStore {
  SyncStateStore(this._prefs);

  final SharedPreferences _prefs;

  static const methodKey = 'sync.method';
  static const serverIdentityKey = 'sync.suwayomi.serverIdentity';
  static const userIdKey = 'sync.suwayomi.userId';
  static const lastSuccessAtKey = 'sync.lastSuccessAt';
  static const lastErrorKey = 'sync.lastError';
  static const chapterCursorKey = 'sync.cursor.chapters';
  static const explainerSeenKey = 'sync.explainerSeen';
  static const connectChoiceKey = 'sync.suwayomi.connectChoice';
  static const progressChoiceKey = 'sync.suwayomi.progressChoice';
  static const progressSeriesKey = 'sync.suwayomi.progressSeries';
  static const lastFullSyncAtKey = 'sync.lastFullSyncAt';
  static const logKey = 'sync.log';
  static const seriesErrorsKey = 'sync.seriesErrors';
  static const moveSuggestedKey = 'sync.moveSuggested';
  static const disconnectAfterSavingKey = 'sync.disconnectAfterSaving';
  static const pausedKey = 'sync.paused';
  static const storesRefreshedAtKey = 'sync.storesRefreshedAt';
  static const serverUiKey = 'sync.serverUi';
  static const downloadsTargetKey = 'sync.downloadsTarget';

  /// Before 2.2 a checkbox: a copy of the server's downloads here.
  static const _legacyKeepDownloadsKey = 'sync.keep.downloads';

  /// Cycles the sync log keeps (design 3.2, Advanced → Sync log).
  static const logLength = 200;

  /// Keys that belong to the connected server; cleared on disconnect.
  static const _serverKeys = [
    connectChoiceKey,
    progressChoiceKey,
    progressSeriesKey,
    serverIdentityKey,
    userIdKey,
    lastSuccessAtKey,
    lastErrorKey,
    chapterCursorKey,
    lastFullSyncAtKey,
    logKey,
    seriesErrorsKey,
    moveSuggestedKey,
    disconnectAfterSavingKey,
    pausedKey,
    serverUiKey,
    'sync.keep.stores',
    'sync.keep.extensions',
    'sync.keep.library',
    _legacyKeepDownloadsKey,
    downloadsTargetKey,
  ];

  SyncMethod get method => SyncMethod.fromName(_prefs.getString(methodKey));

  /// Sync turned off by the reader with the server kept: nothing reaches
  /// the server until it is turned on again, without connecting anew.
  bool get paused => _prefs.getBool(pausedKey) ?? false;

  Future<void> setPaused(bool paused) =>
      paused ? _prefs.setBool(pausedKey, true) : _prefs.remove(pausedKey);

  /// Whether the app shows the server's own screens (Kuchie 1.2.1's Server
  /// collection) while connected. Off while connecting, until the flow
  /// opens the server library; on for servers connected before 2.1.
  bool get serverUi => _prefs.getBool(serverUiKey) ?? true;

  Future<void> setServerUi(bool on) => _prefs.setBool(serverUiKey, on);

  /// Whether [kind] is kept on this iPhone while connected.
  bool keeps(KeepOnIphone kind) =>
      _prefs.getBool(kind.preferenceKey) ?? kind.byDefault;

  Future<void> setKeeps(KeepOnIphone kind, bool keep) =>
      _prefs.setBool(kind.preferenceKey, keep);

  /// Where downloads from the server's screens go.
  DownloadsTarget get downloadsTarget =>
      DownloadsTarget.fromName(_prefs.getString(downloadsTargetKey)) ??
      (_prefs.getBool(_legacyKeepDownloadsKey) == true
          ? DownloadsTarget.both
          : DownloadsTarget.server);

  Future<void> setDownloadsTarget(DownloadsTarget target) async {
    await _prefs.setString(downloadsTargetKey, target.name);
    await _prefs.remove(_legacyKeepDownloadsKey);
  }

  /// When the extension stores here were last read again for source ids.
  DateTime? get storesRefreshedAt =>
      switch (_prefs.getInt(storesRefreshedAtKey)) {
        final int millis => DateTime.fromMillisecondsSinceEpoch(
          millis,
          isUtc: true,
        ),
        null => null,
      };

  Future<void> setStoresRefreshedAt(DateTime at) =>
      _prefs.setInt(storesRefreshedAtKey, at.millisecondsSinceEpoch);

  Future<void> setMethod(SyncMethod method) => method == SyncMethod.none
      ? _prefs.remove(methodKey)
      : _prefs.setString(methodKey, method.name);

  /// The Kuchie instance ID stored on the server (global meta
  /// `kKuchieServerIdMetaKey`) when it was connected. Another value at the
  /// same address means a different or reset server.
  String? get serverIdentity => _prefs.getString(serverIdentityKey);

  Future<void> setServerIdentity(String identity) =>
      _prefs.setString(serverIdentityKey, identity);

  /// The account synced as, on servers with several users.
  String? get userId => _prefs.getString(userIdKey);

  Future<void> setUserId(String? userId) => userId == null
      ? _prefs.remove(userIdKey)
      : _prefs.setString(userIdKey, userId);

  DateTime? get lastSuccessAt => switch (_prefs.getInt(lastSuccessAtKey)) {
    final int millis => DateTime.fromMillisecondsSinceEpoch(
      millis,
      isUtc: true,
    ),
    null => null,
  };

  /// The last cycle's error, for the log; cleared by a successful cycle.
  String? get lastError => _prefs.getString(lastErrorKey);

  Future<void> recordSuccess(DateTime at) async {
    await _prefs.setInt(lastSuccessAtKey, at.millisecondsSinceEpoch);
    await _prefs.remove(lastErrorKey);
  }

  Future<void> recordError(String message) =>
      _prefs.setString(lastErrorKey, message);

  /// Server time, in seconds, of the newest `lastReadAt` already pulled
  /// (spike S2: Suwayomi stores seconds).
  int? get chapterCursor => _prefs.getInt(chapterCursorKey);

  Future<void> setChapterCursor(int seconds) =>
      _prefs.setInt(chapterCursorKey, seconds);

  /// The last cycle that compared every chapter, not just recent reads.
  DateTime? get lastFullSyncAt => switch (_prefs.getInt(lastFullSyncAtKey)) {
    final int millis => DateTime.fromMillisecondsSinceEpoch(
      millis,
      isUtc: true,
    ),
    null => null,
  };

  Future<void> setLastFullSyncAt(DateTime at) =>
      _prefs.setInt(lastFullSyncAtKey, at.millisecondsSinceEpoch);

  /// Every kind is synced until the reader turns it off, except rating,
  /// tags and notes, which start off (design 3.4) until the reader turns
  /// them on or the server turns out to hold them already. Combined sources
  /// go with the library.
  bool includes(SyncDataKind kind) =>
      _prefs.getBool(kind.preferenceKey) ?? kind != SyncDataKind.seriesMeta;

  /// Whether [kind] was set, by the reader or by sync, rather than default.
  bool choseIncludes(SyncDataKind kind) =>
      _prefs.containsKey(kind.preferenceKey);

  Future<void> setIncludes(SyncDataKind kind, bool include) =>
      _prefs.setBool(kind.preferenceKey, include);

  /// The last cycles, newest first.
  List<SyncLogEntry> get log {
    final stored = _prefs.getStringList(logKey) ?? const [];
    return [for (final line in stored) ?SyncLogEntry.decode(line)];
  }

  Future<void> appendLog(SyncLogEntry entry) => _prefs.setStringList(logKey, [
    entry.encode(),
    ...(_prefs.getStringList(logKey) ?? const []).take(logLength - 1),
  ]);

  /// Local series id → why the last cycle could not sync it.
  Map<String, String> get seriesErrors {
    final stored = _prefs.getString(seriesErrorsKey);
    if (stored == null) return const {};
    try {
      return switch (jsonDecode(stored)) {
        final Map<String, Object?> map => {
          for (final MapEntry(:key, :value) in map.entries)
            if (value is String) key: value,
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> setSeriesErrors(Map<String, String> errors) => errors.isEmpty
      ? _prefs.remove(seriesErrorsKey)
      : _prefs.setString(seriesErrorsKey, jsonEncode(errors));

  /// What the first sync will do, chosen when connecting; the engine reads
  /// it.
  ConnectChoice? get connectChoice =>
      ConnectChoice.fromName(_prefs.getString(connectChoiceKey));

  Future<void> setConnectChoice(ConnectChoice choice) =>
      _prefs.setString(connectChoiceKey, choice.name);

  /// Whose reading progress the first sync keeps for [progressSeries].
  ConnectChoice get progressChoice =>
      ConnectChoice.fromName(_prefs.getString(progressChoiceKey)) ??
      ConnectChoice.merge;

  /// The server's ids of the series that were on both sides when the reader
  /// chose. Any other series merges: an interrupted first sync has already
  /// put some of them on both sides when it starts again.
  Set<String> get progressSeries =>
      (_prefs.getStringList(progressSeriesKey) ?? const []).toSet();

  Future<void> setProgressChoice(
    ConnectChoice choice, {
    Iterable<String> series = const [],
  }) async {
    await _prefs.setStringList(progressSeriesKey, series.toList());
    await _prefs.setString(progressChoiceKey, choice.name);
  }

  /// Whether the one-time "Move to server" card was answered.
  bool get moveSuggested => _prefs.getBool(moveSuggestedKey) ?? false;

  Future<void> setMoveSuggested() => _prefs.setBool(moveSuggestedKey, true);

  /// Disconnect waits for Save everything to this iPhone to finish.
  bool get disconnectAfterSaving =>
      _prefs.getBool(disconnectAfterSavingKey) ?? false;

  Future<void> setDisconnectAfterSaving() =>
      _prefs.setBool(disconnectAfterSavingKey, true);

  /// Whether the Sync page has played its three-step explainer once.
  bool get explainerSeen => _prefs.getBool(explainerSeenKey) ?? false;

  Future<void> setExplainerSeen() => _prefs.setBool(explainerSeenKey, true);

  /// Disconnect: sync turns off and forgets the server, keeping the
  /// reader's choice of what to sync for next time.
  Future<void> forgetServer() async {
    await setMethod(SyncMethod.none);
    for (final key in _serverKeys) {
      await _prefs.remove(key);
    }
  }
}

/// One cycle in the sync log.
class SyncLogEntry {
  const SyncLogEntry({
    required this.at,
    required this.outcome,
    this.pulled = 0,
    this.pushed = 0,
    this.seriesErrors = 0,
    this.serverOnly = 0,
    this.message,
  });

  final DateTime at;

  /// A `SyncOutcome` name: synced, unreachable, actionNeeded, failed,
  /// cancelled.
  final String outcome;
  final int pulled;
  final int pushed;
  final int seriesErrors;

  /// Series in the library that only the server reads ("Needs server").
  final int serverOnly;
  final String? message;

  String encode() => jsonEncode({
    'at': at.millisecondsSinceEpoch,
    'outcome': outcome,
    'pulled': pulled,
    'pushed': pushed,
    'errors': seriesErrors,
    if (serverOnly > 0) 'serverOnly': serverOnly,
    'message': ?message,
  });

  static SyncLogEntry? decode(String line) {
    try {
      return switch (jsonDecode(line)) {
        {'at': final int at, 'outcome': final String outcome} &&
            final Map map =>
          SyncLogEntry(
            at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
            outcome: outcome,
            pulled: map['pulled'] as int? ?? 0,
            pushed: map['pushed'] as int? ?? 0,
            seriesErrors: map['errors'] as int? ?? 0,
            serverOnly: map['serverOnly'] as int? ?? 0,
            message: map['message'] as String?,
          ),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}

final syncStateStoreProvider = Provider<SyncStateStore>(
  (ref) => SyncStateStore(ref.watch(sharedPreferencesProvider)),
);

/// Where downloads from the server's screens go, kept in [SyncStateStore];
/// screens watch this so a change shows at once.
class DownloadsTargetNotifier extends Notifier<DownloadsTarget> {
  @override
  DownloadsTarget build() => ref.watch(syncStateStoreProvider).downloadsTarget;

  Future<void> set(DownloadsTarget target) async {
    await ref.read(syncStateStoreProvider).setDownloadsTarget(target);
    state = target;
  }
}

final downloadsTargetProvider =
    NotifierProvider<DownloadsTargetNotifier, DownloadsTarget>(
      DownloadsTargetNotifier.new,
    );
