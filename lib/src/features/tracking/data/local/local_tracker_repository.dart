// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';

import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../local_collection/data/local_library_bridge.dart';
import '../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../../manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../../settings/data/server_connection/server_port.dart';
import '../../../settings/data/server_connection/server_url.dart';
import '../graphql/__generated__/query.graphql.dart';
import '../tracker_repository.dart';
import 'local_track_changes.dart';
import 'local_track_store.dart';
import 'my_anime_list.dart';
import 'trackers/anilist_tracker.dart';
import 'trackers/bangumi_tracker.dart';
import 'trackers/comick_tracker.dart';
import 'trackers/kitsu_tracker.dart';
import 'trackers/local_tracker.dart';
import 'trackers/manga_updates_tracker.dart';
import 'trackers/mangabaka_tracker.dart';
import 'trackers/my_anime_list_tracker.dart';
import 'trackers/shikimori_tracker.dart';

export 'trackers/local_tracker.dart'
    show LocalTracker, TrackerSignIn, WebSignInOpener;
export 'trackers/my_anime_list_tracker.dart'
    show MalStatus, epochToMalDate, malDateToEpoch;

/// Tracker ids as a Suwayomi server numbers them, so records read alike.
const kMyAnimeListTrackerId = MyAnimeListTracker.trackerId;

/// Kuchie's trackers, in the order the screens list them.
List<LocalTracker> defaultLocalTrackers({MyAnimeListApi? api}) => [
  MyAnimeListTracker(api: api),
  AniListTracker(),
  KitsuTracker(),
  MangaUpdatesTracker(),
  ShikimoriTracker(),
  BangumiTracker(),
  MangaBakaTracker(),
  ComickTracker(),
];

/// The highest stored score of each tracker, so the Library can compare
/// scores across trackers.
final Map<int, double> kLocalTrackerScoreMax = {
  for (final tracker in defaultLocalTrackers()) tracker.id: tracker.scoreMax,
};

String todayEpoch([DateTime? now]) {
  final day = now ?? DateTime.now();
  return DateTime(
    day.year,
    day.month,
    day.day,
  ).millisecondsSinceEpoch.toString();
}

/// [record] after reading up to [chapters]: Plan to read, On hold and
/// Dropped become Reading (with today as start), and the last chapter makes
/// it Completed (with today as finish). Never lowers progress. Status values
/// are [tracker]'s, MyAnimeList's when it is null.
LocalTrackRecord withReadProgress(
  LocalTrackRecord record,
  double chapters, {
  String? today,
  LocalTracker? tracker,
}) {
  final reading = tracker?.reading ?? MalStatus.reading;
  final completed = tracker?.completed ?? MalStatus.completed;
  final rereading = tracker == null ? MalStatus.rereading : tracker.rereading;
  final total = record.totalChapters;
  final read = total > 0 && chapters > total ? total.toDouble() : chapters;
  if (read <= record.lastChapterRead) return record;
  final day = today ?? todayEpoch();
  var status = record.status;
  var start = record.startDate;
  var finish = record.finishDate;
  if (status != completed) {
    if (total > 0 && read >= total) {
      status = completed;
      if (finish == '0') finish = day;
    } else if (status != rereading) {
      status = reading;
    }
    if (start == '0' && status != rereading) start = day;
  }
  return record.copyWith(
    lastChapterRead: read,
    status: status,
    startDate: start,
    finishDate: finish,
  );
}

/// [record] with the user's entry from the tracker; dates it left out stay
/// as they were, since some trackers cannot clear one.
LocalTrackRecord withEntry(LocalTrackRecord record, TrackerEntry entry) =>
    record.copyWith(
      status: entry.status,
      score: entry.score,
      lastChapterRead: entry.chaptersRead,
      startDate: entry.startDate == '0' ? record.startDate : entry.startDate,
      finishDate: entry.finishDate == '0'
          ? record.finishDate
          : entry.finishDate,
      libraryId: entry.libraryId.isEmpty ? null : entry.libraryId,
      private: entry.private,
    );

/// [record] with the user's entry from MAL.
LocalTrackRecord withRemoteStatus(LocalTrackRecord record, MalListStatus s) =>
    withEntry(
      record,
      TrackerEntry(
        status: MalStatus.fromRemote(s),
        score: s.score.toDouble(),
        chaptersRead: s.chaptersRead.toDouble(),
        startDate: malDateToEpoch(s.startDate),
        finishDate: malDateToEpoch(s.finishDate),
      ),
    );

/// Kuchie's own trackers, in both modes: Kuchie talks to each one itself
/// and keeps the records on this iPhone. A server's trackers are not used.
class LocalTrackerRepository implements TrackerRepository {
  LocalTrackerRepository(
    this._ref, {
    MyAnimeListApi? api,
    List<LocalTracker>? trackers,
    LocalTrackStore? store,
    this.localLibrary = true,
  }) : _trackers = trackers ?? defaultLocalTrackers(api: api),
       _store = store ?? LocalTrackStore.instance;

