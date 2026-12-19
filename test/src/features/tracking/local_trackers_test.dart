// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/library/domain/track_status.dart';
import 'package:kuchie/src/features/tracking/data/local/local_track_store.dart';
import 'package:kuchie/src/features/tracking/data/local/local_tracker_repository.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/anilist_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/bangumi_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/comick_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/kitsu_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/local_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/manga_updates_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/mangabaka_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/shikimori_tracker.dart';
import 'package:kuchie/src/features/tracking/data/local/web_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryVault implements TrackTokenVault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Answers by method and path; records every request.
class _Server {
  _Server(this.routes);

  final Map<String, http.Response Function(http.Request)> routes;
  final requests = <http.Request>[];

  late final client = MockClient((request) async {
    requests.add(request);
    final key = '${request.method} ${request.url.path}';
    final route = routes[key];
    if (route == null) return http.Response('no route $key', 500);
    return route(request);
  });

  http.Request last(String method, String path) =>
      requests.lastWhere((r) => r.method == method && r.url.path == path);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _body(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

LocalTrackRecord _record({
  required int trackerId,
  String remoteId = '42',
  int status = 0,
  double read = 0,
  double score = 0,
  String libraryId = '',
  String start = '0',
}) => LocalTrackRecord(
  mangaId: 1,
  trackerId: trackerId,
  remoteId: remoteId,
  title: 'Series',
  remoteUrl: '',
  status: status,
  lastChapterRead: read,
  score: score,
  libraryId: libraryId,
  startDate: start,
);

const _session = TrackerSession(access: 'token');

void main() {
  group('AniList', () {
    TrackerSession format(String f) =>
        _session.withExtra({AniListScore.formatKey: f});

    test('scores follow the format the user picked on AniList', () {
      final tracker = AniListTracker(clientId: '1');
      final ten = format('POINT_10');
      expect(tracker.scoreValue('7', ten), 70);
      expect(tracker.displayScore(70, ten), '7');

      final stars = format('POINT_5');
      expect(tracker.scores(stars).last, '5 ★');
      expect(tracker.scoreValue('3 ★', stars), 50);
      expect(tracker.displayScore(50, stars), '3 ★');

      final smile = format('POINT_3');
      expect(tracker.scoreValue('😊', smile), 85);
      expect(tracker.displayScore(85, smile), '😊');
      expect(tracker.displayScore(0, smile), '-');

      final decimal = format('POINT_10_DECIMAL');
      expect(tracker.scoreValue('7.5', decimal), 75);
      expect(tracker.displayScore(75, decimal), '7.5');

      // Every shown score is one the picker offers.
      for (final f in const [
        'POINT_100',
        'POINT_10_DECIMAL',
        'POINT_10',
        'POINT_5',
        'POINT_3',
      ]) {
        final session = format(f);
        for (final picked in tracker.scores(session)) {
          final stored = tracker.scoreValue(picked, session);
          expect(
            tracker.scores(session),
            contains(tracker.displayScore(stored, session)),
            reason: '$f $picked',
          );
        }
      }
    });

    test('hidden until Kuchie has an AniList client', () {
      expect(AniListTracker(clientId: '').available, isFalse);
      expect(AniListTracker(clientId: '123').available, isTrue);
    });

    test(
      'signs in from the token in the address and reads the format',
      () async {
        final server = _Server({
          'POST ': (_) => _json({
            'data': {
              'Viewer': {
                'id': 9,
                'mediaListOptions': {'scoreFormat': 'POINT_5'},
              },
            },
          }),
        });
        final tracker = AniListTracker(client: server.client, clientId: '123');
        Uri? opened;
        final session = await tracker.signInOnWeb((url) async {
          opened = url;
          return Uri.parse(
            'kuchie://tracking/anilist#access_token=abc&token_type=Bearer'
            '&expires_in=31536000',
          );
        });
        expect(opened!.queryParameters['client_id'], '123');
        expect(opened!.queryParameters['response_type'], 'token');
        expect(session!.access, 'abc');
        expect(session.extra[AniListScore.formatKey], 'POINT_5');
        expect(session.expiresAt!.isAfter(DateTime.now()), isTrue);
        expect(server.requests.single.headers['Authorization'], 'Bearer abc');
      },
    );

    test('saves the whole entry and reads it back', () async {
      final server = _Server({
        'POST ': (_) => _json({
          'data': {
            'SaveMediaListEntry': {
              'id': 77,
              'status': 'CURRENT',
              'progress': 5,
              'private': false,
              'scoreRaw': 80,
              'startedAt': {'year': 2026, 'month': 3, 'day': 4},
              'completedAt': {'year': null, 'month': null, 'day': null},
            },
          },
        }),
      });
      final tracker = AniListTracker(client: server.client, clientId: '1');
      final entry = await tracker.save(
        _session,
        null,
        _record(
          trackerId: 2,
          status: AniListStatus.reading,
          read: 5,
          score: 80,
          start: '${DateTime(2026, 3, 4).millisecondsSinceEpoch}',
        ),
      );
      final variables = _body(server.requests.single)['variables'] as Map;
      expect(variables['mediaId'], 42);
      expect(variables['status'], 'CURRENT');
      expect(variables['progress'], 5);
      expect(variables['scoreRaw'], 80);
      expect(variables['startedAt'], {'year': 2026, 'month': 3, 'day': 4});
      expect(variables['completedAt'], {
        'year': null,
        'month': null,
        'day': null,
      });
      expect(entry.libraryId, '77');
      expect(entry.score, 80);
      expect(entry.startDate, '${DateTime(2026, 3, 4).millisecondsSinceEpoch}');
      expect(entry.finishDate, '0');
    });

    test('a refused token signs out', () async {
      final server = _Server({
        'POST ': (_) => _json({
          'errors': [
            {'message': 'Invalid token', 'status': 400},
          ],
        }, 400),
      });
      final tracker = AniListTracker(client: server.client, clientId: '1');
      expect(
        () => tracker.search(_session, 'x'),
        throwsA(isA<TrackerUnauthorized>()),
      );
    });
  });

  group('Kitsu', () {
    test('signs in with email and password', () async {
      final server = _Server({
        'POST /api/oauth/token': (_) => _json({
          'access_token': 'a',
          'refresh_token': 'r',
          'expires_in': 3600,
        }),
      });
      final tracker = KitsuTracker(client: server.client);
      final session = await tracker.signInWithPassword('me@x.y', 'pw');
      expect(session.access, 'a');
      expect(session.refresh, 'r');
      final form = Uri.splitQueryString(server.requests.single.body);
      expect(form['grant_type'], 'password');
      expect(form['username'], 'me@x.y');
      expect(form['client_id'], isNotEmpty);
      // kitsu.app puts Cloudflare's check in front of sign-in.
      expect(server.requests.single.url.host, 'kitsu.io');
      expect(tracker.graphQlUrl.host, 'kitsu.io');
    });

    test('a wrong password says why, without signing out', () async {
      final server = _Server({
        'POST /api/oauth/token': (_) => _json({
          'error': 'invalid_grant',
          'error_description': 'Invalid credentials',
        }, 400),
      });
      final tracker = KitsuTracker(client: server.client);
      expect(
        () => tracker.signInWithPassword('me', 'bad'),
        throwsA(
          isA<TrackerException>().having(
            (e) => e.message,
            'message',
            'username or password is wrong',
          ),
        ),
      );
    });

    test('ratings 2–20 show as 1–10 in halves', () {
      final tracker = KitsuTracker();
      expect(tracker.scores(null).first, '0');
      expect(tracker.scores(null)[1], '1');
      expect(tracker.scores(null)[2], '1.5');
      expect(tracker.scores(null).last, '10');
      expect(tracker.scoreValue('7.5', null), 15);
      expect(tracker.displayScore(15, null), '7.5');
      expect(tracker.displayScore(0, null), '0');
      for (final picked in tracker.scores(null)) {
        expect(
          tracker.scores(null),
          contains(
            tracker.displayScore(tracker.scoreValue(picked, null), null),
          ),
        );
      }
    });

    test('a new entry with dates is made, then dated', () async {
      final server = _Server({
        'POST /api/graphql': (request) {
          final query = _body(request)['query'] as String;
          final created = query.contains('create(');
          return _json({
            'data': {
              'libraryEntry': {
                created ? 'create' : 'update': {
                  'errors': <Object>[],
                  'libraryEntry': {
                    'id': '555',
                    'status': 'CURRENT',
                    'progress': 3,
                    'rating': 16,
                    'private': false,
                    'startedAt': created ? null : '2026-03-04T00:00:00Z',
                    'finishedAt': null,
                  },
                },
              },
            },
          });
        },
      });
      final tracker = KitsuTracker(client: server.client);
      final entry = await tracker.save(
        _session,
        null,
        _record(
          trackerId: 3,
          status: KitsuStatus.reading,
          read: 3,
          score: 16,
          start: '${DateTime(2026, 3, 4).millisecondsSinceEpoch}',
        ),
      );
      expect(server.requests, hasLength(2));
      final update = _body(server.requests.last)['variables'] as Map;
      expect(update['id'], '555');
      expect(update['rating'], 16);
      expect(update['status'], 'CURRENT');
      expect(update['startedAt'], startsWith('2026-03-04'));
      expect(entry.libraryId, '555');
      expect(entry.score, 16);
    });
  });

  group('MangaUpdates', () {
    test('signs in for a session token', () async {
      final server = _Server({
        'PUT /v1/account/login': (_) => _json({
          'status': 'success',
          'context': {'session_token': 'tok', 'uid': 1},
        }),
      });
      final tracker = MangaUpdatesTracker(client: server.client);
      final session = await tracker.signInWithPassword('me', 'pw');
      expect(session.access, 'tok');
      expect(_body(server.requests.single), {
        'username': 'me',
        'password': 'pw',
      });
    });

    test('a wrong password says why', () async {
      final server = _Server({
        'PUT /v1/account/login': (_) => _json({
          'status': 'exception',
          'reason': 'No user found or the password was incorrect. Try again.',
        }, 401),
      });
      await expectLater(
        MangaUpdatesTracker(
          client: server.client,
        ).signInWithPassword('me', 'bad'),
        throwsA(
          isA<TrackerException>().having(
            (e) => e.message,
            'message',
            contains('password was incorrect'),
          ),
        ),
      );
    });

    test("Cloudflare's check in front of a site says so", () {
      final page = http.Response(
        '<!DOCTYPE html><title>Just a moment...</title>',
        403,
      );
      expect(
        MangaUpdatesTracker().errorMessage(page),
        contains('try again later'),
      );
    });

    test('a series on no list has no entry', () async {
      final server = _Server({
        'GET /v1/series/42': (_) => _json({
          'series_id': 42,
          'title': 'A &amp; B',
          'url': 'https://www.mangaupdates.com/series/x',
          'description': '<b>Story</b>',
          'image': {
            'url': {'original': 'https://img/x.jpg'},
          },
        }),
        'GET /v1/lists/series/42': (_) => _json({'reason': 'x'}, 404),
      });
      final tracker = MangaUpdatesTracker(client: server.client);
      final title = await tracker.title(_session, '42');
      expect(title.title, 'A & B');
      expect(title.summary, 'Story');
      expect(title.cover, 'https://img/x.jpg');
      expect(title.entry, isNull);
    });

    test('adds to a list, then updates and rates', () async {
      final server = _Server({
        'POST /v1/lists/series': (_) => _json({'status': 'success'}),
        'POST /v1/lists/series/update': (_) => _json({'status': 'success'}),
        'PUT /v1/series/42/rating': (_) => _json({'status': 'success'}),
        'DELETE /v1/series/42/rating': (_) => _json({'status': 'success'}),
      });
      final tracker = MangaUpdatesTracker(client: server.client);
      final first = _record(
        trackerId: 7,
        status: MangaUpdatesStatus.reading,
        read: 4,
      );
      await tracker.save(_session, null, first);
      final added = jsonDecode(server.last('POST', '/v1/lists/series').body);
      expect(added, [
        {
          'series': {'id': 42},
          'list_id': 0,
          'status': {'chapter': 4},
        },
      ]);
      expect(
        server.requests.where((r) => r.url.path.endsWith('rating')),
        isEmpty,
      );

      final rated = first.copyWith(score: 8.5);
      await tracker.save(_session, first, rated);
      expect(server.last('POST', '/v1/lists/series/update'), isNotNull);
      expect(_body(server.last('PUT', '/v1/series/42/rating')), {
        'rating': 8.5,
      });

      await tracker.save(_session, rated, rated.copyWith(score: 0));
      expect(server.last('DELETE', '/v1/series/42/rating'), isNotNull);
    });

    test('scores are "-" and tenths from 1.0', () {
      final tracker = MangaUpdatesTracker();
      expect(tracker.scores(null).first, '-');
      expect(tracker.scores(null)[1], '1.0');
      expect(tracker.scores(null).last, '10.0');
      expect(tracker.displayScore(0, null), '-');
      expect(tracker.displayScore(8.5, null), '8.5');
      expect(tracker.scoreValue('-', null), 0);
    });
  });

  group('Shikimori', () {
    test('signs in, keeping the user id', () async {
      final server = _Server({
        'POST /oauth/token': (_) => _json({
          'access_token': 'a',
          'refresh_token': 'r',
          'expires_in': 86400,
        }),
        'GET /api/users/whoami': (_) => _json({'id': 31, 'nickname': 'me'}),
      });
      final tracker = ShikimoriTracker(
        client: server.client,
        clientId: 'id',
        clientSecret: 'secret',
      );
      String? state;
      final session = await tracker.signInOnWeb((url) async {
        state = url.queryParameters['state'];
        expect(
          url.queryParameters['redirect_uri'],
          'kuchie://tracking/shikimori',
        );
        return Uri.parse('kuchie://tracking/shikimori?code=c&state=$state');
      });
      expect(session!.extra['userId'], '31');
      final form = Uri.splitQueryString(
        server.last('POST', '/oauth/token').body,
      );
      expect(form['code'], 'c');
      expect(form['client_secret'], 'secret');
    });

    test('a page sent back with another state is refused', () async {
      final tracker = ShikimoriTracker(clientId: 'id', clientSecret: 's');
      expect(
        () => tracker.signInOnWeb(
          (url) async =>
              Uri.parse('kuchie://tracking/shikimori?code=c&state=x'),
        ),
        throwsA(isA<TrackerException>()),
      );
    });

    test('creates a rate, then changes it by its id', () async {
      final server = _Server({
        'POST /api/v2/user_rates': (_) =>
            _json({'id': 900, 'status': 'watching', 'chapters': 2, 'score': 7}),
        'PUT /api/v2/user_rates/900': (_) => _json({
          'id': 900,
          'status': 'completed',
          'chapters': 10,
          'score': 9,
        }),
      });
      final tracker = ShikimoriTracker(
        client: server.client,
        clientId: 'id',
        clientSecret: 's',
      );
      final session = _session.withExtra({'userId': '31'});
      final first = await tracker.save(
        session,
        null,
        _record(
          trackerId: 4,
          status: ShikimoriStatus.reading,
          read: 2,
          score: 7,
        ),
      );
      final created = _body(server.last('POST', '/api/v2/user_rates'));
      expect(created['user_rate'], {
        'chapters': 2,
        'score': 7,
        'status': 'watching',
        'user_id': '31',
        'target_id': '42',
        'target_type': 'Manga',
      });
      expect(first.libraryId, '900');

      final saved = await tracker.save(
        session,
        _record(trackerId: 4, libraryId: '900'),
        _record(
          trackerId: 4,
          libraryId: '900',
          status: ShikimoriStatus.completed,
          read: 10,
          score: 9,
        ),
      );
      expect(saved.status, ShikimoriStatus.completed);
      expect(_body(server.last('PUT', '/api/v2/user_rates/900'))['user_rate'], {
        'chapters': 10,
        'score': 9,
        'status': 'completed',
      });
    });
  });

  group('Bangumi', () {
    test('collects with POST, then changes with PATCH', () async {
      final server = _Server({
        'POST /v0/users/-/collections/42': (_) => http.Response('', 202),
        'PATCH /v0/users/-/collections/42': (_) => http.Response('', 204),
      });
      final tracker = BangumiTracker(
        client: server.client,
        clientId: 'id',
        clientSecret: 's',
      );
      final record = _record(
        trackerId: 5,
        status: BangumiStatus.reading,
        read: 3,
        score: 8,
      );
      await tracker.save(_session, null, record);
      expect(_body(server.last('POST', '/v0/users/-/collections/42')), {
        'type': 3,
        'rate': 8,
        'ep_status': 3,
        'private': false,
      });
      await tracker.save(_session, record, record.copyWith(lastChapterRead: 4));
      expect(
        _body(server.last('PATCH', '/v0/users/-/collections/42'))['ep_status'],
        4,
      );
      expect(
        server.requests.every((r) => r.headers['User-Agent'] != null),
        isTrue,
      );
    });

    test('a title not collected has no entry', () async {
      final server = _Server({
        'GET /v0/subjects/42': (_) => _json({
          'id': 42,
          'name': 'Original',
          'name_cn': '',
          'platform': '漫画',
          'images': {'large': 'https://img/x.jpg'},
        }),
        'GET /v0/users/me/collections/42': (_) => _json({}, 404),
      });
      final tracker = BangumiTracker(
        client: server.client,
        clientId: 'id',
        clientSecret: 's',
      );
      final title = await tracker.title(
        _session.withExtra({'username': 'me'}),
        '42',
      );
      expect(title.title, 'Original');
      expect(title.url, 'https://bgm.tv/subject/42');
      expect(title.entry, isNull);
      expect(tracker.supportsDeletion, isFalse);
    });
  });

  group('MangaBaka', () {
    test('the PKCE challenge is base64url SHA-256, unpadded', () {
      // Worked out separately with Python's hashlib.
      expect(
        pkceChallenge('dBjftJeZ4CVP-mB92K27uhbUgM5Ki0Ru1M5Ki0Ru1M5'),
        'Am8o2-jz-lDWGyGqQLYAuU76d5Q-_nSPVOVqTkT7ABs',
      );
    });

    test('signs in with PKCE and keeps the refresh token', () async {
      final server = _Server({
        'POST /auth/oauth2/token': (_) => _json({
          'access_token': 'a',
          'refresh_token': 'r',
          'expires_in': 604800,
        }),
      });
      final tracker = MangaBakaTracker(client: server.client, clientId: 'id');
      String? challenge;
      final session = await tracker.signInOnWeb((url) async {
        challenge = url.queryParameters['code_challenge'];
        expect(url.queryParameters['code_challenge_method'], 'S256');
        expect(url.queryParameters['scope'], contains('openid'));
        final state = url.queryParameters['state'];
        return Uri.parse('kuchie://tracking/mangabaka?code=c&state=$state');
      });
      expect(session!.refresh, 'r');
      final form = Uri.splitQueryString(
        server.last('POST', '/auth/oauth2/token').body,
      );
      expect(pkceChallenge(form['code_verifier']!), challenge);
      expect(form.containsKey('client_secret'), isFalse);
    });

    test("Kuchie's MangaBaka client is set", () {
      expect(MangaBakaTracker().available, isTrue);
    });

    test('Coming soon until Kuchie has a MangaBaka client', () {
      expect(MangaBakaTracker(clientId: '').available, isFalse);
      expect(MangaBakaTracker(clientId: '').comingSoon, isTrue);
    });

    test('adds a new title, then updates it', () async {
      final server = _Server({
        'GET /v1/my/library/42': (_) => _json({'status': 404}, 404),
        'POST /v1/my/library/42': (_) =>
            _json({'status': 201, 'data': true}, 201),
        'PUT /v1/my/library/42': (_) => _json({'status': 200, 'data': true}),
      });
      final tracker = MangaBakaTracker(client: server.client, clientId: 'id');
      await tracker.save(
        _session,
        null,
        _record(trackerId: 11, status: MangaBakaStatus.reading, read: 3),
      );
      expect(_body(server.last('POST', '/v1/my/library/42')), {
        'state': 'reading',
        'is_private': false,
        'progress_chapter': 3.0,
      });
      final saved = await tracker.save(
        _session,
        _record(trackerId: 11, status: MangaBakaStatus.reading, read: 3),
        _record(
          trackerId: 11,
          status: MangaBakaStatus.completed,
          read: 9,
          score: 80,
        ),
      );
      expect(saved.score, 80);
      expect(_body(server.last('PUT', '/v1/my/library/42')), {
        'state': 'completed',
        'is_private': false,
        'progress_chapter': 9.0,
        'rating': 80,
        'start_date': null,
        'finish_date': null,
      });
    });

    test('a title not in the library has no entry', () async {
      final server = _Server({
        'GET /v1/series/42': (_) => _json({
          'data': {
            'id': 42,
            'title': 'Please Go Home, Miss Akutsu!',
            'type': 'manga',
            'status': 'releasing',
            'total_chapters': '211',
            'cover': {
              'x250': {'x1': 'https://cdn/c.jpg'},
            },
          },
        }),
        'GET /v1/my/library/42': (_) => _json({'status': 404}, 404),
      });
      final title = await MangaBakaTracker(
        client: server.client,
        clientId: 'id',
      ).title(_session, '42');
      expect(title.title, 'Please Go Home, Miss Akutsu!');
      expect(title.totalChapters, 211);
      expect(title.cover, 'https://cdn/c.jpg');
      expect(title.entry, isNull);
    });
  });

  group('Comick', () {
    Map<String, Object?> entry({Object? rating, String? number = '3'}) => {
      'hid': 'aB7kP2xQ',
      'title': 'Example',
      'status': 1,
      'rating': rating,
      'progress': number == null ? null : {'number': number},
      'country': 'kr',
      'publication_status': 1,
      'url': 'https://comick.dev/comic/example',
    };

    test('signs in with PKCE for the library API', () async {
      final server = _Server({
        'POST /api/auth/oauth2/token': (_) => _json({
          'access_token': 'a',
          'refresh_token': 'r',
          'expires_in': 900,
          'scope': 'library:read library:write offline_access',
        }),
        'GET /integrations/v1/me': (_) => _json({'username': 'Reader'}),
      });
      final tracker = ComickTracker(client: server.client, clientId: 'id');
      final session = await tracker.signInOnWeb((url) async {
        expect(
          url.queryParameters['resource'],
          'https://api.comick.dev/integrations/v1',
        );
        final state = url.queryParameters['state'];
        expect(
          url.queryParameters['redirect_uri'],
          'app.kuchie.reader:/tracking/comick',
        );
        expect(signInScheme(url), 'app.kuchie.reader');
        return Uri.parse(
          'app.kuchie.reader:/tracking/comick?code=c&state=$state',
        );
      });
      expect(session!.extra['username'], 'Reader');
      final form = Uri.splitQueryString(
        server.last('POST', '/api/auth/oauth2/token').body,
      );
      expect(form['resource'], 'https://api.comick.dev/integrations/v1');
      expect(form['code_verifier'], isNotEmpty);
    });

    test('other trackers come back on kuchie://', () {
      expect(
        signInScheme(
          Uri.parse(
            'https://bgm.tv/oauth/authorize?redirect_uri=kuchie://tracking/bangumi',
          ),
        ),
        'kuchie',
      );
      expect(signInScheme(Uri.parse('https://anilist.co/authorize')), 'kuchie');
    });

    test('a sign-in without write access says why', () async {
      final server = _Server({
        'POST /api/auth/oauth2/token': (_) => _json({
          'access_token': 'a',
          'expires_in': 900,
          'scope': 'library:read',
        }),
      });
      final tracker = ComickTracker(client: server.client, clientId: 'id');
      expect(
        () => tracker.signInOnWeb((url) async {
          final state = url.queryParameters['state'];
          return Uri.parse('kuchie://tracking/comick?code=c&state=$state');
        }),
        throwsA(isA<TrackerException>()),
      );
    });

    test('search stays within the 2–100 characters Comick takes', () async {
      final asked = <String>[];
      final server = _Server({
        'GET /integrations/v1/titles': (request) {
          asked.add(request.url.queryParameters['q']!);
          return _json({'data': <Object>[]});
        },
      });
      final tracker = ComickTracker(client: server.client, clientId: 'id');
      expect(await tracker.search(_session, 'a'), isEmpty);
      expect(asked, isEmpty);
      await tracker.search(_session, 'x' * 150);
      expect(asked.single, 'x' * 100);
    });

    test('reads a title by its HID, with the entry', () async {
      final server = _Server({
        'GET /integrations/v1/titles/aB7kP2xQ': (_) =>
            _json({'data': entry()..remove('progress')}),
        'GET /integrations/v1/me/library/aB7kP2xQ': (_) =>
            _json({'data': entry(rating: 8.5, number: '12.5')}),
      });
      final title = await ComickTracker(
        client: server.client,
        clientId: 'id',
      ).title(_session, 'aB7kP2xQ');
      expect(title.remoteId, 'aB7kP2xQ');
      expect(title.type, 'Manhwa');
      expect(title.totalChapters, 0);
      expect(title.entry!.chaptersRead, 12.5);
      expect(title.entry!.score, 8.5);
    });

    test('saves only what changed, keeping a decimal score', () async {
      final server = _Server({
        'PUT /integrations/v1/me/library/aB7kP2xQ': (_) =>
            _json({'data': entry(rating: 8.5, number: '4')}),
      });
      final tracker = ComickTracker(client: server.client, clientId: 'id');
      final before = _record(
        trackerId: 12,
        remoteId: 'aB7kP2xQ',
        status: ComickStatus.reading,
        read: 3,
        score: 8.5,
      );
      await tracker.save(_session, before, before.copyWith(lastChapterRead: 4));
      expect(
        _body(server.last('PUT', '/integrations/v1/me/library/aB7kP2xQ')),
        {
          'status': 1,
          'progress': {'number': '4'},
        },
      );
      await tracker.save(_session, before, before.copyWith(score: 0));
      expect(
        _body(server.last('PUT', '/integrations/v1/me/library/aB7kP2xQ')),
        {'status': 1, 'rating': null},
      );
      expect(tracker.displayScore(8.5, null), '8.5');
      expect(tracker.displayScore(8, null), '8');
    });

    test('a new entry sends its status, progress and score', () async {
      final server = _Server({
        'PUT /integrations/v1/me/library/aB7kP2xQ': (_) =>
            _json({'data': entry(rating: 7)}),
      });
      await ComickTracker(client: server.client, clientId: 'id').save(
        _session,
        null,
        _record(
          trackerId: 12,
          remoteId: 'aB7kP2xQ',
          status: ComickStatus.reading,
          read: 3,
          score: 7,
        ),
      );
      expect(
        _body(server.last('PUT', '/integrations/v1/me/library/aB7kP2xQ')),
        {
          'status': 1,
          'progress': {'number': '3'},
          'rating': 7,
        },
      );
    });
  });

  group('An entry already on the list is read whole; removing works', () {
    test('Kitsu', () async {
      final server = _Server({
        'POST /api/graphql': (request) {
          final query = _body(request)['query'] as String;
          if (query.contains('delete')) {
            return _json({
              'data': {
                'libraryEntry': {
                  'delete': {'errors': <Object>[]},
                },
              },
            });
          }
          return _json({
            'data': {
              'findMangaById': {
                'id': '42',
                'titles': {'preferred': 'Series'},
                'chapterCount': 10,
                'myLibraryEntry': {
                  'id': '900',
                  'status': 'ON_HOLD',
                  'progress': 7,
                  'rating': 16,
                  'private': true,
                  'startedAt': '2026-01-02T00:00:00Z',
                  'finishedAt': null,
                },
              },
            },
          });
        },
      });
      final tracker = KitsuTracker(client: server.client);
      final entry = (await tracker.title(_session, '42')).entry!;
      expect(entry.status, KitsuStatus.onHold);
      expect(entry.chaptersRead, 7);
      expect(entry.score, 16);
      expect(entry.private, isTrue);
      expect(entry.libraryId, '900');
      expect(entry.startDate, isNot('0'));
      await tracker.delete(_session, _record(trackerId: 3, libraryId: '900'));
      expect(_body(server.requests.last)['variables'], {'id': '900'});
    });

    test('MangaUpdates', () async {
      final server = _Server({
        'GET /v1/series/42': (_) => _json({'series_id': 42, 'title': 'Series'}),
        'GET /v1/lists/series/42': (_) => _json({
          'list_id': MangaUpdatesStatus.onHold,
          'status': {'chapter': 7},
        }),
        'GET /v1/series/42/rating': (_) => _json({'rating': 8.5}),
        'POST /v1/lists/series/delete': (_) => _json({'status': 'success'}),
      });
      final tracker = MangaUpdatesTracker(client: server.client);
      final entry = (await tracker.title(_session, '42')).entry!;
      expect(entry.status, MangaUpdatesStatus.onHold);
      expect(entry.chaptersRead, 7);
      expect(entry.score, 8.5);
      await tracker.delete(_session, _record(trackerId: 7));
      expect(jsonDecode(server.last('POST', '/v1/lists/series/delete').body), [
        42,
      ]);
    });

    test('Bangumi', () async {
      final server = _Server({
        'GET /v0/subjects/42': (_) => _json({'id': 42, 'name': 'Series'}),
        'GET /v0/users/me/collections/42': (_) => _json({
          'type': BangumiStatus.onHold,
          'rate': 8,
          'ep_status': 7,
          'private': true,
        }),
      });
      final tracker = BangumiTracker(
        client: server.client,
        clientId: 'id',
        clientSecret: 's',
      );
      final session = _session.withExtra({'username': 'me'});
      final entry = (await tracker.title(session, '42')).entry!;
      expect(entry.status, BangumiStatus.onHold);
      expect(entry.score, 8);
      expect(entry.chaptersRead, 7);
      expect(entry.private, isTrue);
      expect(tracker.supportsDeletion, isFalse);
    });

    test('Shikimori', () async {
      final server = _Server({
        'GET /api/mangas/42': (_) => _json({'id': 42, 'name': 'Series'}),
        'GET /api/v2/user_rates': (request) {
          expect(request.url.queryParameters['user_id'], '31');
          return _json([
            {'id': 900, 'status': 'on_hold', 'score': 8, 'chapters': 7},
          ]);
        },
        'DELETE /api/v2/user_rates/900': (_) => http.Response('', 204),
      });
      final tracker = ShikimoriTracker(
        client: server.client,
        clientId: 'id',
        clientSecret: 's',
      );
      final session = _session.withExtra({'userId': '31'});
      final entry = (await tracker.title(session, '42')).entry!;
      expect(entry.status, ShikimoriStatus.onHold);
      expect(entry.score, 8);
      expect(entry.chaptersRead, 7);
      expect(entry.libraryId, '900');
      await tracker.delete(session, _record(trackerId: 4, libraryId: '900'));
      expect(server.requests.last.method, 'DELETE');
    });

    test('MangaBaka', () async {
      final server = _Server({
        'GET /v1/series/42': (_) => _json({
          'data': {'id': 42, 'title': 'Series'},
        }),
        'GET /v1/my/library/42': (_) => _json({
          'data': {
            'state': 'paused',
            'rating': 85,
            'progress_chapter': 7,
            'start_date': '2026-01-02',
            'finish_date': null,
            'is_private': true,
          },
        }),
        'DELETE /v1/my/library/42': (_) => http.Response('', 204),
      });
      final tracker = MangaBakaTracker(client: server.client, clientId: 'id');
      final entry = (await tracker.title(_session, '42')).entry!;
      expect(entry.status, MangaBakaStatus.paused);
      expect(entry.score, 85);
      expect(entry.chaptersRead, 7);
      expect(entry.private, isTrue);
      expect(entry.startDate, isNot('0'));
      await tracker.delete(_session, _record(trackerId: 11));
      expect(server.requests.last.method, 'DELETE');
    });

    test('Comick', () async {
      final server = _Server({
        'DELETE /integrations/v1/me/library/aB7kP2xQ': (_) =>
            http.Response('', 204),
      });
      await ComickTracker(
        client: server.client,
        clientId: 'id',
      ).delete(_session, _record(trackerId: 12, remoteId: 'aB7kP2xQ'));
      expect(server.requests.single.method, 'DELETE');
    });

    test('an entry already gone counts as removed', () async {
      final gone = _Server({
        'DELETE /v1/my/library/42': (_) => _json({'status': 404}, 404),
        'DELETE /integrations/v1/me/library/42': (_) => _json({}, 404),
        'DELETE /api/v2/user_rates/900': (_) => _json({}, 404),
      });
      await MangaBakaTracker(
        client: gone.client,
        clientId: 'id',
      ).delete(_session, _record(trackerId: 11));
      await ComickTracker(
        client: gone.client,
        clientId: 'id',
      ).delete(_session, _record(trackerId: 12));
      await ShikimoriTracker(
        client: gone.client,
        clientId: 'id',
        clientSecret: 's',
      ).delete(
        _session.withExtra({'userId': '31'}),
        _record(trackerId: 4, libraryId: '900'),
      );
    });
  });

  group('Every tracker', () {
    test('status values read alike in the Library', () {
      for (final tracker in defaultLocalTrackers()) {
        expect(
          parseTrackerStatus(tracker.id, tracker.reading),
          TrackStatus.reading,
          reason: tracker.name,
        );
        expect(
          parseTrackerStatus(tracker.id, tracker.completed),
          TrackStatus.completed,
          reason: tracker.name,
        );
        expect(
          parseTrackerStatus(tracker.id, tracker.planToRead),
          TrackStatus.planToRead,
          reason: tracker.name,
        );
        if (tracker.rereading case final rereading?) {
          expect(
            parseTrackerStatus(tracker.id, rereading),
            TrackStatus.repeating,
            reason: tracker.name,
          );
        }
      }
    });

    test('reading moves each tracker to its own Reading and Completed', () {
      final updates = MangaUpdatesTracker();
      final planned = _record(
        trackerId: 7,
        status: MangaUpdatesStatus.planToRead,
      ).copyWith(totalChapters: 10);
      final reading = withReadProgress(planned, 3, tracker: updates);
      expect(reading.status, MangaUpdatesStatus.reading);
      final done = withReadProgress(reading, 10, tracker: updates);
      expect(done.status, MangaUpdatesStatus.completed);

      final bangumi = BangumiTracker();
      final started = withReadProgress(
        _record(trackerId: 5, status: BangumiStatus.onHold),
        1,
        tracker: bangumi,
      );
      expect(started.status, BangumiStatus.reading);
    });
  });

  group('Repository', () {
    late ProviderContainer container;
    late _MemoryVault vault;
    late LocalTrackStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      vault = _MemoryVault();
      store = LocalTrackStore(vault: vault);
      container = ProviderContainer();
    });
    tearDown(() => container.dispose());

    LocalTrackerRepository repository(List<LocalTracker> trackers) =>
        LocalTrackerRepository(
          container.read(Provider((ref) => ref)),
          trackers: trackers,
          store: store,
        );

    test('lists only trackers Kuchie can sign in to', () async {
      final repo = repository([
        AniListTracker(clientId: ''),
        KitsuTracker(),
        ShikimoriTracker(clientId: '', clientSecret: ''),
        MangaUpdatesTracker(),
      ]);
      final names = [for (final t in (await repo.getTrackers())!) t.name];
      expect(names, ['Kitsu', 'MangaUpdates']);
      expect(repo.usesPassword(KitsuTracker.trackerId), isTrue);
      expect([for (final t in repo.comingSoon) t.name], ['Shikimori']);
    });

    test(
      'a password sign-in is kept, and the tracker shows signed in',
      () async {
        final server = _Server({
          'PUT /v1/account/login': (_) => _json({
            'context': {'session_token': 'tok'},
          }),
        });
        final repo = repository([MangaUpdatesTracker(client: server.client)]);
        await repo.loginCredentials(
          trackerId: MangaUpdatesTracker.trackerId,
          username: ' me ',
          password: 'pw',
        );
        expect(_body(server.requests.single)['username'], 'me');
        final tracker = (await repo.getTrackers())!.single;
        expect(tracker.isLoggedIn, isTrue);
        expect(tracker.scores.first, '-');
      },
    );

    test("a MyAnimeList sign-in from before still reads", () async {
      final expires = DateTime(2030).millisecondsSinceEpoch;
      vault.values['local.tracking.token.1'] = jsonEncode({
        'access': 'a',
        'refresh': 'r',
        'expiresAt': expires,
      });
      final repo = LocalTrackerRepository(
        container.read(Provider((ref) => ref)),
        store: store,
      );
      final mal = (await repo.getTrackers())!.firstWhere((t) => t.id == 1);
      expect(mal.isLoggedIn, isTrue);
      final session = TrackerSession.fromJson(
        jsonDecode(vault.values['local.tracking.token.1']!)
            as Map<String, dynamic>,
      );
      expect(session.refresh, 'r');
      expect(session.expiresAt!.millisecondsSinceEpoch, expires);
    });

    test('a tracker that cannot refresh is marked to sign in again', () async {
      final server = _Server({
        'POST /api/graphql': (_) => _json({
          'errors': [
            {'message': 'unauthorized'},
          ],
        }, 401),
        'POST /api/oauth/token': (_) => _json({'error': 'invalid_grant'}, 400),
      });
      await store.setToken(
        KitsuTracker.trackerId,
        jsonEncode(const TrackerSession(access: 'old', refresh: 'r').toJson()),
      );
      final repo = repository([KitsuTracker(client: server.client)]);
      await expectLater(
        repo.search(trackerId: KitsuTracker.trackerId, query: 'x'),
        throwsA(isA<TrackerUnauthorized>()),
      );
      expect(await store.expired(KitsuTracker.trackerId), isTrue);
    });

    test('scores show as each tracker shows them', () async {
      await store.load();
      await store.put(_record(trackerId: 3, score: 15));
      await store.setToken(
        KitsuTracker.trackerId,
        jsonEncode(_session.toJson()),
      );
      final repo = repository([KitsuTracker()]);
      final record = (await repo.getMangaTrackRecords(1))!.single;
      expect(record.displayScore, '7.5');
      expect(kLocalTrackerScoreMax[KitsuTracker.trackerId], 20);
      expect(kLocalTrackerScoreMax[AniListTracker.trackerId], 100);
    });
  });
}
