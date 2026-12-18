// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// Every tracking flow, through the repository both modes use, against a
// tracker that keeps its list in memory. What a real tracker sends is in
// local_trackers_test.dart; this file checks that no flow loses or lowers
// what the user has on their list.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/tracking/data/local/local_track_store.dart';
import 'package:kuchie/src/features/tracking/data/local/local_tracker_repository.dart';
import 'package:kuchie/src/features/tracking/data/local/trackers/local_tracker.dart';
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

/// Chapters read here, by series.
class _Book extends MangaBookRepository {
  _Book()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost'),
          cache: GraphQLCache(),
        ),
      );

  final read = <int, List<double>>{};

  @override
  Future<Map<int, List<ChapterDto>>> getKnownChapters(
    List<int> mangaIds,
  ) async => {
    for (final id in mangaIds)
      id: [
        for (final (i, number) in (read[id] ?? const <double>[]).indexed)
          ChapterDto(
            chapterNumber: number,
            fetchedAt: '0',
            id: i + 1,
            mangaId: id,
            name: 'Chapter $number',
            pageCount: 20,
            realUrl: null,
            scanlator: null,
            sourceOrder: i,
            uploadDate: '0',
            url: '',
            meta: const [],
            user: Fragment$ChapterDto$user(
              isBookmarked: false,
              isDownloaded: false,
              isRead: true,
              lastPageRead: 0,
              lastReadAt: '1',
            ),
          ),
      ],
  };
}

/// A tracker whose list lives in memory. Statuses: 1 Reading, 2 Completed,
/// 3 On hold, 5 Plan to read. Scores 0–10, stored ×10 to see conversion.
class _Site extends LocalTracker {
  _Site({this.id = 90, this.supportsDeletion = true, this.rotates = false});

  @override
  final int id;
  @override
  final bool supportsDeletion;

  /// Whether a refresh token works once only, as MangaBaka's and Comick's.
  final bool rotates;

  final list = <String, TrackerEntry>{};
  final saves = <(LocalTrackRecord?, LocalTrackRecord)>[];
  final deletes = <String>[];
  var refreshes = 0;
  var refusedTokens = 0;

  /// The access token the site takes; others answer 401.
  String validAccess = 'a1';
  final _retired = <String>{};
  var revoked = false;
  Object? failNext;

  /// How long each next call takes to answer, in milliseconds.
  final delays = <int>[];

  @override
  String get name => 'Site $id';
  @override
  String get icon => '';
  @override
  TrackerSignIn get signIn => TrackerSignIn.web;
  @override
  List<(String, int)> get statuses => const [
    ('Reading', 1),
    ('Completed', 2),
    ('On hold', 3),
    ('Plan to read', 5),
  ];
  @override
  int get reading => 1;
  @override
  int get completed => 2;
  @override
  int get planToRead => 5;
  @override
  double get scoreMax => 100;
  @override
  List<String> scores(TrackerSession? session) => [
    for (var i = 0; i <= 10; i++) '$i',
  ];
  @override
  double scoreValue(String picked, TrackerSession? session) =>
      (double.tryParse(picked) ?? 0) * 10;
  @override
  String displayScore(double score, TrackerSession? session) =>
      (score / 10).toStringAsFixed(0);

  Future<void> _gate(TrackerSession session) async {
    final wait = delays.isEmpty ? 0 : delays.removeAt(0);
    await Future<void>.delayed(Duration(milliseconds: wait));
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
    if (revoked || session.access != validAccess) {
      refusedTokens++;
      throw TrackerUnauthorized(name);
    }
  }

  @override
  Future<TrackerSession> refresh(TrackerSession session) async {
    refreshes++;
    await Future<void>.delayed(Duration.zero);
    if (revoked) throw TrackerUnauthorized(name);
    if (rotates) {
      if (_retired.contains(session.refresh)) {
        // MangaBaka: a retired refresh token revokes every token.
        revoked = true;
        throw TrackerUnauthorized(name);
      }
      _retired.add(session.refresh);
    }
    validAccess = 'a${refreshes + 1}';
    return TrackerSession(access: validAccess, refresh: 'r${refreshes + 1}');
  }

