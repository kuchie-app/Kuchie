// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../local_track_store.dart';
import 'local_tracker.dart';
import 'mangabaka_tracker.dart' show pkceChallenge;

/// Kuchie's own Comick application: a public (native) client with the
/// callback app.kuchie.reader:/tracking/comick (Comick only takes a
/// reverse-domain scheme with no authority, RFC 8252) and library writes on. PKCE replaces
/// the secret.
const kComickClientId = String.fromEnvironment(
  'COMICK_CLIENT_ID',
  defaultValue: 'PTsjCaGHZatfeMqHKevAjAMmEcTBdOoX',
);

/// Comick's five list statuses; it has no rereading.
abstract final class ComickStatus {
  static const reading = 1;
  static const completed = 2;
  static const onHold = 3;
  static const dropped = 4;
  static const planToRead = 5;
}

class ComickTracker extends HttpTracker {
  ComickTracker({super.client, this.clientId = kComickClientId});

  final String clientId;

  static const trackerId = 12;
  static const _auth = 'https://comick.dev/api/auth/oauth2';
  static const _resource = 'https://api.comick.dev/integrations/v1';
  static const _redirect = 'app.kuchie.reader:/tracking/comick';
  static const _scopes = 'library:read library:write offline_access';

  @override
  int get id => trackerId;
  @override
  String get name => 'Comick';
  @override
  String get icon => 'asset:assets/trackers/comick.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;
  @override
  bool get available => clientId.isNotEmpty;
  @override
  bool get comingSoon => !available;
  @override
  bool get supportsReadingDates => false;

  @override
  List<(String, int)> get statuses => const [
    ('Reading', ComickStatus.reading),
    ('Completed', ComickStatus.completed),
    ('On hold', ComickStatus.onHold),
    ('Dropped', ComickStatus.dropped),
    ('Plan to read', ComickStatus.planToRead),
  ];
  @override
  int get reading => ComickStatus.reading;
  @override
  int get completed => ComickStatus.completed;
  @override
  int get planToRead => ComickStatus.planToRead;

  @override
  double get scoreMax => 10;
  @override
  List<String> scores(TrackerSession? session) => wholeScores(10);
  @override
  double scoreValue(String picked, TrackerSession? session) =>
      double.tryParse(picked) ?? 0;

  /// Scores imported into Comick can have a decimal; they show as they are.
  @override
  String displayScore(double score, TrackerSession? session) =>
      score == score.roundToDouble()
      ? score.toInt().toString()
      : score.toStringAsFixed(1);

  Future<TrackerSession> _token(Map<String, String> form) async {
    final response = await client.post(
      Uri.parse('$_auth/token'),
      headers: {'User-Agent': HttpTracker.userAgent},
      body: {...form, 'client_id': clientId, 'resource': _resource},
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw form['grant_type'] == 'refresh_token'
          ? TrackerUnauthorized(name)
          : TrackerException(name, errorMessage(response));
    }
    final json = decode(response) as Map;
    // The user may untick write access; Kuchie cannot save without it.
    final scope = '${json['scope'] ?? ''}';
    if (scope.isNotEmpty && !scope.split(' ').contains('library:write')) {
      throw TrackerException(name, _allowWrites);
    }
    final seconds = (json['expires_in'] as num?)?.toInt();
    return TrackerSession(
      access: json['access_token'] as String,
      refresh: json['refresh_token'] as String? ?? '',
      expiresAt: seconds == null
          ? null
          : DateTime.now().add(Duration(seconds: seconds)),
    );
  }

  static const _allowWrites =
      'log in again and allow Kuchie to change your list';

