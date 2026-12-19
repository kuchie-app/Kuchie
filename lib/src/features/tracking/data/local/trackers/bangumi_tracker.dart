// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import '../local_track_store.dart';
import 'local_tracker.dart';

/// Kuchie's own Bangumi application, registered with the callback
/// kuchie://tracking/bangumi.
/// Bangumi asks for the secret when the code is exchanged; an app on the
/// user's device cannot keep it hidden, as for every Tachiyomi-family app.
const kBangumiClientId = String.fromEnvironment(
  'BANGUMI_CLIENT_ID',
  defaultValue: 'bgm80416b2513da71add',
);
const kBangumiClientSecret = String.fromEnvironment(
  'BANGUMI_CLIENT_SECRET',
  defaultValue: '4bf8692a47dfcf13f31f44da27b44da3',
);

/// Bangumi's collection types, which are also the status values Mihon and
/// Suwayomi use.
abstract final class BangumiStatus {
  static const planToRead = 1;
  static const completed = 2;
  static const reading = 3;
  static const onHold = 4;
  static const dropped = 5;
}

class BangumiTracker extends HttpTracker {
  BangumiTracker({
    super.client,
    this.clientId = kBangumiClientId,
    this.clientSecret = kBangumiClientSecret,
  });

  final String clientId;
  final String clientSecret;

  static const trackerId = 5;
  static const _api = 'https://api.bgm.tv';
  static const _redirect = 'kuchie://tracking/bangumi';

  @override
  int get id => trackerId;
  @override
  String get name => 'Bangumi';
  @override
  String get icon => 'asset:assets/trackers/bangumi.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;
  @override
  bool get available => clientId.isNotEmpty && clientSecret.isNotEmpty;

  /// Bangumi's API cannot remove a collection.
  @override
  bool get supportsDeletion => false;
  @override
  bool get supportsReadingDates => false;
  @override
  bool get supportsPrivate => true;

  @override
  List<(String, int)> get statuses => const [
    ('Reading', BangumiStatus.reading),
    ('Completed', BangumiStatus.completed),
    ('On hold', BangumiStatus.onHold),
    ('Dropped', BangumiStatus.dropped),
    ('Plan to read', BangumiStatus.planToRead),
  ];
  @override
  int get reading => BangumiStatus.reading;
  @override
  int get completed => BangumiStatus.completed;
  @override
  int get planToRead => BangumiStatus.planToRead;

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

  Uri _url(String path, [Map<String, String>? query]) =>
      Uri.parse('$_api$path').replace(queryParameters: query);

  Future<TrackerSession> _token(Map<String, String> form) async {
    final response = await client.post(
      Uri.parse('https://bgm.tv/oauth/access_token'),
      headers: {'User-Agent': HttpTracker.userAgent},
      body: {
        ...form,
        'client_id': clientId,
        'client_secret': clientSecret,
        'redirect_uri': _redirect,
      },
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
    final back = await open(
      Uri.parse('https://bgm.tv/oauth/authorize').replace(
        queryParameters: {
          'client_id': clientId,
          'response_type': 'code',
          'redirect_uri': _redirect,
          'state': state,
        },
      ),
    );
    if (back == null) return null;
    final session = await _token({
      'grant_type': 'authorization_code',
      'code': oauthCode(name, back, state),
    });
    final me = decode(
      await client.get(_url('/v0/me'), headers: headers(session)),
    );
    return session.withExtra({
      'username': '${(me as Map?)?['username'] ?? ''}',
    });
  }

  @override
  Future<TrackerSession> refresh(TrackerSession session) async {
    if (session.refresh.isEmpty) throw TrackerUnauthorized(name);
    final fresh = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': session.refresh,
    });
    return fresh.withExtra(session.extra);
  }

  static bool _isManga(Map subject) {
    final platform = subject['platform'];
    return platform == null || platform == '漫画';
  }

  static TrackerTitle _title(Map subject, {TrackerEntry? entry}) {
    final cn = '${subject['name_cn'] ?? ''}';
    return TrackerTitle(
      remoteId: '${subject['id']}',
      title: cn.isNotEmpty ? cn : '${subject['name'] ?? ''}',
      url: 'https://bgm.tv/subject/${subject['id']}',
      cover: '${(subject['images'] as Map?)?['large'] ?? ''}',
      summary: plainText(subject['summary'] as String?),
      totalChapters: (subject['eps'] as num?)?.toInt() ?? 0,
      type: '${subject['platform'] ?? ''}',
      entry: entry,
    );
  }

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async {
    final json = decode(
      await client.post(
        _url('/v0/search/subjects', {'limit': '20'}),
        headers: headers(session, json: true),
        body: jsonEncode({
          'keyword': query,
          'sort': 'match',
          'filter': {
            'type': [1],
          },
        }),
      ),
    );
    final data = (json as Map?)?['data'] as List? ?? const [];
    return [
      for (final subject in data.whereType<Map>())
        if (_isManga(subject)) _title(subject),
    ];
  }

  Future<TrackerEntry?> _collection(
    TrackerSession session,
    String remoteId,
  ) async {
    final user = session.extra['username'] ?? '';
    if (user.isEmpty) throw TrackerUnauthorized(name);
    final response = await client.get(
      _url('/v0/users/${Uri.encodeComponent(user)}/collections/$remoteId'),
      headers: headers(session),
    );
    if (response.statusCode == 404) return null;
    final json = decode(response) as Map?;
    if (json == null) return null;
    return TrackerEntry(
      status: (json['type'] as num?)?.toInt() ?? BangumiStatus.reading,
      score: (json['rate'] as num?)?.toDouble() ?? 0,
      chaptersRead: (json['ep_status'] as num?)?.toDouble() ?? 0,
      private: json['private'] as bool? ?? false,
    );
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final subject = decode(
      await client.get(
        _url('/v0/subjects/$remoteId'),
        headers: headers(session),
      ),
    );
    if (subject is! Map) throw TrackerException(name, 'title not found');
    return _title(subject, entry: await _collection(session, remoteId));
  }

  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final url = _url('/v0/users/-/collections/${next.remoteId}');
    final body = jsonEncode({
      'type': next.status,
      'rate': next.score.toInt().clamp(0, 10),
      'ep_status': next.lastChapterRead.toInt(),
      'private': next.private,
    });
    check(
      before == null
          ? await client.post(
              url,
              headers: headers(session, json: true),
              body: body,
            )
          : await client.patch(
              url,
              headers: headers(session, json: true),
              body: body,
            ),
    );
    return TrackerEntry(
      status: next.status,
      score: next.score,
      chaptersRead: next.lastChapterRead,
      private: next.private,
    );
  }
}
