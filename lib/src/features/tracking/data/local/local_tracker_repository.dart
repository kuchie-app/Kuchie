// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:math';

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

/// Tracker ids as a Suwayomi server numbers them, so records read alike.
const kMyAnimeListTrackerId = 1;

/// Status values as Suwayomi gives MyAnimeList's.
abstract final class MalStatus {
  static const reading = 1;
  static const completed = 2;
  static const onHold = 3;
  static const dropped = 4;
  static const planToRead = 6;
  static const rereading = 7;

  static int fromRemote(MalListStatus s) => s.rereading
      ? rereading
      : switch (s.status) {
          'completed' => completed,
          'on_hold' => onHold,
          'dropped' => dropped,
          'plan_to_read' => planToRead,
          _ => reading,
        };

  /// MAL's status text; Rereading is Reading with the reread flag.
  static String toRemote(int status) => switch (status) {
    completed => 'completed',
    onHold => 'on_hold',
    dropped => 'dropped',
    planToRead => 'plan_to_read',
    _ => 'reading',
  };
}

/// MAL's YYYY-MM-DD as the screens' epoch milliseconds ("0" when unset).
String malDateToEpoch(String? date) {
  final parts = date?.split('-');
  if (parts == null || parts.length != 3) return '0';
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return '0';
  return DateTime(y, m, d).millisecondsSinceEpoch.toString();
}