  @override
  Future<TrackerSession?> signInOnWeb(WebSignInOpener open) async {
    final state = randomToken(24);
    final verifier = randomToken(64);
    final back = await open(
      Uri.parse('$_auth/authorize').replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': _redirect,
          'scope': _scopes,
          'resource': _resource,
          'state': state,
          'code_challenge': pkceChallenge(verifier),
          'code_challenge_method': 'S256',
        },
      ),
    );
    if (back == null) return null;
    final session = await _token({
      'grant_type': 'authorization_code',
      'code': oauthCode(name, back, state),
      'redirect_uri': _redirect,
      'code_verifier': verifier,
    });
    final me = decode(
      await client.get(Uri.parse('$_resource/me'), headers: headers(session)),
    );
    return session.withExtra({
      'username': '${(me as Map?)?['username'] ?? ''}',
    });
  }

  /// Refresh tokens rotate; the repository runs one refresh per tracker at a
  /// time, as Comick asks.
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
      Uri.parse('$_resource$path').replace(queryParameters: query);

  /// The record inside Comick's `{data: …}`, or the answer itself.
  static Object? _data(Object? body) =>
      body is Map && body.containsKey('data') ? body['data'] : body;

  @override
  void check(http.Response response) {
    if (response.statusCode == 403) {
      throw TrackerException(name, _allowWrites);
    }
    super.check(response);
  }

  static const _publication = {
    1: 'Ongoing',
    2: 'Completed',
    3: 'Cancelled',
    4: 'Hiatus',
  };
  static const _country = {'jp': 'Manga', 'kr': 'Manhwa', 'cn': 'Manhua'};

  static TrackerTitle _title(Map title, {TrackerEntry? entry}) {
    final publication = title['publication_status'] ?? title['status'];
    return TrackerTitle(
      remoteId: '${title['hid']}',
      title: '${title['title'] ?? ''}',
      url: '${title['url'] ?? 'https://comick.dev'}',
      cover: '${title['cover_url'] ?? ''}',
      summary: plainText(title['description'] as String?),
      // Comick knows the latest release, not the final count.
      type: _country[title['country']] ?? 'Manga',
      status: _publication[publication] ?? '',
      entry: entry,
    );
  }

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async {
    // Comick answers 400 outside 2–100 characters.
    if (query.length < 2) return const [];
    final q = query.length > 100 ? query.substring(0, 100) : query;
    final found = _data(
      decode(
        await client.get(
          _url('/titles', {'q': q, 'media_type': 'manga', 'limit': '20'}),
          headers: headers(session),
        ),
      ),
    );
    return [
      for (final title in (found as List? ?? const []).whereType<Map>())
        _title(title),
    ];
  }

  static TrackerEntry _entry(Map item) => TrackerEntry(
    status: (item['status'] as num?)?.toInt() ?? ComickStatus.reading,
    score: (item['rating'] as num?)?.toDouble() ?? 0,
    chaptersRead:
        double.tryParse('${(item['progress'] as Map?)?['number']}') ?? 0,
  );

  Future<TrackerEntry?> _libraryEntry(
    TrackerSession session,
    String hid,
  ) async {
    final response = await client.get(
      _url('/me/library/${Uri.encodeComponent(hid)}'),
      headers: headers(session),
    );
    if (response.statusCode == 404) return null;
    final item = _data(decode(response));
    return item is Map ? _entry(item) : null;
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final title = _data(
      decode(
        await client.get(
          _url('/titles/${Uri.encodeComponent(remoteId)}'),
          headers: headers(session),
        ),
      ),
    );
    if (title is! Map) throw TrackerException(name, 'title not found');
    return _title(title, entry: await _libraryEntry(session, remoteId));
  }

  static String _number(double chapters) => chapters == chapters.roundToDouble()
      ? chapters.toInt().toString()
      : chapters.toString();

  /// Sends only what changed, so Comick keeps progress it holds as text
  /// (such as "Extra") and decimal scores imported earlier.
  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    final chapters = next.lastChapterRead;
    final score = next.score.round().clamp(0, 10);
    final body = <String, Object?>{
      'status': next.status,
      if (before == null ? chapters > 0 : chapters != before.lastChapterRead)
        'progress': chapters > 0 ? {'number': _number(chapters)} : null,
      if (before == null ? score > 0 : next.score != before.score)
        'rating': score > 0 ? score : null,
    };
    final saved = _data(
      decode(
        await client.put(
          _url('/me/library/${Uri.encodeComponent(next.remoteId)}'),
          headers: headers(session, json: true),
          body: jsonEncode(body),
        ),
      ),
    );
    if (saved is! Map) throw TrackerException(name, 'not saved');
    return _entry(saved);
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) async {
    final response = await client.delete(
      _url('/me/library/${Uri.encodeComponent(record.remoteId)}'),
      headers: headers(session),
    );
    if (response.statusCode != 404) check(response);
  }
}
