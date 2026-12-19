// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import '../local_track_store.dart';
import 'local_tracker.dart';

/// Kuchie's own Shikimori application, registered with the redirect
/// kuchie://tracking/shikimori and the user_rates scope.
const kShikimoriClientId = String.fromEnvironment(
  'SHIKIMORI_CLIENT_ID',
  defaultValue:
      '26a8f806fa42718999c102ed89e7ace612e1bc87b9f964a8ef5385ce9a751fee',
);
const kShikimoriClientSecret = String.fromEnvironment(
  'SHIKIMORI_CLIENT_SECRET',
  defaultValue:
      '048cc8543f1e9fc1bc897418ea17058bf4e1b6966239b1f3d71660b60f33955a',
);

/// Status values as Mihon and Suwayomi number Shikimori's.
abstract final class ShikimoriStatus {
  static const reading = 1;
  static const completed = 2;
  static const onHold = 3;
  static const dropped = 4;
  static const planToRead = 5;
  static const rereading = 6;

  static const _remote = {
    reading: 'watching',
    completed: 'completed',
    onHold: 'on_hold',
    dropped: 'dropped',
    planToRead: 'planned',
    rereading: 'rewatching',
  };

  static String toRemote(int status) => _remote[status] ?? 'watching';

  static int fromRemote(String? status) =>
      _remote.entries
          .where((e) => e.value == status)
          .map((e) => e.key)
          .firstOrNull ??
      reading;
}

class ShikimoriTracker extends HttpTracker {
  ShikimoriTracker({
    super.client,
    this.clientId = kShikimoriClientId,
    this.clientSecret = kShikimoriClientSecret,
  });

  final String clientId;
  final String clientSecret;

  static const trackerId = 4;
  static const _site = 'https://shikimori.io';
  static const _redirect = 'kuchie://tracking/shikimori';

  @override
  int get id => trackerId;
  @override
  String get name => 'Shikimori';
  @override
  String get icon => 'asset:assets/trackers/shikimori.png';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;
  @override
  bool get available => clientId.isNotEmpty && clientSecret.isNotEmpty;
  @override
  bool get comingSoon => !available;
  @override
  bool get supportsReadingDates => false;

  @override
  List<(String, int)> get statuses => const [
    ('Reading', ShikimoriStatus.reading),
    ('Completed', ShikimoriStatus.completed),
    ('On hold', ShikimoriStatus.onHold),
    ('Dropped', ShikimoriStatus.dropped),
    ('Plan to read', ShikimoriStatus.planToRead),
    ('Rereading', ShikimoriStatus.rereading),
  ];
  @override
  int get reading => ShikimoriStatus.reading;
  @override
  int get completed => ShikimoriStatus.completed;
  @override
  int get planToRead => ShikimoriStatus.planToRead;
  @override
  int get rereading => ShikimoriStatus.rereading;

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

  Uri _api(String path, [Map<String, String>? query]) =>
      Uri.parse('$_site/api$path').replace(queryParameters: query);

