// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../local_track_store.dart';
import 'local_tracker.dart';

/// Kuchie's own MangaBaka application: a public (Native App) client with the
/// redirect kuchie://tracking/mangabaka. PKCE replaces the secret.
const kMangaBakaClientId = String.fromEnvironment(
  'MANGABAKA_CLIENT_ID',
  defaultValue: 'WAPmzGUnmqnGeLeNbAFdYYFBWnPgqGBE',
);

/// Status values as Mihon and Suwayomi number MangaBaka's.
abstract final class MangaBakaStatus {
  static const reading = 1;
  static const completed = 2;
  static const paused = 3;
  static const dropped = 4;
  static const planToRead = 5;
  static const rereading = 6;
  static const considering = 7;

  static const _remote = {
    reading: 'reading',
    completed: 'completed',
    paused: 'paused',
    dropped: 'dropped',
    planToRead: 'plan_to_read',
    rereading: 'rereading',
    considering: 'considering',
  };

  static String toRemote(int status) => _remote[status] ?? 'reading';

  static int fromRemote(String? status) =>
      _remote.entries
          .where((e) => e.value == status)
          .map((e) => e.key)
          .firstOrNull ??
      reading;
}

/// The PKCE challenge of [verifier]: base64url of its SHA-256, unpadded.
String pkceChallenge(String verifier) => base64Url
    .encode(sha256.convert(ascii.encode(verifier)).bytes)
    .replaceAll('=', '');

class MangaBakaTracker extends HttpTracker {
  MangaBakaTracker({super.client, this.clientId = kMangaBakaClientId});

  final String clientId;

  static const trackerId = 11;
  static const _site = 'https://mangabaka.org';
  static const _api = 'https://api.mangabaka.org';
  static const _redirect = 'kuchie://tracking/mangabaka';
  static const _scopes = 'openid library.read library.write offline_access';

  @override
  int get id => trackerId;
  @override
  String get name => 'MangaBaka';
  @override
  String get icon => 'asset:assets/trackers/mangabaka.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;
  @override
  bool get available => clientId.isNotEmpty;
  @override
  bool get comingSoon => !available;
  @override
  bool get supportsPrivate => true;

  @override
  List<(String, int)> get statuses => const [
    ('Reading', MangaBakaStatus.reading),
    ('Completed', MangaBakaStatus.completed),
    ('Paused', MangaBakaStatus.paused),
    ('Dropped', MangaBakaStatus.dropped),
    ('Plan to read', MangaBakaStatus.planToRead),
    ('Rereading', MangaBakaStatus.rereading),
    ('Considering', MangaBakaStatus.considering),
  ];
  @override
  int get reading => MangaBakaStatus.reading;
  @override
  int get completed => MangaBakaStatus.completed;
  @override
  int get planToRead => MangaBakaStatus.planToRead;
  @override
  int get rereading => MangaBakaStatus.rereading;

  @override
  double get scoreMax => 100;
  @override
  List<String> scores(TrackerSession? session) => wholeScores(100);
  @override
  double scoreValue(String picked, TrackerSession? session) =>
      (double.tryParse(picked) ?? 0).clamp(0, 100).roundToDouble();
  @override
  String displayScore(double score, TrackerSession? session) =>
      score.toInt().toString();

  Future<TrackerSession> _token(Map<String, String> form) async {
    final response = await client.post(
      Uri.parse('$_site/auth/oauth2/token'),
      headers: {'User-Agent': HttpTracker.userAgent},
      body: {...form, 'client_id': clientId},
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw form['grant_type'] == 'refresh_token'
          ? TrackerUnauthorized(name)
          : TrackerException(name, errorMessage(response));
    }
    final json = decode(response) as Map;
    final seconds = (json['expires_in'] as num?)?.toInt();
    return TrackerSession(
      access: json['access_token'] as String,
      refresh: json['refresh_token'] as String? ?? '',
      expiresAt: seconds == null
          ? null
          : DateTime.now().add(Duration(seconds: seconds)),
    );
  }

