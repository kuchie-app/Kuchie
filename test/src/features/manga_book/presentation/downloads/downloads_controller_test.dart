// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/manga_book/data/downloads/downloads_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:kuchie/src/features/manga_book/domain/downloads_queue/downloads_queue_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';

import '../../../../../helpers/legacy_account_access.dart';

GraphQLClient _dummyClient() =>
    GraphQLClient(link: HttpLink('http://localhost:0'), cache: GraphQLCache());

/// Answers each queue fetch from a script, so a test can delay one response or
/// make it fail. The last entry repeats once the script runs out.
class _FakeRepo extends DownloadsRepository {
  _FakeRepo.scripted(this.responses)
    : super(
        _dummyClient(),
        _dummyClient(),
        permissions: legacyAccountPermissions,
      );

  final List<Future<DownloadStatusDto?> Function()> responses;
  int fetches = 0;

  @override
  Future<DownloadStatusDto?> getDownloadStatus() {
    final response = responses[fetches.clamp(0, responses.length - 1)];
    fetches++;
    return response();
  }

  @override
  Future<void> clearDownloads() async {}

  final removals = <List<int>>[];
  Future<void> Function()? onRemove;

  @override
  Future<void> removeChaptersFromDownloadQueue(List<int> chapterIds) async {
    removals.add(chapterIds);
    await onRemove?.call();
  }

  DownloadStatusDto? reorderResult;
  Future<DownloadStatusDto?> Function(int, int)? onReorder;

  @override
  Future<DownloadStatusDto?> reorderDownload(int chapterId, int to) async =>
      onReorder?.call(chapterId, to) ?? reorderResult;
}

Map<String, dynamic> _dequeued(Map<String, dynamic> item) => {
  'type': 'DEQUEUED',
  'download': item,
  '__typename': 'DownloadUpdate',
};

DownloadUpdatesDto _feedMessage({
  bool omitted = false,
  List<Map<String, dynamic>>? initial,
  List<Map<String, dynamic>> updates = const [],
}) => DownloadUpdatesDto.fromJson({
  'state': 'STARTED',
  'omittedUpdates': omitted,
  'updates': updates,
  'initial': initial,
  '__typename': 'DownloadUpdates',
});

Map<String, dynamic> _queueItem({
  required int chapterId,
  required int position,
  String state = 'QUEUED',
  double progress = 0.0,
  int tries = 0,
  int mangaId = 1,
  bool inLibrary = true,
  String? source,
}) => {
  'chapter': {
    'id': chapterId,
    'name': 'Ch. $chapterId',
    'sourceOrder': position,
    'user': {'isDownloaded': false, '__typename': 'ChapterUserType'},
    'pageCount': 0,
    '__typename': 'ChapterType',
  },
  'manga': {
    'id': mangaId,
    'title': 'Series',
    'user': {
      'downloadCount': 0,
      'inLibrary': inLibrary,
      '__typename': 'MangaUserType',
    },
    'thumbnailUrl': null,
    'source': source == null
        ? null
        : {'id': source, '__typename': 'SourceType'},
    '__typename': 'MangaType',
  },
  'progress': progress,
  'state': state,
  'tries': tries,
  'position': position,
  '__typename': 'DownloadType',
};

DownloadStatusDto _status(
  String downloaderState,
  List<Map<String, dynamic>> queue,
) => DownloadStatusDto.fromJson({
  'state': downloaderState,
  'queue': queue,
  '__typename': 'DownloadStatus',
});