  Future<TrackerSession> _token(Map<String, String> form) async {
    final response = await client.post(
      Uri.parse('$_site/oauth/token'),
      headers: {'User-Agent': HttpTracker.userAgent},
      body: {...form, 'client_id': clientId, 'client_secret': clientSecret},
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
      Uri.parse('$_site/oauth/authorize').replace(
        queryParameters: {
          'client_id': clientId,
          'redirect_uri': _redirect,
          'response_type': 'code',
          'scope': 'user_rates',
          'state': state,
        },
      ),
    );
    if (back == null) return null;
    final session = await _token({
      'grant_type': 'authorization_code',
      'code': oauthCode(name, back, state),
      'redirect_uri': _redirect,
    });
    final me = decode(
      await client.get(_api('/users/whoami'), headers: headers(session)),
    );
    return session.withExtra({'userId': '${(me as Map?)?['id'] ?? ''}'});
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

  static String _words(Object? value) {
    final text = '${value ?? ''}'.replaceAll('_', ' ');
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  static String _absolute(Object? path) {
    final text = '${path ?? ''}';
    return text.isEmpty || text.startsWith('http') ? text : '$_site$text';
  }

  static TrackerTitle _title(Map manga, {TrackerEntry? entry}) => TrackerTitle(
    remoteId: '${manga['id']}',
    title: '${manga['name'] ?? ''}',
    url: _absolute(manga['url']),
    cover: _absolute((manga['image'] as Map?)?['original']),
    summary: plainText(manga['description'] as String?),
    totalChapters: (manga['chapters'] as num?)?.toInt() ?? 0,
    type: _words(manga['kind']),
    status: _words(manga['status']),
    entry: entry,
  );

  @override
  Future<List<TrackerTitle>> search(
    TrackerSession session,
    String query,
  ) async {
    final list = decode(
      await client.get(
        _api('/mangas', {'search': query, 'limit': '20'}),
        headers: headers(session),
      ),
    );
    return [
      for (final manga in (list as List? ?? const []).whereType<Map>())
        if (!const {'light_novel', 'novel'}.contains(manga['kind']))
          _title(manga),
    ];
  }

  static TrackerEntry _entry(Map rate) => TrackerEntry(
    status: ShikimoriStatus.fromRemote(rate['status'] as String?),
    score: (rate['score'] as num?)?.toDouble() ?? 0,
    chaptersRead: (rate['chapters'] as num?)?.toDouble() ?? 0,
    libraryId: '${rate['id'] ?? ''}',
  );

  Future<TrackerEntry?> _rate(TrackerSession session, String remoteId) async {
    // Without the user, Shikimori lists everyone's rates.
    final user = session.extra['userId'] ?? '';
    if (user.isEmpty) throw TrackerUnauthorized(name);
    final rates = decode(
      await client.get(
        _api('/v2/user_rates', {
          'user_id': user,
          'target_id': remoteId,
          'target_type': 'Manga',
        }),
        headers: headers(session),
      ),
    );
    if (rates case [final Map rate, ...]) return _entry(rate);
    return null;
  }

  @override
  Future<TrackerTitle> title(TrackerSession session, String remoteId) async {
    final manga = decode(
      await client.get(_api('/mangas/$remoteId'), headers: headers(session)),
    );
    if (manga is! Map) throw TrackerException(name, 'title not found');
    return _title(manga, entry: await _rate(session, remoteId));
  }

  @override
  Future<TrackerEntry> save(
    TrackerSession session,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    var libraryId = next.libraryId;
    if (libraryId.isEmpty && before != null) {
      libraryId = (await _rate(session, next.remoteId))?.libraryId ?? '';
    }
    final rate = {
      'chapters': next.lastChapterRead.toInt(),
      'score': next.score.toInt(),
      'status': ShikimoriStatus.toRemote(next.status),
    };
    final answer = libraryId.isEmpty
        ? await client.post(
            _api('/v2/user_rates'),
            headers: headers(session, json: true),
            body: jsonEncode({
              'user_rate': {
                ...rate,
                'user_id': session.extra['userId'],
                'target_id': next.remoteId,
                'target_type': 'Manga',
              },
            }),
          )
        : await client.put(
            _api('/v2/user_rates/$libraryId'),
            headers: headers(session, json: true),
            body: jsonEncode({'user_rate': rate}),
          );
    final saved = decode(answer);
    if (saved is! Map) throw TrackerException(name, 'not saved');
    return _entry(saved);
  }

  @override
  Future<void> delete(TrackerSession session, LocalTrackRecord record) async {
    var libraryId = record.libraryId;
    if (libraryId.isEmpty) {
      libraryId = (await _rate(session, record.remoteId))?.libraryId ?? '';
    }
    if (libraryId.isEmpty) return;
    final response = await client.delete(
      _api('/v2/user_rates/$libraryId'),
      headers: headers(session),
    );
    if (response.statusCode != 404) check(response);
  }
}
