// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../local_track_store.dart';
import '../my_anime_list.dart';
import 'local_tracker.dart';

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

class MyAnimeListTracker extends LocalTracker {
  MyAnimeListTracker({MyAnimeListApi? api}) : _api = api ?? MyAnimeListApi();

  final MyAnimeListApi _api;

  static const trackerId = 1;

  @override
  int get id => trackerId;
  @override
  String get name => 'MyAnimeList';
  @override
  String get icon => 'asset:assets/trackers/mal.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;

  @override
  List<(String, int)> get statuses => const [
    ('Reading', MalStatus.reading),
    ('Completed', MalStatus.completed),
    ('On hold', MalStatus.onHold),
    ('Dropped', MalStatus.dropped),
    ('Plan to read', MalStatus.planToRead),
    ('Rereading', MalStatus.rereading),
  ];
  @override
  int get reading => MalStatus.reading;
  @override
  int get completed => MalStatus.completed;
  @override
  int get planToRead => MalStatus.planToRead;
  @override
  int get rereading => MalStatus.rereading;

  @override
  double get scoreMax => 10;
  @override
  List<String> scores(TrackerSession? session) => wholeScores(10);
  @override
  double scoreValue(String picked, TrackerSession? session) =>
      double.tryParse(picked) ?? 0;
  @override
  String displayScore(double score, TrackerSession? session) =>
      score.toInt().toString();

  static TrackerSession _session(MalTokens tokens) => TrackerSession(
    access: tokens.access,
    refresh: tokens.refresh,
    expiresAt: tokens.expiresAt,
  );

  @override
  Future<TrackerSession?> signInOnWeb(WebSignInOpener open) async {
    final verifier = MyAnimeListApi.newVerifier();
    final state = randomToken(24);
    final back = await open(
      _api.authorizeUrl(verifier: verifier, state: state),
    );
    if (back == null) return null;
    final code = oauthCode(name, back, state);
    return _session(await _api.exchangeCode(code: code, verifier: verifier));
  }

  @override
  Future<TrackerSession> refresh(TrackerSession session) async =>
      _session(await _api.refresh(session.refresh));

  static TrackerTitle _title(MalManga manga) => TrackerTitle(
    remoteId: '${manga.id}',
    title: manga.title,
    url: manga.url,
    cover: manga.cover,
    summary: manga.synopsis,
    totalChapters: manga.chapters,
    type: manga.mediaType,
    status: manga.status,
    entry: manga.listStatus == null ? null : _entry(manga.listStatus!),
  );

  static TrackerEntry _entry(MalListStatus s) => TrackerEntry(
    status: MalStatus.fromRemote(s),
    score: s.score.toDouble(),
    chaptersRead: s.chaptersRead.toDouble(),
    startDate: malDateToEpoch(s.startDate),
    finishDate: malDateToEpoch(s.finishDate),
  );

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async => [
    for (final manga in await _api.search(session.access, query)) _title(manga),
  ];

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async =>
      _title(await _api.manga(session.access, int.parse(remoteId)));

  /// Sends only what changed; MAL cannot clear a date, so one cleared here
  /// stays there.
  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final old =
        before ?? next.copyWith(status: -1, score: -1, lastChapterRead: -1);
    final statusChanged = next.status != old.status;
    final answer = await _api.updateStatus(
      session.access,
      int.parse(next.remoteId),
      status: statusChanged ? MalStatus.toRemote(next.status) : null,
      rereading: statusChanged ? next.status == MalStatus.rereading : null,
      score: next.score != old.score ? next.score.toInt() : null,
      chaptersRead: next.lastChapterRead != old.lastChapterRead
          ? next.lastChapterRead.toInt()
          : null,
      startDate: before == null || next.startDate != old.startDate
          ? epochToMalDate(next.startDate)
          : null,
      finishDate: before == null || next.finishDate != old.finishDate
          ? epochToMalDate(next.finishDate)
          : null,
    );
    return _entry(answer);
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) =>
      _api.deleteStatus(session.access, int.parse(record.remoteId));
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
String? epochToMalDate(String epoch) => epochIsoDay(epoch);