  final Ref _ref;
  final List<LocalTracker> _trackers;
  final LocalTrackStore _store;

  /// Whether the series are Local mode's; false for a server's series.
  final bool localLibrary;

  // Shared, as both modes use one sign-in.
  static final _refreshing = <int, Future<TrackerSession>>{};

  /// Reads the records once, so [withOwnRecords] can answer at once.
  Future<void> ready() => _store.load();

  /// [manga] with the records kept here in place of the server's. Call
  /// after [ready].
  MangaDto withOwnRecords(MangaDto manga) => manga.copyWith(
    trackRecords: manga.trackRecords.copyWith(nodes: _nodes(manga.id)),
  );

  List<Fragment$MangaDto$trackRecords$nodes> _nodes(int mangaId) => [
    for (final record in _store.recordsFor(mangaId))
      Fragment$MangaDto$trackRecords$nodes.fromJson(record.toMangaNode()),
  ];

  @override
  GraphQLClient get client =>
      throw UnsupportedError('Local mode has no server');

  LocalTracker _tracker(int trackerId) => _trackers.firstWhere(
    (t) => t.id == trackerId,
    orElse: () => throw StateError('Unknown tracker $trackerId'),
  );

  /// Trackers on their way, shown but not usable yet.
  List<({String name, String icon})> get comingSoon => [
    for (final tracker in _trackers)
      if (!tracker.available && tracker.comingSoon)
        (name: tracker.name, icon: tracker.icon),
  ];

  /// Whether [trackerId] signs in with a username and password.
  bool usesPassword(int trackerId) =>
      _tracker(trackerId).signIn == TrackerSignIn.password;

  // ---- Sign-in ----

