// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/tracking/data/local/local_track_store.dart';
import 'package:kuchie/src/features/tracking/data/local/local_tracker_repository.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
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

LocalTrackRecord _record({int mangaId = 7, double read = 0}) =>
    LocalTrackRecord(
      mangaId: mangaId,
      trackerId: kMyAnimeListTrackerId,
      remoteId: '42',
      title: 'Kept here',
      remoteUrl: 'https://myanimelist.net/manga/42',
      lastChapterRead: read,
    );

MangaDto _serverManga({required List<Object> trackNodes}) => MangaDto.fromJson({
  '__typename': 'MangaType',
  'id': 7,
  'title': 'Server series',
  'user': {
    '__typename': 'MangaUserType',
    'bookmarkCount': 0,
    'downloadCount': 0,
    'inLibrary': true,
    'inLibraryAt': '0',
    'unreadCount': 0,
  },
  'chapters': {'totalCount': 0, '__typename': 'ChapterNodeList'},
  'genre': <String>[],
  'initialized': true,
  'meta': <Object>[],
  'sourceId': '0',
  'status': 'ONGOING',
  'categories': {'nodes': <Object>[], '__typename': 'CategoryNodeList'},
  'trackRecords': {'nodes': trackNodes, '__typename': 'TrackRecordNodeList'},
  'updateStrategy': 'ALWAYS_UPDATE',
  'url': '',
});

/// Server mode tracks with Kuchie's own trackers: the server's trackers and
/// the records bound on it are not used.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each server keeps its own records; the sign-in is shared', () async {
    final vault = _MemoryVault();
    final local = LocalTrackStore(vault: vault);
    LocalTrackStore server(int id) => LocalTrackStore(
      recordsKey: 'server.tracking.records.$id',
      signIns: local,
    );
    final first = server(1);
    final second = server(2);
    for (final store in [local, first, second]) {
      await store.load();
    }

    await first.put(_record(read: 5));
    expect(local.recordsFor(7), isEmpty);
    expect(second.recordsFor(7), isEmpty);
    final again = server(1);
    await again.load();
    expect(again.recordsFor(7).single.lastChapterRead, 5);

    // Signing in once serves both modes.
    await first.setToken(kMyAnimeListTrackerId, 'secret');
    expect(await local.token(kMyAnimeListTrackerId), 'secret');
    expect(vault.values, hasLength(1));
    await second.markExpired(kMyAnimeListTrackerId);
    expect(await local.expired(kMyAnimeListTrackerId), isTrue);
  });

  test('Server mode uses Kuchie\'s trackers, per server', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);

    final repository = container.read(trackerRepositoryProvider);
    expect(repository, isA<LocalTrackerRepository>());
    expect((repository as LocalTrackerRepository).localLibrary, isFalse);
    expect(
      repository,
      isNot(same(container.read(localTrackerRepositoryProvider))),
    );
  });

  test('records kept here replace the server\'s on a series', () async {
    final store = LocalTrackStore(
      vault: _MemoryVault(),
      recordsKey: 'server.tracking.records.test',
    );
    await store.load();
    await store.put(_record());
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final repository = LocalTrackerRepository(
      container.read(Provider((ref) => ref)),
      store: store,
      localLibrary: false,
    );
    await repository.ready();

    final shown = repository.withOwnRecords(
      _serverManga(
        trackNodes: [
          // Bound on the server to another tracker: not shown.
          Fragment$MangaDto$trackRecords$nodes(
            id: 900,
            trackerId: 2,
            remoteId: '1',
            status: 1,
            score: 0,
            title: 'Server record',
          ).toJson(),
        ],
      ),
    );
    final nodes = shown.trackRecords.nodes;
    expect(nodes, hasLength(1));
    expect(nodes.single.trackerId, kMyAnimeListTrackerId);
    expect(nodes.single.title, 'Kept here');
    expect(repository.withOwnRecords(_serverManga(trackNodes: const [])).id, 7);
  });
}
