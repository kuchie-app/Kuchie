// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import '../local_track_store.dart';
import 'local_tracker.dart';

/// MangaUpdates' list ids, which are also the status values Mihon and
/// Suwayomi use.
abstract final class MangaUpdatesStatus {
  static const reading = 0;
  static const planToRead = 1;
  static const completed = 2;
  static const dropped = 3;
  static const onHold = 4;
}

/// MangaUpdates: signs in with username and password for a session token.
class MangaUpdatesTracker extends HttpTracker {
  MangaUpdatesTracker({super.client});

  static const trackerId = 7;

  static const _api = 'https://api.mangaupdates.com/v1';

  @override
  int get id => trackerId;
  @override
  String get name => 'MangaUpdates';
  @override
  String get icon => 'asset:assets/trackers/manga_updates.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.password;
  @override
  bool get supportsReadingDates => false;

  @override
  List<(String, int)> get statuses => const [
    ('Reading', MangaUpdatesStatus.reading),
    ('Completed', MangaUpdatesStatus.completed),
    ('On hold', MangaUpdatesStatus.onHold),
    ('Dropped', MangaUpdatesStatus.dropped),
    ('Plan to read', MangaUpdatesStatus.planToRead),
  ];
  @override
  int get reading => MangaUpdatesStatus.reading;
  @override
  int get completed => MangaUpdatesStatus.completed;
  @override
  int get planToRead => MangaUpdatesStatus.planToRead;

  @override
  double get scoreMax => 10;

  /// "-" and 1.0–10.0 in tenths, as MangaUpdates rates.
  @override
  List<String> scores(TrackerSession? session) => [
    '-',
    for (var i = 10; i <= 100; i++) (i / 10).toStringAsFixed(1),
  ];
  @override
  double scoreValue(String picked, TrackerSession? session) =>
      double.tryParse(picked) ?? 0;
  @override
  String displayScore(double score, TrackerSession? session) =>
      score < 1 ? '-' : score.toStringAsFixed(1);

  Uri _url(String path) => Uri.parse('$_api$path');

  @override
  Future<TrackerSession> signInWithPassword(
    String username,
    String password,
  ) async {
    final response = await client.put(
      _url('/account/login'),
      headers: headers(null, json: true),
      body: jsonEncode({'username': username, 'password': password}),
    );
    if (response.statusCode == 401 || response.statusCode == 400) {
      throw TrackerException(name, errorMessage(response));
    }
    final context = (decode(response) as Map?)?['context'] as Map?;
    final token = context?['session_token'] as String?;
    if (token == null) throw TrackerException(name, 'sign-in failed');
    return TrackerSession(access: token);
  }

  static TrackerTitle _title(Map record, {TrackerEntry? entry}) => TrackerTitle(
    remoteId: '${record['series_id']}',
    title: plainText(record['title'] as String?),
    url: '${record['url'] ?? ''}',
    cover: '${((record['image'] as Map?)?['url'] as Map?)?['original'] ?? ''}',
    summary: plainText(record['description'] as String?),
    type: '${record['type'] ?? ''}',
    status: record['completed'] == true ? 'Complete' : '',
    entry: entry,
  );

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async {
    final json = decode(
      await client.post(
        _url('/series/search'),
        headers: headers(session, json: true),
        body: jsonEncode({'search': query, 'perpage': 25}),
      ),
    );
    final results = (json as Map?)?['results'] as List? ?? const [];
    return [
      for (final result in results.whereType<Map>())
        if (result['record'] case final Map record
            when !const {'Novel', 'Drama CD'}.contains(record['type']))
          _title(record),
    ];
  }

  /// The user's entry; null when the series is not on any of their lists.
  Future<TrackerEntry?> _entry(TrackerSession session, String remoteId) async {
    final response = await client.get(
      _url('/lists/series/$remoteId'),
      headers: headers(session),
    );
    if (response.statusCode == 404) return null;
    final item = decode(response) as Map?;
    // Signed out, MangaUpdates answers an empty object.
    final list = (item?['list_id'] as num?)?.toInt();
    if (list == null) return null;
    final chapter = ((item?['status'] as Map?)?['chapter'] as num?)?.toDouble();
    final rating = await client.get(
      _url('/series/$remoteId/rating'),
      headers: headers(session),
    );
    final score = rating.statusCode == 200
        ? ((decode(rating) as Map?)?['rating'] as num?)?.toDouble() ?? 0.0
        : 0.0;
    return TrackerEntry(
      status: list,
      score: score,
      chaptersRead: list == MangaUpdatesStatus.planToRead ? 0 : chapter ?? 0,
    );
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final record = decode(
      await client.get(_url('/series/$remoteId'), headers: headers(session)),
    );
    if (record is! Map) throw TrackerException(name, 'title not found');
    return _title(record, entry: await _entry(session, remoteId));
  }

  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final id = int.parse(next.remoteId);
    check(
      await client.post(
        _url(before == null ? '/lists/series' : '/lists/series/update'),
        headers: headers(session, json: true),
        body: jsonEncode([
          {
            'series': {'id': id},
            'list_id': next.status,
            'status': {'chapter': next.lastChapterRead.toInt()},
          },
        ]),
      ),
    );
    final oldScore = before?.score ?? 0;
    if (next.score != oldScore) {
      if (next.score >= 1) {
        check(
          await client.put(
            _url('/series/$id/rating'),
            headers: headers(session, json: true),
            body: jsonEncode({'rating': next.score}),
          ),
        );
      } else {
        final response = await client.delete(
          _url('/series/$id/rating'),
          headers: headers(session),
        );
        if (response.statusCode != 404) check(response);
      }
    }
    return TrackerEntry(
      status: next.status,
      score: next.score,
      chaptersRead: next.lastChapterRead,
    );
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) async {
    final response = await client.post(
      _url('/lists/series/delete'),
      headers: headers(session, json: true),
      body: jsonEncode([int.parse(record.remoteId)]),
    );
    if (response.statusCode != 404) check(response);
  }
}