  @override
  Future<List<TrackerTitle>> search(TrackerSession s, String query) async {
    await _gate(s);
    return [TrackerTitle(remoteId: '42', title: query, url: '')];
  }

  @override
  Future<TrackerTitle> title(TrackerSession s, String remoteId) async {
    await _gate(s);
    return TrackerTitle(
      remoteId: remoteId,
      title: 'Series $remoteId',
      url: 'https://site/$remoteId',
      totalChapters: 10,
      entry: list[remoteId],
    );
  }

  @override
  Future<TrackerEntry> save(
    TrackerSession s,
    LocalTrackRecord? before,
    LocalTrackRecord next,
  ) async {
    await _gate(s);
    saves.add((before, next));
    return list[next.remoteId] = TrackerEntry(
      status: next.status,
      score: next.score,
      chaptersRead: next.lastChapterRead,
      startDate: next.startDate,
      finishDate: next.finishDate,
      private: next.private,
    );
  }

  @override
  Future<void> delete(TrackerSession s, LocalTrackRecord record) async {
    await _gate(s);
    deletes.add(record.remoteId);
    list.remove(record.remoteId);
  }
}

void main() {
  late ProviderContainer container;
  late LocalTrackStore store;
  late _Book book;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = LocalTrackStore(vault: _MemoryVault());
    book = _Book();
    container = ProviderContainer(
      overrides: [mangaBookRepositoryProvider.overrideWithValue(book)],
    );
  });
  tearDown(() => container.dispose());

  Future<LocalTrackerRepository> repo(
    List<_Site> sites, {
    bool signedIn = true,
  }) async {
    if (signedIn) {
      for (final site in sites) {
        await store.setToken(
          site.id,
          jsonEncode(
            TrackerSession(access: site.validAccess, refresh: 'r1').toJson(),
          ),
        );
      }
    }
    return LocalTrackerRepository(
      container.read(Provider((ref) => ref)),
      trackers: sites,
      store: store,
      localLibrary: false,
    );
  }

  Future<LocalTrackRecord> bind(
    LocalTrackerRepository repo,
    _Site site, {
    int mangaId = 1,
  }) async {
    final dto = await repo.bind(
      mangaId: mangaId,
      trackerId: site.id,
      remoteId: '42',
      private: false,
    );
    return store.record(dto.id)!;
  }

  group('Add tracking', () {
    test('a title not on the list is added as Plan to read', () async {
      final site = _Site();
      final record = await bind(await repo([site]), site);
      expect(site.list['42']!.status, 5);
      expect(site.list['42']!.chaptersRead, 0);
      expect(record.title, 'Series 42');
      expect(site.saves.single.$1, isNull, reason: 'sent as new');
    });

    test('chapters read here make a new entry Reading', () async {
      final site = _Site();
      book.read[1] = [1, 2, 3];
      await bind(await repo([site]), site);
      expect(site.list['42']!.status, 1);
      expect(site.list['42']!.chaptersRead, 3);
      expect(site.list['42']!.startDate, isNot('0'));
    });

    test('a title on the list keeps its status, score and progress', () async {
      final site = _Site()
        ..list['42'] = const TrackerEntry(
          status: 3,
          score: 80,
          chaptersRead: 10,
          startDate: '1000',
        );
      book.read[1] = [1, 2, 3];
      final record = await bind(await repo([site]), site);
      expect(site.saves, isEmpty, reason: 'nothing to send');
      expect(record.status, 3);
      expect(record.score, 80);
      expect(record.lastChapterRead, 10);
      expect(record.startDate, '1000');
    });

    test('reading further here moves the list on, keeping the rest', () async {
      final site = _Site()
        ..list['42'] = const TrackerEntry(
          status: 1,
          score: 70,
          chaptersRead: 2,
        );
      book.read[1] = [1, 2, 3, 4, 5];
      await bind(await repo([site]), site);
      final sent = site.saves.single;
      expect(sent.$1, isNotNull, reason: 'sent as an update');
      expect(site.list['42']!.chaptersRead, 5);
      expect(site.list['42']!.score, 70);
      expect(site.list['42']!.status, 1);
    });

    test('a failed add keeps nothing half-made', () async {
      final site = _Site()..failNext = Exception('offline');
      final r = await repo([site]);
      await expectLater(bind(r, site), throwsException);
      expect(store.recordsFor(1), isEmpty);
    });
  });

  group('Edit', () {
    test('status, score, chapters and dates reach the list', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      await r.update(recordId: record.id, status: 1);
      await r.update(recordId: record.id, scoreString: '8');
      await r.update(recordId: record.id, lastChapterRead: 4);
      await r.update(recordId: record.id, startDate: '5000');
      final entry = site.list['42']!;
      expect(entry.status, 1);
      expect(entry.score, 80, reason: 'the picked score, as stored');
      expect(entry.chaptersRead, 4);
      expect(entry.startDate, '5000');
      final dto = (await r.getMangaTrackRecords(1))!.single;
      expect(dto.displayScore, '8');
    });

    test('lowering chapters by hand is the user\'s choice', () async {
      final site = _Site()
        ..list['42'] = const TrackerEntry(status: 1, chaptersRead: 9);
      final r = await repo([site]);
      final record = await bind(r, site);
      await r.update(recordId: record.id, lastChapterRead: 3);
      expect(site.list['42']!.chaptersRead, 3);
    });

    test('a failed edit leaves the record as it was', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      site.failNext = Exception('offline');
      await expectLater(
        r.update(recordId: record.id, scoreString: '9'),
        throwsException,
      );
      expect(store.record(record.id)!.score, 0);
    });
  });

  group('After reading', () {
    test('progress moves on; the last chapter completes it', () async {
      final site = _Site();
      final r = await repo([site]);
      await bind(r, site);
      book.read[1] = [1, 2];
      await r.trackProgress(1);
      expect(site.list['42']!.chaptersRead, 2);
      expect(site.list['42']!.status, 1);
      book.read[1] = [for (var i = 1; i <= 10; i++) i.toDouble()];
      await r.trackProgress(1);
      expect(site.list['42']!.status, 2);
      expect(site.list['42']!.finishDate, isNot('0'));
    });

    test('never lowers the list, and sends nothing when level', () async {
      final site = _Site()
        ..list['42'] = const TrackerEntry(status: 1, chaptersRead: 8);
      final r = await repo([site]);
      await bind(r, site);
      book.read[1] = [1, 2, 3];
      await r.trackProgress(1);
      expect(site.saves, isEmpty);
      expect(site.list['42']!.chaptersRead, 8);
    });

    test('a decimal chapter counts as the whole one before it', () async {
      final site = _Site();
      final r = await repo([site]);
      await bind(r, site);
      book.read[1] = [1, 2, 2.5];
      await r.trackProgress(1);
      expect(site.list['42']!.chaptersRead, 2);
    });

    test('a signed-out tracker is skipped; the others still move', () async {
      final out = _Site(id: 91);
      final on = _Site(id: 92);
      final r = await repo([out, on]);
      await bind(r, out);
      await bind(r, on);
      await store.setToken(out.id, null);
      book.read[1] = [1, 2, 3];
      await r.trackProgress(1);
      expect(out.list['42']!.chaptersRead, 0);
      expect(on.list['42']!.chaptersRead, 3);
    });

    test('one tracker failing does not stop the others', () async {
      final failing = _Site(id: 91);
      final fine = _Site(id: 92);
      final r = await repo([failing, fine]);
      await bind(r, failing);
      await bind(r, fine);
      book.read[1] = [1, 2, 3];
      failing.failNext = Exception('offline');
      await expectLater(r.trackProgress(1), throwsException);
      expect(fine.list['42']!.chaptersRead, 3);
      final kept = store
          .recordsFor(1)
          .firstWhere((t) => t.trackerId == failing.id);
      expect(kept.lastChapterRead, 0, reason: 'sent again next time');
    });
  });

  group('Remove', () {
    test('without "also remove", the list keeps the title', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      await r.unbind(recordId: record.id);
      await r.unbind(recordId: record.id, deleteRemoteTrack: false);
      expect(site.deletes, isEmpty);
      expect(site.list, contains('42'));
      expect(store.recordsFor(1), isEmpty);
    });

    test('"also remove" takes it off the list', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      await r.unbind(recordId: record.id, deleteRemoteTrack: true);
      expect(site.deletes, ['42']);
      expect(store.recordsFor(1), isEmpty);
    });

    test('a tracker that cannot remove is never asked to', () async {
      final site = _Site(supportsDeletion: false);
      final r = await repo([site]);
      final record = await bind(r, site);
      await r.unbind(recordId: record.id, deleteRemoteTrack: true);
      expect(site.deletes, isEmpty);
      expect(store.recordsFor(1), isEmpty);
    });

    test('a failed remove keeps the record, to try again', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      site.failNext = Exception('offline');
      await expectLater(
        r.unbind(recordId: record.id, deleteRemoteTrack: true),
        throwsException,
      );
      expect(store.record(record.id), isNotNull);
    });
  });

  group('Refresh from the tracker', () {
    test('changes made on the site come in', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      site.list['42'] = const TrackerEntry(
        status: 2,
        score: 90,
        chaptersRead: 10,
      );
      await r.fetch(record.id);
      final now = store.record(record.id)!;
      expect(now.status, 2);
      expect(now.score, 90);
      expect(now.lastChapterRead, 10);
    });

    test('a title removed on the site keeps the record here', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      await r.update(recordId: record.id, lastChapterRead: 4);
      site.list.clear();
      await r.fetch(record.id);
      expect(store.record(record.id)!.lastChapterRead, 4);
    });
  });

  group('Sign-in', () {
    test('an expired token is refreshed once and the call goes on', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      site.validAccess = 'elsewhere'; // the site expired it
      await r.update(recordId: record.id, scoreString: '6');
      expect(site.refreshes, 1);
      expect(site.list['42']!.score, 60);
    });

    test('a refused refresh signs out, keeping every record', () async {
      final site = _Site();
      final r = await repo([site]);
      final record = await bind(r, site);
      site
        ..validAccess = 'elsewhere'
        ..revoked = true;
      await expectLater(
        r.update(recordId: record.id, scoreString: '6'),
        throwsA(isA<TrackerUnauthorized>()),
      );
      expect(await store.expired(site.id), isTrue);
      expect(store.record(record.id), isNotNull);
    });

    test('calls at once share one refresh', () async {
      final site = _Site(rotates: true);
      final r = await repo([site]);
      await bind(r, site);
      await bind(r, site, mangaId: 2);
      site.validAccess = 'elsewhere';
      final ids = [
        for (final t in [...store.recordsFor(1), ...store.recordsFor(2)]) t.id,
      ];
      await Future.wait([
        for (final id in ids) r.update(recordId: id, scoreString: '5'),
      ]);
      expect(site.refreshes, 1);
      expect(site.revoked, isFalse);
    });

    test('a call refused after another refreshed uses the new token, '
        'not the spent refresh token', () async {
      final site = _Site(rotates: true);
      final r = await repo([site]);
      final one = await bind(r, site);
      final two = await bind(r, site, mangaId: 2);
      site
        ..validAccess = 'elsewhere'
        // The first call is refused at once and refreshes; the second, sent
        // with the same old token, is refused only after that.
        ..delays.addAll([0, 60]);
      await Future.wait([
        r.update(recordId: one.id, scoreString: '5'),
        r.update(recordId: two.id, scoreString: '6'),
      ]);
      expect(site.revoked, isFalse, reason: 'MangaBaka would sign out');
      expect(site.refreshes, 1);
      expect(site.list['42']!.score, anyOf(50, 60));
    });

    test('signing out keeps the records; reading sends nothing', () async {
      final site = _Site();
      final r = await repo([site]);
      await bind(r, site);
      await r.logout(site.id);
      book.read[1] = [1, 2];
      await r.trackProgress(1);
      expect(store.recordsFor(1), hasLength(1));
      expect(site.list['42']!.chaptersRead, 0);
    });
  });

  test('search finds titles; "id:" opens one by its id', () async {
    final site = _Site();
    final r = await repo([site]);
    final found = await r.search(trackerId: site.id, query: 'Akutsu');
    expect(found!.single.title, 'Akutsu');
    final byId = await r.search(trackerId: site.id, query: 'id:42');
    expect(byId!.single.title, 'Series 42');
    // iOS capitalises the first letter of a search.
    final capital = await r.search(trackerId: site.id, query: 'Id:42');
    expect(capital!.single.title, 'Series 42');
  });
}
