import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/tracking/data/local/local_track_store.dart';
import 'package:kuchie/src/features/tracking/data/local/local_tracker_repository.dart';
import 'package:kuchie/src/features/tracking/data/local/my_anime_list.dart';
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

const _today = '1000';

LocalTrackRecord _record({
  int status = MalStatus.planToRead,
  double read = 0,
  int total = 0,
  String start = '0',
  String finish = '0',
}) => LocalTrackRecord(
  mangaId: 7,
  trackerId: kMyAnimeListTrackerId,
  remoteId: '42',
  title: 'Title',
  remoteUrl: 'https://myanimelist.net/manga/42',
  status: status,
  lastChapterRead: read,
  totalChapters: total,
  startDate: start,
  finishDate: finish,
);

void main() {
  group('status mapping', () {
    test('rereading is reading with the reread flag', () {
      expect(
        MalStatus.fromRemote(
          const MalListStatus(status: 'reading', rereading: true),
        ),
        MalStatus.rereading,
      );
      expect(MalStatus.toRemote(MalStatus.rereading), 'reading');
      expect(
        MalStatus.fromRemote(const MalListStatus(status: 'plan_to_read')),
        MalStatus.planToRead,
      );
      expect(MalStatus.toRemote(MalStatus.onHold), 'on_hold');
    });
  });

  group('dates', () {
    test('round trip through epoch milliseconds', () {
      final epoch = malDateToEpoch('2026-03-04');
      expect(epoch, DateTime(2026, 3, 4).millisecondsSinceEpoch.toString());
      expect(epochToMalDate(epoch), '2026-03-04');
    });
    test('unset stays unset', () {
      expect(malDateToEpoch(null), '0');
      expect(malDateToEpoch('2026'), '0');
      expect(epochToMalDate('0'), isNull);
    });
  });

  group('read progress', () {
    test('plan to read becomes reading with a start date', () {
      final next = withReadProgress(_record(), 3, today: _today);
      expect(next.status, MalStatus.reading);
      expect(next.lastChapterRead, 3);
      expect(next.startDate, _today);
      expect(next.finishDate, '0');
    });
    test('the last chapter completes it', () {
      final next = withReadProgress(
        _record(status: MalStatus.reading, read: 9, total: 10, start: '5'),
        12,
        today: _today,
      );
      expect(next.status, MalStatus.completed);
      expect(next.lastChapterRead, 10);
      expect(next.startDate, '5');
      expect(next.finishDate, _today);
    });
    test('never lowers progress', () {
      final record = _record(status: MalStatus.reading, read: 5);
      expect(identical(withReadProgress(record, 4), record), isTrue);
      expect(identical(withReadProgress(record, 5), record), isTrue);
    });
    test('rereading keeps its status until the end', () {
      final next = withReadProgress(
        _record(status: MalStatus.rereading, read: 2, total: 10),
        4,
        today: _today,
      );
      expect(next.status, MalStatus.rereading);
      expect(next.startDate, '0');
    });
    test('a completed entry only moves its count', () {
      final next = withReadProgress(
        _record(status: MalStatus.completed, read: 2, finish: '9'),
        4,
        today: _today,
      );
      expect(next.status, MalStatus.completed);
      expect(next.finishDate, '9');
    });
    test('remote dates MAL left out keep the local ones', () {
      final next = withRemoteStatus(
        _record(start: '5'),
        const MalListStatus(status: 'reading', score: 8, chaptersRead: 3),
      );
      expect(next.startDate, '5');
      expect(next.score, 8);
      expect(next.lastChapterRead, 3);
      expect(next.status, MalStatus.reading);
    });
  });

  group('store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('records and tokens survive a reload', () async {
      final vault = _MemoryVault();
      final store = LocalTrackStore(vault: vault);
      await store.load();
      await store.put(_record(read: 3));
      await store.setToken(kMyAnimeListTrackerId, 'secret');

      final again = LocalTrackStore(vault: vault);
      await again.load();
      final records = again.recordsFor(7);
      expect(records, hasLength(1));
      expect(records.single.lastChapterRead, 3);
      expect(records.single.toDto().id, records.single.id);
      expect(await again.token(kMyAnimeListTrackerId), 'secret');
      expect(await again.expired(kMyAnimeListTrackerId), isFalse);

      await again.markExpired(kMyAnimeListTrackerId);
      expect(await again.expired(kMyAnimeListTrackerId), isTrue);
      await again.setToken(kMyAnimeListTrackerId, null);
      expect(vault.values, isEmpty);
      expect(await again.expired(kMyAnimeListTrackerId), isFalse);
    });
  });

  group('MyAnimeList API', () {
    test('authorize URL uses plain PKCE and the registered redirect', () {
      final url = MyAnimeListApi(
        client: MockClient((_) async => http.Response('', 500)),
      ).authorizeUrl(verifier: 'v' * 50, state: 's');
      expect(url.queryParameters['code_challenge_method'], 'plain');
      expect(url.queryParameters['code_challenge'], 'v' * 50);
      expect(url.queryParameters['redirect_uri'], kMalRedirect);
      expect(url.queryParameters['client_id'], kMalClientId);
    });

    test('verifier is 43–128 unreserved characters', () {
      final v = MyAnimeListApi.newVerifier();
      expect(v.length, inInclusiveRange(43, 128));
      expect(RegExp(r'^[A-Za-z0-9\-._~]+$').hasMatch(v), isTrue);
    });

    test('search sends a bearer token and reads nodes', () async {
      late http.Request seen;
      final api = MyAnimeListApi(
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'node': {
                    'id': 2,
                    'title': 'Berserk',
                    'num_chapters': 0,
                    'main_picture': {'medium': 'm.jpg'},
                    'media_type': 'manga',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      final results = await api.search('tok', 'berserk');
      expect(seen.headers['Authorization'], 'Bearer tok');
      expect(seen.url.queryParameters['q'], 'berserk');
      expect(results.single.id, 2);
      expect(results.single.cover, 'm.jpg');
      expect(results.single.url, 'https://myanimelist.net/manga/2');
    });

    test('short queries are not sent', () async {
      var calls = 0;
      final api = MyAnimeListApi(
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      expect(await api.search('tok', 'ab'), isEmpty);
      expect(calls, 0);
    });

    test('401 is unauthorized; deleting a missing entry is fine', () async {
      final api = MyAnimeListApi(
        client: MockClient(
          (request) async =>
              http.Response('{}', request.method == 'DELETE' ? 404 : 401),
        ),
      );
      await expectLater(api.manga('tok', 1), throwsA(isA<MalUnauthorized>()));
      await api.deleteStatus('tok', 1);
    });

    test('update sends only the fields given', () async {
      late http.Request seen;
      final api = MyAnimeListApi(
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            jsonEncode({'status': 'reading', 'num_chapters_read': 4}),
            200,
          );
        }),
      );
      final status = await api.updateStatus('tok', 9, chaptersRead: 4);
      expect(seen.method, 'PATCH');
      expect(seen.bodyFields, {'num_chapters_read': '4'});
      expect(status.chaptersRead, 4);
    });
  });
}