  Future<TrackerSession?> _session(int trackerId) async {
    final raw = await _store.token(trackerId);
    if (raw == null) return null;
    try {
      return TrackerSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<void> _saveSession(int trackerId, TrackerSession session) =>
      _store.setToken(trackerId, jsonEncode(session.toJson()));

  /// Signs in through the tracker's own page; false when the user closed
  /// it.
  Future<bool> signIn(int trackerId, WebSignInOpener open) async {
    final session = await _tracker(trackerId).signInOnWeb(open);
    if (session == null) return false;
    await _saveSession(trackerId, session);
    return true;
  }

  Future<T> _signedIn<T>(
    LocalTracker tracker,
    Future<T> Function(TrackerSession session) call,
  ) async {
    var session = await _session(tracker.id);
    if (session == null) throw TrackerUnauthorized(tracker.name);
    if (session.expiresSoon) session = await _refresh(tracker, session);
    try {
      return await call(session);
    } on TrackerUnauthorized {
      return call(await _refresh(tracker, session));
    }
  }

  Future<TrackerSession> _refresh(LocalTracker tracker, TrackerSession old) =>
      _refreshing[tracker.id] ??= () async {
        try {
          // Another call refreshed since [old] was read: its token is the
          // one to use. A refresh token works once at MangaBaka, Comick and
          // Shikimori; sending a spent one signs the user out.
          final current = await _session(tracker.id) ?? old;
          if (current.access != old.access && !current.expiresSoon) {
            return current;
          }
          final fresh = await tracker.refresh(current);
          await _saveSession(tracker.id, fresh);
          return fresh;
        } on TrackerUnauthorized {
          await _store.markExpired(tracker.id);
          _ref.invalidate(trackersProvider);
          rethrow;
        } finally {
          // After the map holds this refresh, even when it ends at once.
          scheduleMicrotask(() {
            _refreshing.remove(tracker.id);
          });
        }
      }();

  @override
  Future<List<Fragment$TrackerDto>?> getTrackers() async => [
    for (final tracker in _trackers)
      if (tracker.available) await _trackerDto(tracker),
  ];

  Future<Fragment$TrackerDto> _trackerDto(LocalTracker tracker) async {
    final session = await _session(tracker.id);
    final loggedIn = session != null;
    return Fragment$TrackerDto(
      id: tracker.id,
      name: tracker.name,
      icon: tracker.icon,
      isLoggedIn: loggedIn,
      isTokenExpired: loggedIn && await _store.expired(tracker.id),
      supportsTrackDeletion: tracker.supportsDeletion,
      supportsPrivateTracking: tracker.supportsPrivate,
      supportsReadingDates: tracker.supportsReadingDates,
      scores: tracker.scores(session),
      statuses: [
        for (final (name, value) in tracker.statuses)
          Fragment$TrackerDto$statuses(name: name, value: value),
      ],
    );
  }

  @override
  Future<void> loginOAuth({
    required int trackerId,
    required String callbackUrl,
  }) => throw UnsupportedError('Kuchie signs in with signIn');

  @override
  Future<void> loginCredentials({
    required int trackerId,
    required String username,
    required String password,
  }) async {
    final session = await _tracker(
      trackerId,
    ).signInWithPassword(username.trim(), password);
    await _saveSession(trackerId, session);
  }

  /// Forgets the sign-in; the records stay, as in Mihon.
  @override
  Future<void> logout(int trackerId) => _store.setToken(trackerId, null);

  // ---- Titles ----

  @override
  Future<List<Fragment$TrackSearchDto>?> search({
    required int trackerId,
    required String query,
  }) async {
    final tracker = _tracker(trackerId);
    final text = query.trim();
    if (text.isEmpty) return const [];
    // iOS may capitalise the first letter: Id:123 works too.
    final byId = RegExp(
      r'^id:\s*(\S+)$',
      caseSensitive: false,
    ).firstMatch(text);
    final titles = await _signedIn(
      tracker,
      (s) async => byId != null
          ? [await tracker.title(s, byId.group(1)!)]
          : await tracker.search(s, text),
    );
    return [
      for (final title in titles)
        Fragment$TrackSearchDto(
          remoteId: title.remoteId,
          title: title.title,
          coverUrl: title.cover,
          publishingType: _words(title.type),
          publishingStatus: _words(title.status),
          summary: title.summary,
          trackingUrl: title.url,
        ),
    ];
  }

  /// currently_publishing → Currently publishing.
  static String _words(String value) {
    final text = value.replaceAll('_', ' ');
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  /// The highest chapter number read in this series.
  Future<double> _readProgress(int mangaId) async {
    final chapters =
        (await _ref.read(mangaBookRepositoryProvider).getKnownChapters([
          mangaId,
        ]))[mangaId] ??
        const [];
    var best = 0.0;
    for (final chapter in chapters) {
      if (chapter.user.isRead && chapter.chapterNumber > best) {
        best = chapter.chapterNumber;
      }
    }
    return best.floorToDouble();
  }

  /// Sends [next] to the tracker; [before] is null for a title not on the
  /// user's list yet. Returns what the tracker keeps.
  Future<LocalTrackRecord> _push(
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final tracker = _tracker(next.trackerId);
    final entry = await _signedIn(
      tracker,
      (s) => tracker.save(s, before, next),
    );
    return withEntry(next, entry);
  }

  Future<Fragment$TrackRecordDto> _dto(LocalTrackRecord record) async {
    final tracker = _tracker(record.trackerId);
    final session = await _session(record.trackerId);
    return record.toDto(
      displayScore: tracker.displayScore(record.score, session),
    );
  }

  @override
  Future<Fragment$TrackRecordDto> bind({
    required int mangaId,
    required int trackerId,
    required String remoteId,
    required bool private,
  }) async {
    final tracker = _tracker(trackerId);
    final remote = await _signedIn(tracker, (s) => tracker.title(s, remoteId));
    final read = await _readProgress(mangaId);
    var record = LocalTrackRecord(
      mangaId: mangaId,
      trackerId: trackerId,
      remoteId: remoteId,
      title: remote.title,
      remoteUrl: remote.url,
      totalChapters: remote.totalChapters,
      private: private && tracker.supportsPrivate,
    );
    if (remote.entry case final entry?) {
      // On the list already: its entry, moved on if this iPhone read more.
      record = withEntry(record, entry);
      final ahead = withReadProgress(record, read, tracker: tracker);
      if (!identical(ahead, record)) record = await _push(record, ahead);
    } else {
      // A new entry: Plan to read, or Reading from what was read here.
      record = withReadProgress(
        record.copyWith(status: tracker.planToRead),
        read,
        tracker: tracker,
      );
      record = await _push(null, record);
    }
    await _store.put(record);
    _changed(mangaId, membership: true);
    return _dto(record);
  }

  @override
  Future<Fragment$TrackRecordDto> bindRecord({
    required int mangaId,
    required int trackRecordId,
  }) async {
    final source = _store.record(trackRecordId);
    if (source == null) throw StateError('Track record not found');
    final copy = source.copyWith(mangaId: mangaId);
    await _store.put(copy);
    _changed(mangaId, membership: true);
    return _dto(copy);
  }

  @override
  Future<bool> supportsBindTrackRecord() async => true;

  @override
  Future<Fragment$TrackRecordDto> copyRecord({
    required int toMangaId,
    required Fragment$TrackRecordDto record,
    required bool useBindTrackRecord,
  }) => bindRecord(mangaId: toMangaId, trackRecordId: record.id);

  @override
  Future<void> update({
    required int recordId,
    int? status,
    String? scoreString,
    double? lastChapterRead,
    String? startDate,
    String? finishDate,
    bool? private,
  }) async {
    final before = _store.record(recordId);
    if (before == null) throw StateError('Track record not found');
    final tracker = _tracker(before.trackerId);
    var next = before;
    if (lastChapterRead != null) {
      next = status == null && lastChapterRead > before.lastChapterRead
          ? withReadProgress(next, lastChapterRead, tracker: tracker)
          : next.copyWith(lastChapterRead: lastChapterRead);
    }
    next = next.copyWith(
      status: status,
      score: scoreString == null
          ? null
          : tracker.scoreValue(scoreString, await _session(tracker.id)),
      startDate: startDate,
      finishDate: finishDate,
      private: private,
    );
    final saved = await _push(before, next);
    await _store.put(saved);
    _changed(saved.mangaId, membership: _nodeChanged(before, saved));
  }

  @override
  Future<void> unbind({required int recordId, bool? deleteRemoteTrack}) async {
    final record = _store.record(recordId);
    if (record == null) return;
    final tracker = _tracker(record.trackerId);
    if ((deleteRemoteTrack ?? false) && tracker.supportsDeletion) {
      await _signedIn(tracker, (s) => tracker.delete(s, record));
    }
    await _store.remove(recordId);
    _changed(record.mangaId, membership: true);
  }

  @override
  Future<void> fetch(int recordId) async {
    final before = _store.record(recordId);
    if (before == null) return;
    final tracker = _tracker(before.trackerId);
    final remote = await _signedIn(
      tracker,
      (s) => tracker.title(s, before.remoteId),
    );
    var next = before.copyWith(
      title: remote.title,
      totalChapters: remote.totalChapters,
    );
    if (remote.entry case final entry?) next = withEntry(next, entry);
    await _store.put(next);
    _changed(next.mangaId, membership: _nodeChanged(before, next));
  }

  /// Sends what was read here to every tracker the series is bound to and
  /// signed in to.
  @override
  Future<void> trackProgress(int mangaId) async {
    await _store.load();
    final records = _store.recordsFor(mangaId);
    if (records.isEmpty) return;
    double? read;
    Object? failure;
    StackTrace? failureStack;
    for (final before in records) {
      if (await _session(before.trackerId) == null) continue;
      final tracker = _tracker(before.trackerId);
      read ??= await _readProgress(mangaId);
      final next = withReadProgress(before, read, tracker: tracker);
      if (identical(next, before)) continue;
      // One tracker failing (offline, signed out) does not hold the others
      // back; its record stays as it was, to be sent next time.
      try {
        final saved = await _push(before, next);
        await _store.put(saved);
        _changed(mangaId, membership: _nodeChanged(before, saved));
      } on Object catch (e, stack) {
        failure ??= e;
        failureStack ??= stack;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
  }

  @override
  Future<List<Fragment$TrackRecordDto>?> getMangaTrackRecords(
    int mangaId,
  ) async {
    await _store.load();
    return [
      for (final record in _store.recordsFor(mangaId)) await _dto(record),
    ];
  }

  static bool _nodeChanged(LocalTrackRecord a, LocalTrackRecord b) =>
      a.status != b.status || a.score != b.score || a.title != b.title;

  /// Shows the change on the series page, and in the Library when what it
  /// reads (bound trackers, status, score) changed.
  void _changed(int mangaId, {required bool membership}) {
    // mangaTrackRecordsProvider is not invalidated here: it reads this
    // repository, so Riverpod refuses it as a circular dependency. The
    // Tracking sheet asks for the records again when it opens or refreshes.
    _ref.read(localTrackChangesProvider).add((
      mangaId: mangaId,
      records: _nodes(mangaId),
      library: membership,
    ));
    // A server's Library listens to the change itself.
    if (membership && localLibrary) {
      _ref.read(localLibraryActionsProvider).changed?.call();
      _ref.invalidate(localLibraryIndexProvider);
    }
  }
}

/// Kept alive, so a sign-in or an upload outlives the screen that began it.
final localTrackerRepositoryProvider = Provider<LocalTrackerRepository>(
  LocalTrackerRepository.new,
);

/// Server mode's trackers: Kuchie's own, with records kept per server. The
/// server's trackers and its bound records are not used.
final serverTrackerRepositoryProvider = Provider<LocalTrackerRepository>((ref) {
  final server = localLibraryId(
    'tracking:${ref.watch(serverUrlProvider)}:${ref.watch(serverPortProvider)}'
    ':${ref.watch(serverPortToggleProvider)}',
  );
  return LocalTrackerRepository(
    ref,
    store: LocalTrackStore.forServer(server),
    localLibrary: false,
  );
});