/// A container where the live download feed never speaks — the real shape when
/// the queue is paused (nothing changes, so no deltas) or when the server drops
/// updates under a mass enqueue.
Future<ProviderContainer> _silentFeed(DownloadStatusDto status) async {
  final container = ProviderContainer(
    overrides: [
      downloadStatusProvider.overrideWith((ref) => Future.value(status)),
      downloadUpdatesProvider.overrideWith(
        (ref) => const Stream<DownloadUpdatesDto?>.empty(),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(downloadStatusProvider.future);
  return container;
}

void main() {
  test(
    'a reconnect snapshot removes completed downloads from the queue',
    () async {
      final feed = StreamController<DownloadUpdatesDto?>();
      addTearDown(feed.close);
      final active = _queueItem(
        chapterId: 10,
        position: 0,
        state: 'DOWNLOADING',
      );
      final queued = _queueItem(chapterId: 11, position: 1);
      final container = ProviderContainer(
        overrides: [
          downloadStatusProvider.overrideWith(
            (ref) async => _status('STARTED', [active, queued]),
          ),
          downloadUpdatesProvider.overrideWith((ref) => feed.stream),
        ],
      );
      addTearDown(container.dispose);
      container.listen(downloadsMapProvider, (_, _) {});
      await container.read(downloadStatusProvider.future);
      expect(
        container.read(downloadsMapProvider).keys,
        unorderedEquals([10, 11]),
      );

      feed.add(_feedMessage(initial: [queued]));
      await pumpEventQueue();
      expect(container.read(downloadsMapProvider).keys, [11]);

      feed.add(_feedMessage(initial: []));
      await pumpEventQueue();
      expect(container.read(downloadsMapProvider), isEmpty);
    },
  );

  test('state-only and duplicate events do not republish the queue', () async {
    final feed = StreamController<DownloadUpdatesDto?>();
    addTearDown(feed.close);
    final active = _queueItem(chapterId: 10, position: 0, state: 'DOWNLOADING');
    final container = ProviderContainer(
      overrides: [
        downloadStatusProvider.overrideWith(
          (ref) async => _status('STARTED', [active]),
        ),
        downloadUpdatesProvider.overrideWith((ref) => feed.stream),
      ],
    );
    addTearDown(container.dispose);
    final revisions = <Map<int, DownloadDto>>[];
    container.listen(downloadsMapProvider, (_, queue) => revisions.add(queue));
    await container.read(downloadStatusProvider.future);
    await pumpEventQueue();
    revisions.clear();

    feed.add(_feedMessage());
    feed.add(
      _feedMessage(
        updates: [_dequeued(_queueItem(chapterId: 11, position: 1))],
      ),
    );
    feed.add(
      _feedMessage(
        updates: [
          {
            'type': 'PROGRESS',
            'download': active,
            '__typename': 'DownloadUpdate',
          },
        ],
      ),
    );
    await pumpEventQueue();
    expect(revisions, isEmpty);

    feed.add(
      _feedMessage(
        updates: [
          {
            'type': 'PROGRESS',
            'download': {...active, 'progress': 0.5},
            '__typename': 'DownloadUpdate',
          },
        ],
      ),
    );
    await pumpEventQueue();
    expect(revisions.single[10]?.progress, 0.5);
  });

  test(
    'progress updates the relevant row without invalidating layout',
    () async {
      final feed = StreamController<DownloadUpdatesDto?>();
      addTearDown(feed.close);
      final active = _queueItem(
        chapterId: 10,
        position: 0,
        state: 'DOWNLOADING',
      );
      final queued = _queueItem(chapterId: 11, position: 1);
      final container = ProviderContainer(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: AccountCapability.supported),
          ),
          downloadStatusProvider.overrideWith(
            (ref) async => _status('STARTED', [active, queued]),
          ),
          downloadUpdatesProvider.overrideWith((ref) => feed.stream),
        ],
      );
      addTearDown(container.dispose);
      var reordered = 0;
      var visibilityChanges = 0;
      var errorChanges = 0;
      var groupingChanges = 0;
      container.listen(downloadsChapterIdsProvider, (_, _) => reordered++);
      container.listen(
        downloadsVisibilityProvider,
        (_, _) => visibilityChanges++,
      );
      container.listen(
        downloadsErroredChapterIdsProvider,
        (_, _) => errorChanges++,
      );
      container.listen(downloadsSourceIdsProvider, (_, _) => groupingChanges++);
      await container.read(downloadStatusProvider.future);
      await pumpEventQueue();
      reordered = 0;
      visibilityChanges = 0;
      errorChanges = 0;
      groupingChanges = 0;

      feed.add(
        _feedMessage(
          updates: [
            {
              'type': 'PROGRESS',
              'download': {...active, 'progress': 0.5},
              '__typename': 'DownloadUpdate',
            },
          ],
        ),
      );
      await pumpEventQueue();
      expect(container.read(downloadsFromIdProvider(10))?.progress, 0.5);
      expect(reordered, 0);
      expect(visibilityChanges, 0);
      expect(errorChanges, 0);
      expect(groupingChanges, 0);

      feed.add(
        _feedMessage(
          updates: [
            {
              'type': 'POSITION',
              'download': _queueItem(
                chapterId: 10,
                position: 2,
                state: 'DOWNLOADING',
                inLibrary: false,
                source: '42',
              ),
              '__typename': 'DownloadUpdate',
            },
          ],
        ),
      );
      await pumpEventQueue();
      expect(container.read(downloadsChapterIdsProvider), [11, 10]);
      expect(container.read(downloadsVisibilityProvider).visibleIds, [11]);
      expect(container.read(downloadsSourceIdsProvider)[10], '42');
      expect(reordered, 1);
      expect(visibilityChanges, 1);

      feed.add(
        _feedMessage(
          updates: [
            {
              'type': 'ERROR',
              'download': {...queued, 'state': 'ERROR'},
              '__typename': 'DownloadUpdate',
            },
          ],
        ),
      );
      await pumpEventQueue();
      expect(container.read(downloadsErroredChapterIdsProvider), [11]);
    },
  );

  test('moving a series to either end preserves its chapter order', () async {
    var queue = [
      _queueItem(chapterId: 10, mangaId: 2, position: 0),
      _queueItem(chapterId: 11, position: 1),
      _queueItem(chapterId: 12, mangaId: 2, position: 2),
      _queueItem(chapterId: 13, position: 3),
      _queueItem(chapterId: 14, mangaId: 2, position: 4),
    ];
    final repo = _FakeRepo.scripted([() async => _status('STOPPED', queue)]);
    repo.onReorder = (id, to) async {
      final item = queue.removeAt(
        queue.indexWhere((d) => (d['chapter'] as Map)['id'] == id),
      );
      queue.insert(to, item);
      queue = [
        for (var i = 0; i < queue.length; i++) {...queue[i], 'position': i},
      ];
      return _status('STOPPED', queue);
    };
    final container = ProviderContainer(
      overrides: [
        downloadsRepositoryProvider.overrideWithValue(repo),
        downloadUpdatesProvider.overrideWith(
          (ref) => const Stream<DownloadUpdatesDto?>.empty(),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(downloadsChapterIdsProvider, (_, _) {});
    await container.read(downloadStatusProvider.future);
    final controller = container.read(downloadsMapProvider.notifier);

    await controller.moveSeries(1, toTop: true);
    expect(container.read(downloadsChapterIdsProvider), [11, 13, 10, 12, 14]);

    await controller.moveSeries(1, toTop: false);
    expect(container.read(downloadsChapterIdsProvider), [10, 12, 14, 11, 13]);
  });

  group('a queue of thousands changes before the server answers', () {
    final queue = [
      for (var i = 0; i < 3000; i++) _queueItem(chapterId: i, position: i),
    ];
    late _FakeRepo repo;
    late ProviderContainer container;
    late DownloadsMap controller;
    List<int> shown() => container.read(downloadsChapterIdsProvider);

    Future<void> open(List<Map<String, dynamic>> Function() onServer) async {
      repo = _FakeRepo.scripted([() async => _status('STOPPED', onServer())]);
      container = ProviderContainer(
        overrides: [
          downloadsRepositoryProvider.overrideWithValue(repo),
          downloadUpdatesProvider.overrideWith(
            (ref) => const Stream<DownloadUpdatesDto?>.empty(),
          ),
          toastProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      container.listen(downloadsChapterIdsProvider, (_, _) {});
      await container.read(downloadStatusProvider.future);
      controller = container.read(downloadsMapProvider.notifier);
      expect(shown(), hasLength(3000));
    }

    test('cancelling 1000 is one request', () async {
      var server = queue;
      final answer = Completer<void>();
      await open(() => server);
      repo.onRemove = () => answer.future;
      final ids = [for (var i = 0; i < 1000; i++) i];

      final cancelled = controller.cancelQueuedChapters(ids);
      expect(shown(), hasLength(2000));
      expect(shown().first, 1000);

      // One of them another account still wants.
      server = [queue[7], ...queue.skip(1000)];
      answer.complete();
      expect(await cancelled, {7});
      expect(repo.removals, [ids]);
      expect(shown(), hasLength(2001));
    });

    test('a refused cancel puts them back', () async {
      await open(() => queue);
      repo.onRemove = () async => throw StateError('refused');
      await expectLater(
        controller.cancelQueuedChapters([1, 2]),
        throwsStateError,
      );
      expect(shown(), hasLength(3000));
    });

    test('a dragged row stays where it was dropped', () async {
      await open(() => queue);
      final answer = Completer<DownloadStatusDto?>();
      repo.onReorder = (_, _) => answer.future;
      final moved = controller.reorder(5, 0);
      expect(shown().take(3), [5, 0, 1]);
      answer.complete(
        _status('STOPPED', [
          {...queue[5], 'position': 0},
          for (var i = 0; i < 3000; i++)
            if (i != 5) {...queue[i], 'position': i < 5 ? i + 1 : i},
        ]),
      );
      expect(await moved, isTrue);
      expect(shown().take(7), [5, 0, 1, 2, 3, 4, 6]);
    });

    test('many moved together show where they end', () async {
      await open(() => queue);
      final answer = Completer<void>();
      var asked = 0;
      repo.onReorder = (_, _) async {
        asked++;
        await answer.future;
        return null;
      };
      final moved = controller.moveChapters([10, 20, 30], toTop: true);
      expect(shown().take(4), [10, 20, 30, 0]);
      answer.complete();
      await moved;
      expect(asked, 3);
      expect(shown().take(4), [10, 20, 30, 0]);
    });

    test('a move goes back when the server falls silent', () async {
      var away = false;
      await open(() => away ? throw StateError('no answer') : queue);
      away = true;
      repo.onReorder = (_, _) async => throw StateError('no answer');
      await controller.moveChapters([10, 20, 30], toTop: true);
      expect(shown().take(4), [0, 1, 2, 3]);
    });
  });

  group('showDownloadsFAB', () {
    test('shows for a queue the live feed has said nothing about', () async {
      // The regression (#313): the queue arrives via the subscription's
      // `initial` snapshot with an empty delta list, and the old gate read only
      // the deltas — so a paused queue rendered rows with no way to restart it.
      final container = await _silentFeed(
        _status('STOPPED', [
          _queueItem(chapterId: 10, position: 0),
          _queueItem(chapterId: 11, position: 1),
        ]),
      );

      expect(container.read(downloadsChapterIdsProvider), [10, 11]);
      expect(container.read(showDownloadsFABProvider), isTrue);
    });
  });

  group('omitted updates', () {
    test('re-fetches the queue without blanking it', () async {
      // The server drops deltas past `maxUpdates` on a mass enqueue and expects
      // a re-fetch. The queue must survive that reload — an empty frame would
      // take the control down with it, which is the bug all over again.
      // The re-read returns a queue that has moved on, so the assertions can
      // tell "applied" apart from "fetched and thrown away".
      final repo = _FakeRepo.scripted([
        () async => _status('STARTED', [
          _queueItem(chapterId: 10, position: 0),
          _queueItem(chapterId: 11, position: 1),
        ]),
        () async => _status('STARTED', [
          _queueItem(chapterId: 10, position: 0),
          _queueItem(chapterId: 11, position: 1),
          _queueItem(chapterId: 12, position: 2),
        ]),
      ]);
      final feed = StreamController<DownloadUpdatesDto?>();
      addTearDown(feed.close);

      final container = ProviderContainer(
        overrides: [
          downloadsRepositoryProvider.overrideWithValue(repo),
          downloadUpdatesProvider.overrideWith((ref) => feed.stream),
        ],
      );
      addTearDown(container.dispose);

      container.listen(downloadsChapterIdsProvider, (_, _) {});
      await container.read(downloadStatusProvider.future);
      expect(container.read(downloadsChapterIdsProvider), [10, 11]);
      expect(repo.fetches, 1);

      // Record every queue length published from here on: the reload must not
      // pass through an empty frame.
      final seen = <int>[];
      container.listen(
        downloadsChapterIdsProvider,
        (_, next) => seen.add(next.length),
      );

      feed.add(
        DownloadUpdatesDto.fromJson({
          'state': 'STARTED',
          'omittedUpdates': true,
          'updates': const [],
          'initial': null,
          '__typename': 'DownloadUpdates',
        }),
      );
      await pumpEventQueue();

      expect(repo.fetches, 2, reason: 'the dropped batch forces a re-fetch');
      expect(container.read(downloadsChapterIdsProvider), [
        10,
        11,
        12,
      ], reason: 'the re-read is applied, not discarded');
      expect(
        seen,
        isNot(contains(0)),
        reason: 'the queue never went empty mid-reload',
      );
    });

    test(
      'a stale snapshot cannot resurrect a dequeued chapter or undo a clear',
      () async {
        final both = [
          _queueItem(chapterId: 10, position: 0),
          _queueItem(chapterId: 11, position: 1),
        ];
        final slow = Completer<DownloadStatusDto?>();
        final repo = _FakeRepo.scripted([
          () async => _status('STARTED', both),
          () => slow.future,
          () async => _status('STARTED', [both.first]),
        ]);
        final feed = StreamController<DownloadUpdatesDto?>();
        addTearDown(feed.close);

        final container = ProviderContainer(
          overrides: [
            downloadsRepositoryProvider.overrideWithValue(repo),
            downloadUpdatesProvider.overrideWith((ref) => feed.stream),
          ],
        );
        addTearDown(container.dispose);
        container.listen(downloadsChapterIdsProvider, (_, _) {});
        await container.read(downloadStatusProvider.future);
        expect(container.read(downloadsChapterIdsProvider), [10, 11]);

        feed.add(_feedMessage(omitted: true));
        await pumpEventQueue();
        expect(repo.fetches, 2, reason: 'the re-fetch is in flight');

        feed.add(_feedMessage(updates: [_dequeued(both[1])]));
        await pumpEventQueue();
        expect(container.read(downloadsChapterIdsProvider), [10]);

        slow.complete(_status('STARTED', both));
        await pumpEventQueue();

        expect(container.read(downloadsChapterIdsProvider), [
          10,
        ], reason: 'the stale snapshot must not bring chapter 11 back');
        expect(
          repo.fetches,
          3,
          reason: 'it re-reads instead of applying stale',
        );

        // The same guard covers a queue cleared mid-flight.
        final clearedBoth = [
          _queueItem(chapterId: 10, position: 0),
          _queueItem(chapterId: 11, position: 1),
        ];
        final slowClear = Completer<DownloadStatusDto?>();
        final clearedRepo = _FakeRepo.scripted([
          () async => _status('STARTED', clearedBoth),
          () => slowClear.future,
          () async => _status('STOPPED', const []),
        ]);
        final clearedFeed = StreamController<DownloadUpdatesDto?>();
        addTearDown(clearedFeed.close);
        final cleared = ProviderContainer(
          overrides: [
            downloadsRepositoryProvider.overrideWithValue(clearedRepo),
            downloadUpdatesProvider.overrideWith((ref) => clearedFeed.stream),
          ],
        );
        addTearDown(cleared.dispose);
        cleared.listen(downloadsChapterIdsProvider, (_, _) {});
        await cleared.read(downloadStatusProvider.future);

        clearedFeed.add(_feedMessage(omitted: true));
        await pumpEventQueue();

        await cleared.read(downloadsMapProvider.notifier).clearAll();
        await pumpEventQueue();
        expect(cleared.read(downloadsChapterIdsProvider), isEmpty);

        slowClear.complete(_status('STARTED', clearedBoth));
        await pumpEventQueue();

        expect(
          cleared.read(downloadsChapterIdsProvider),
          isEmpty,
          reason: 'the cleared queue must stay cleared',
        );
      },
    );
  });
}