/// The screens' epoch milliseconds as MAL's YYYY-MM-DD; null when unset.
String? epochToMalDate(String epoch) {
  final ms = int.tryParse(epoch);
  if (ms == null || ms <= 0) return null;
  final day = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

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
/// it Completed (with today as finish). Never lowers progress.
LocalTrackRecord withReadProgress(
  LocalTrackRecord record,
  double chapters, {
  String? today,
}) {
  final total = record.totalChapters;
  final read = total > 0 && chapters > total ? total.toDouble() : chapters;
  if (read <= record.lastChapterRead) return record;
  final day = today ?? todayEpoch();
  var status = record.status;
  var start = record.startDate;
  var finish = record.finishDate;
  if (status != MalStatus.completed) {
    if (total > 0 && read >= total) {
      status = MalStatus.completed;
      if (finish == '0') finish = day;
    } else if (status != MalStatus.rereading) {
      status = MalStatus.reading;
    }
    if (start == '0' && status != MalStatus.rereading) start = day;
  }
  return record.copyWith(
    lastChapterRead: read,
    status: status,
    startDate: start,
    finishDate: finish,
  );
}

/// [record] with the user's entry from MAL; dates MAL left out stay as they
/// were, since MAL cannot clear one.
LocalTrackRecord withRemoteStatus(LocalTrackRecord record, MalListStatus s) {
  final start = malDateToEpoch(s.startDate);
  final finish = malDateToEpoch(s.finishDate);
  return record.copyWith(
    status: MalStatus.fromRemote(s),
    score: s.score.toDouble(),
    lastChapterRead: s.chaptersRead.toDouble(),
    startDate: start == '0' ? record.startDate : start,
    finishDate: finish == '0' ? record.finishDate : finish,
  );
}

/// Opens [authorize] in a sign-in sheet and gives the URL it was sent back
/// to, or null when the user closed it.
typedef WebSignInOpener = Future<Uri?> Function(Uri authorize);

/// Kuchie's own trackers, in both modes: Kuchie talks to each one itself
/// and keeps the records on this iPhone. A server's trackers are not used.
class LocalTrackerRepository implements TrackerRepository {
  LocalTrackerRepository(
    this._ref, {
    MyAnimeListApi? api,
    LocalTrackStore? store,
    this.localLibrary = true,
  }) : _api = api ?? MyAnimeListApi(),
       _store = store ?? LocalTrackStore.instance;

  final Ref _ref;
  final MyAnimeListApi _api;
  final LocalTrackStore _store;

  /// Whether the series are Local mode's; false for a server's series.
  final bool localLibrary;

  // Shared, as both modes use one sign-in.
  static Future<MalTokens>? _refreshing;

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

  static final _tracker = (
    name: 'MyAnimeList',
    icon: 'https://cdn.myanimelist.net/img/sp/icon/apple-touch-icon-256.png',
  );

  // ---- Sign-in ----

  Future<MalTokens?> _tokens() async {
    final raw = await _store.token(kMyAnimeListTrackerId);
    if (raw == null) return null;
    try {
      return MalTokens.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<void> _saveTokens(MalTokens tokens) =>
      _store.setToken(kMyAnimeListTrackerId, jsonEncode(tokens.toJson()));

  /// Signs in through MAL's own page; false when the user closed it.
  Future<bool> signIn(int trackerId, WebSignInOpener open) async {
    final verifier = MyAnimeListApi.newVerifier();
    final state = MyAnimeListApi.newVerifier(Random.secure()).substring(0, 24);
    final back = await open(
      _api.authorizeUrl(verifier: verifier, state: state),
    );
    if (back == null) return false;
    final code = back.queryParameters['code'];
    if (back.queryParameters['state'] != state || code == null) {
      throw MalException(back.queryParameters['error'] ?? 'sign-in failed');
    }
    await _saveTokens(await _api.exchangeCode(code: code, verifier: verifier));
    return true;
  }

  Future<T> _signedIn<T>(Future<T> Function(String token) call) async {
    var tokens = await _tokens();
    if (tokens == null) throw const MalUnauthorized();
    if (tokens.expiresAt.isBefore(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      tokens = await _refresh(tokens);
    }
    try {
      return await call(tokens.access);
    } on MalUnauthorized {
      return call((await _refresh(tokens)).access);
    }
  }

  Future<MalTokens> _refresh(MalTokens old) => _refreshing ??= () async {
    try {
      final fresh = await _api.refresh(old.refresh);
      await _saveTokens(fresh);
      return fresh;
    } on MalUnauthorized {
      await _store.markExpired(kMyAnimeListTrackerId);
      _ref.invalidate(trackersProvider);
      rethrow;
    } finally {
      _refreshing = null;
    }
  }();

  @override
  Future<List<Fragment$TrackerDto>?> getTrackers() async {
    final loggedIn = await _store.token(kMyAnimeListTrackerId) != null;
    return [
      Fragment$TrackerDto(
        id: kMyAnimeListTrackerId,
        name: _tracker.name,
        icon: _tracker.icon,
        isLoggedIn: loggedIn,
        isTokenExpired: loggedIn && await _store.expired(kMyAnimeListTrackerId),
        supportsTrackDeletion: true,
        supportsPrivateTracking: false,
        supportsReadingDates: true,
        scores: [for (var i = 0; i <= 10; i++) '$i'],
        statuses: [
          for (final (name, value) in const [
            ('Reading', MalStatus.reading),
            ('Completed', MalStatus.completed),
            ('On hold', MalStatus.onHold),
            ('Dropped', MalStatus.dropped),
            ('Plan to read', MalStatus.planToRead),
            ('Rereading', MalStatus.rereading),
          ])
            Fragment$TrackerDto$statuses(name: name, value: value),
        ],
      ),
    ];
  }

  @override
  Future<void> loginOAuth({
    required int trackerId,
    required String callbackUrl,
  }) => throw UnsupportedError('Local mode signs in with signIn');

  @override
  Future<void> loginCredentials({
    required int trackerId,
    required String username,
    required String password,
  }) => throw UnsupportedError('Local mode signs in with signIn');

  /// Forgets the sign-in; the records stay, as in Mihon.
  @override
  Future<void> logout(int trackerId) =>
      _store.setToken(kMyAnimeListTrackerId, null);

  // ---- Titles ----

  @override
  Future<List<Fragment$TrackSearchDto>?> search({
    required int trackerId,
    required String query,
  }) async => [
    for (final manga in await _signedIn((t) => _api.search(t, query)))
      Fragment$TrackSearchDto(
        remoteId: '${manga.id}',
        title: manga.title,
        coverUrl: manga.cover,
        publishingType: _words(manga.mediaType),
        publishingStatus: _words(manga.status),
        summary: manga.synopsis,
        trackingUrl: manga.url,
      ),
  ];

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

  /// Sends [next] to MAL where it differs from [before]; returns what MAL
  /// keeps.
  Future<LocalTrackRecord> _push(
    LocalTrackRecord before,
    LocalTrackRecord next,
  ) async {
    final remoteId = int.parse(next.remoteId);
    final statusChanged = next.status != before.status;
    final startDate = next.startDate != before.startDate
        ? epochToMalDate(next.startDate)
        : null;
    final finishDate = next.finishDate != before.finishDate
        ? epochToMalDate(next.finishDate)
        : null;
    final answer = await _signedIn(
      (t) => _api.updateStatus(
        t,
        remoteId,
        status: statusChanged ? MalStatus.toRemote(next.status) : null,
        rereading: statusChanged ? next.status == MalStatus.rereading : null,
        score: next.score != before.score ? next.score.toInt() : null,
        chaptersRead: next.lastChapterRead != before.lastChapterRead
            ? next.lastChapterRead.toInt()
            : null,
        startDate: startDate,
        finishDate: finishDate,
      ),
    );
    return withRemoteStatus(next, answer);
  }

  @override
  Future<Fragment$TrackRecordDto> bind({
    required int mangaId,
    required int trackerId,
    required String remoteId,
    required bool private,
  }) async {
    final remote = await _signedIn((t) => _api.manga(t, int.parse(remoteId)));
    final read = await _readProgress(mangaId);
    var record = LocalTrackRecord(
      mangaId: mangaId,
      trackerId: kMyAnimeListTrackerId,
      remoteId: remoteId,
      title: remote.title,
      remoteUrl: remote.url,
      totalChapters: remote.chapters,
    );
    if (remote.listStatus case final status?) {
      // On the list already: MAL's entry, moved on if this iPhone read more.
      record = withRemoteStatus(record, status);
      final ahead = withReadProgress(record, read);
      if (!identical(ahead, record)) record = await _push(record, ahead);
    } else {
      // A new entry: Plan to read, or Reading from what was read here.
      final empty = record.copyWith(status: -1);
      record = withReadProgress(
        record.copyWith(status: MalStatus.planToRead),
        read,
      );
      record = await _push(empty, record);
    }
    await _store.put(record);
    _changed(mangaId, membership: true);
    return record.toDto();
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
    return copy.toDto();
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
    var next = before;
    if (lastChapterRead != null) {
      next = status == null && lastChapterRead > before.lastChapterRead
          ? withReadProgress(next, lastChapterRead)
          : next.copyWith(lastChapterRead: lastChapterRead);
    }
    next = next.copyWith(
      status: status,
      score: scoreString == null ? null : double.tryParse(scoreString),
      startDate: startDate,
      finishDate: finishDate,
    );
    final saved = await _push(before, next);
    await _store.put(saved);
    _changed(saved.mangaId, membership: _nodeChanged(before, saved));
  }

  @override
  Future<void> unbind({required int recordId, bool? deleteRemoteTrack}) async {
    final record = _store.record(recordId);
    if (record == null) return;
    if (deleteRemoteTrack ?? false) {
      await _signedIn((t) => _api.deleteStatus(t, int.parse(record.remoteId)));
    }
    await _store.remove(recordId);
    _changed(record.mangaId, membership: true);
  }

  @override
  Future<void> fetch(int recordId) async {
    final before = _store.record(recordId);
    if (before == null) return;
    final remote = await _signedIn(
      (t) => _api.manga(t, int.parse(before.remoteId)),
    );
    var next = before.copyWith(
      title: remote.title,
      totalChapters: remote.chapters,
    );
    if (remote.listStatus case final status?) {
      next = withRemoteStatus(next, status);
    }
    await _store.put(next);
    _changed(next.mangaId, membership: _nodeChanged(before, next));
  }

  /// Sends what was read here to every tracker the series is bound to.
  @override
  Future<void> trackProgress(int mangaId) async {
    await _store.load();
    final records = _store.recordsFor(mangaId);
    if (records.isEmpty || await _tokens() == null) return;
    final read = await _readProgress(mangaId);
    for (final before in records) {
      final next = withReadProgress(before, read);
      if (identical(next, before)) continue;
      final saved = await _push(before, next);
      await _store.put(saved);
      _changed(mangaId, membership: _nodeChanged(before, saved));
    }
  }

  @override
  Future<List<Fragment$TrackRecordDto>?> getMangaTrackRecords(
    int mangaId,
  ) async {
    await _store.load();
    return [for (final record in _store.recordsFor(mangaId)) record.toDto()];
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