  @override
  Future<TrackerSession?> signInOnWeb(WebSignInOpener open) async {
    final state = randomToken(24);
    final verifier = randomToken(64);
    final back = await open(
      Uri.parse('$_site/auth/oauth2/authorize').replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': _redirect,
          'scope': _scopes,
          'state': state,
          'code_challenge': pkceChallenge(verifier),
          'code_challenge_method': 'S256',
        },
      ),
    );
    if (back == null) return null;
    return _token({
      'grant_type': 'authorization_code',
      'code': oauthCode(name, back, state),
      'redirect_uri': _redirect,
      'code_verifier': verifier,
    });
  }

  /// Each refresh retires the old refresh token; the repository runs one
  /// refresh per tracker at a time, as MangaBaka asks.
  @override
  Future<TrackerSession> refresh(TrackerSession session) async {
    if (session.refresh.isEmpty) throw TrackerUnauthorized(name);
    final fresh = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': session.refresh,
    });
    return fresh.withExtra(session.extra);
  }

  Uri _url(String path, [Map<String, String>? query]) =>
      Uri.parse('$_api$path').replace(queryParameters: query);

  static String _words(Object? value) {
    final text = '${value ?? ''}'.replaceAll('_', ' ');
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  static String _cover(Object? cover) {
    if (cover is! Map) return '';
    final small = (cover['x250'] as Map?)?['x1'];
    if (small is String && small.isNotEmpty) return small;
    return '${(cover['raw'] as Map?)?['url'] ?? ''}';
  }

  static TrackerTitle _title(Map series, {TrackerEntry? entry}) {
    final id = '${series['id']}';
    return TrackerTitle(
      remoteId: id,
      title: '${series['title'] ?? series['romanized_title'] ?? ''}',
      url: '${series['canonical_url'] ?? '$_site/$id'}',
      cover: _cover(series['cover']),
      summary: plainText(series['description'] as String?),
      totalChapters: int.tryParse('${series['total_chapters']}') ?? 0,
      type: _words(series['type']),
      status: _words(series['status']),
      entry: entry,
    );
  }

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async {
    final found = decode(
      await client.get(
        _url('/v1/series/search', {'q': query, 'type_not': 'novel'}),
        headers: headers(session),
      ),
    );
    return [
      for (final series
          in ((found as Map?)?['data'] as List? ?? const []).whereType<Map>())
        _title(series),
    ];
  }

  static TrackerEntry _entry(Map item) => TrackerEntry(
    status: MangaBakaStatus.fromRemote(item['state'] as String?),
    score: (item['rating'] as num?)?.toDouble() ?? 0,
    chaptersRead: (item['progress_chapter'] as num?)?.toDouble() ?? 0,
    startDate: isoDateEpoch(item['start_date'] as String?),
    finishDate: isoDateEpoch(item['finish_date'] as String?),
    private: item['is_private'] == true,
  );

  /// The user's entry for [remoteId], null when it is not on their library.
  Future<TrackerEntry?> _libraryEntry(
    TrackerSession session,
    String remoteId,
  ) async {
    final response = await client.get(
      _url('/v1/my/library/$remoteId'),
      headers: headers(session),
    );
    if (response.statusCode == 404) return null;
    final item = (decode(response) as Map?)?['data'];
    return item is Map ? _entry(item) : null;
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final series =
        (decode(
              await client.get(
                _url('/v1/series/$remoteId'),
                headers: headers(session),
              ),
            )
            as Map?)?['data'];
    if (series is! Map) throw TrackerException(name, 'title not found');
    return _title(series, entry: await _libraryEntry(session, remoteId));
  }

  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final exists =
        before != null || await _libraryEntry(session, next.remoteId) != null;
    final score = next.score.clamp(0, 100).round();
    final chapters = next.lastChapterRead;
    final start = epochIsoDay(next.startDate);
    final finish = epochIsoDay(next.finishDate);
    final body = <String, Object?>{
      'state': MangaBakaStatus.toRemote(next.status),
      'is_private': next.private,
      // An update sends null to clear a field; a new entry leaves it out.
      if (exists || chapters > 0)
        'progress_chapter': chapters > 0 ? chapters : null,
      if (exists || score > 0) 'rating': score > 0 ? score : null,
      if (exists || start != null) 'start_date': start,
      if (exists || finish != null) 'finish_date': finish,
    };
    final url = _url('/v1/my/library/${next.remoteId}');
    check(
      exists
          ? await client.put(
              url,
              headers: headers(session, json: true),
              body: jsonEncode(body),
            )
          : await client.post(
              url,
              headers: headers(session, json: true),
              body: jsonEncode(body),
            ),
    );
    return TrackerEntry(
      status: next.status,
      score: score.toDouble(),
      chaptersRead: chapters,
      startDate: next.startDate,
      finishDate: next.finishDate,
      private: next.private,
    );
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) async {
    final response = await client.delete(
      _url('/v1/my/library/${record.remoteId}'),
      headers: headers(session),
    );
    if (response.statusCode != 404) check(response);
  }
}
