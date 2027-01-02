// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/downloads/downloads_repository.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/shown_marks.dart';
import 'package:kuchie/src/features/manga_book/widgets/chapter_actions/chapter_bulk_actions.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/sync/controller/save_to_iphone.dart';
import 'package:kuchie/src/features/sync/presentation/save_to_iphone_actions.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/local_collection_fakes.dart';

const _count = 250;

ChapterDto _chapter(
  int id, {
  required int mangaId,
  bool isRead = false,
  int lastPageRead = 0,
}) => ChapterDto(
  chapterNumber: id.toDouble(),
  fetchedAt: '0',
  id: id,
  mangaId: mangaId,
  name: 'Chapter $id',
  pageCount: 10,
  sourceOrder: id,
  uploadDate: '0',
  url: '/$id',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: isRead,
    lastPageRead: lastPageRead,
    lastReadAt: '0',
  ),
);

/// A server whose answers wait until the test lets them through.
class _SlowServer extends MangaBookRepository {
  _SlowServer(this.stored)
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  List<ChapterDto> stored;
  final batches = <ChapterBatch>[];
  final puts = <int>[];
  final waiting = <Completer<void>>[];

  @override
  Future<List<ChapterDto>?> getStoredChapterList(int mangaId) async => [
    ...stored,
  ];

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) async => puts.add(chapterId);

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) async {
    batches.add(batch);
    final answer = Completer<void>();
    waiting.add(answer);
    await answer.future;
    final ids = batch.ids.toSet();
    final ChapterMarks marks = (
      isRead: batch.patch.isRead,
      lastPageRead: batch.patch.lastPageRead,
      bookmarks: switch (batch.patch.isBookmarked) {
        true => const {wholeChapter},
        false => const {},
        null => null,
      },
    );
    stored = [
      for (final chapter in stored)
        ids.contains(chapter.id) ? withMarks(chapter, marks) : chapter,
    ];
  }
}

class _SlowDownloads extends Fake implements DownloadsRepository {
  final asked = <List<int>>[];
  final answer = Completer<void>();

  @override
  Future<void> addChaptersBatchToDownloadQueue(List<int> chapterIds) {
    asked.add(chapterIds);
    return answer.future;
  }
}

class _Queue extends DownloadsMap {
  @override
  Map<int, DownloadDto> build() => const {};

  void list(Map<int, DownloadDto> queue) => state = queue;
}

class _Listed extends Fake implements DownloadDto {}

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

class _Toast extends Fake implements Toast {
  final said = <String>[];
  final errors = <String>[];
  VoidCallback? undo;

  @override
  void show(
    String msg, {
    bool withMicrotask = false,
    bool instantShow = false,
    IconData? icon,
  }) => said.add(msg);

  @override
  void showError(
    String error, {
    bool withMicrotask = false,
    bool instantShow = false,
  }) => errors.add(error);

  @override
  void close() {}

  @override
  void showServerError(Object error) => errors.add('$error');

  @override
  void showFailure(Object error) => errors.add('$error');

  @override
  void showWithAction(
    String msg, {
    required String actionLabel,
    required VoidCallback onAction,
    Duration duration = const Duration(seconds: 5),
    BuildContext? overlayContext,
  }) {
    said.add(msg);
    undo = onAction;
  }
}

/// A page with the action's button; the button goes with the tap, as the
/// selection bar does.
Future<ProviderContainer> _open(
  WidgetTester tester, {
  required List<Override> overrides,
  required int mangaId,
  required Future<void> Function(
    BuildContext context,
    WidgetRef ref,
    VoidCallback close,
  )
  action,
}) async {
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(preferences),
      authCredentialsStoreProvider.overrideWith(_Session.new),
      offlineActiveProvider.overrideWithValue(false),
      saveToIphoneAvailableProvider.overrideWithValue(false),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(
    () => container.read(authCredentialsStoreProvider.future),
  );
  var selecting = true;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => Column(
              children: [
                Consumer(
                  builder: (_, ref, _) {
                    final chapters = ref
                        .watch(mangaChapterListProvider(mangaId: mangaId))
                        .value;
                    final read = chapters?.where((c) => c.user.isRead).length;
                    final marked = chapters
                        ?.where((c) => c.user.isBookmarked)
                        .length;
                    return Text('read $read, bookmarked $marked');
                  },
                ),
                if (selecting)
                  Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () => action(
                        context,
                        ref,
                        () => setState(() => selecting = false),
                      ),
                      child: const Text('Go'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return container;
}

void main() {
  group('Server mode', () {
    late _SlowServer server;
    late _Toast toast;
    setUp(() {
      server = _SlowServer([
        for (var id = 1; id <= _count; id++)
          _chapter(
            id,
            mangaId: 7,
            // A few are read or begun already.
            isRead: id <= 2,
            lastPageRead: id == 3 ? 6 : 0,
          ),
      ]);
      toast = _Toast();
    });
    List<Override> overrides() => [
      localLibraryActiveProvider.overrideWithValue(false),
      mangaBookRepositoryProvider.overrideWith((ref) => server),
      toastProvider.overrideWith((ref) => toast),
    ];

    Future<ProviderContainer> openRead(WidgetTester tester) {
      late final ProviderContainer container;
      MangaChapterList list() =>
          container.read(mangaChapterListProvider(mangaId: 7).notifier);
      return _open(
        tester,
        overrides: overrides(),
        mangaId: 7,
        action: (context, ref, close) => markChaptersRead(
          context: context,
          ref: ref,
          chapters: ref.read(mangaChapterListProvider(mangaId: 7)).value!,
          isRead: true,
          onShown: close,
          refresh: (_) => list().refresh(),
        ),
      ).then((opened) => container = opened);
    }

    testWidgets('hundreds of chapters are read with the tap', (tester) async {
      final container = await openRead(tester);
      await tester.pumpAndSettle();
      expect(find.text('read 2, bookmarked 0'), findsOneWidget);

      await tester.tap(find.text('Go'));
      await tester.pump();
      // The server has not answered, and nobody waits for it.
      expect(server.waiting.single.isCompleted, isFalse);
      expect(find.text('read $_count, bookmarked 0'), findsOneWidget);
      expect(find.text('Go'), findsNothing);
      expect(toast.said, hasLength(1));

      // A list that loads meanwhile still has the old marks.
      await container
          .read(mangaChapterListProvider(mangaId: 7).notifier)
          .refresh();
      await tester.pump();
      expect(find.text('read $_count, bookmarked 0'), findsOneWidget);

      server.waiting.single.complete();
      await tester.pumpAndSettle();
      expect(find.text('read $_count, bookmarked 0'), findsOneWidget);
      expect(server.batches, hasLength(1));
      expect(server.batches.single.ids, hasLength(_count));
      expect(toast.errors, isEmpty);

      // From here on the server's word counts again.
      server.stored = [_chapter(1, mangaId: 7)];
      await container
          .read(mangaChapterListProvider(mangaId: 7).notifier)
          .refresh();
      await tester.pump();
      expect(find.text('read 0, bookmarked 0'), findsOneWidget);
    });

    testWidgets('a change the server refuses goes back, with a notice', (
      tester,
    ) async {
      final container = await openRead(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pump();
      expect(find.text('read $_count, bookmarked 0'), findsOneWidget);

      server.waiting.single.completeError(Exception('down'));
      await tester.pumpAndSettle();
      expect(find.text('read 2, bookmarked 0'), findsOneWidget);
      expect(toast.errors, hasLength(1));
      final third = container
          .read(mangaChapterListProvider(mangaId: 7))
          .value!
          .firstWhere((chapter) => chapter.id == 3);
      expect(third.user.lastPageRead, 6);
    });

    testWidgets('undo shows at once and is saved after what it undoes', (
      tester,
    ) async {
      final container = await openRead(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pump();
      toast.undo!();
      await tester.pump();
      expect(find.text('read 2, bookmarked 0'), findsOneWidget);
      // Still the first request only: the two must not cross.
      expect(server.batches, hasLength(1));

      server.waiting.first.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('read 2, bookmarked 0'), findsOneWidget);
      while (server.waiting.any((answer) => !answer.isCompleted)) {
        server.waiting.firstWhere((answer) => !answer.isCompleted).complete();
        await tester.pump();
      }
      await tester.pumpAndSettle();
      // 247 unread ones and the one left at page 7: two requests.
      expect(server.batches, hasLength(3));
      expect(server.puts, isEmpty);
      expect(find.text('read 2, bookmarked 0'), findsOneWidget);
      final third = container
          .read(mangaChapterListProvider(mangaId: 7))
          .value!
          .firstWhere((chapter) => chapter.id == 3);
      expect(third.user.lastPageRead, 6);
    });

    testWidgets('bookmarks go in one request and show with the tap', (
      tester,
    ) async {
      await _open(
        tester,
        overrides: overrides(),
        mangaId: 7,
        action: (context, ref, close) => setChaptersBookmark(
          ref: ref,
          chapters: ref.read(mangaChapterListProvider(mangaId: 7)).value!,
          isBookmarked: true,
          onShown: close,
          refresh: (_) async {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pump();
      expect(find.text('read 2, bookmarked $_count'), findsOneWidget);
      expect(find.text('Go'), findsNothing);
      server.waiting.single.complete();
      await tester.pumpAndSettle();
      expect(server.batches.single.ids, hasLength(_count));
      expect(server.puts, isEmpty);
      expect(find.text('read 2, bookmarked $_count'), findsOneWidget);
    });

    testWidgets('chapters sent for download wait until the queue has them', (
      tester,
    ) async {
      final downloads = _SlowDownloads();
      final ids = [for (var id = 1; id <= 20; id++) id];
      final container = await _open(
        tester,
        overrides: [
          ...overrides(),
          downloadsRepositoryProvider.overrideWith((ref) => downloads),
          downloadsMapProvider.overrideWith(_Queue.new),
        ],
        mangaId: 7,
        action: (context, ref, close) => queueServerDownload(
          context: context,
          ref: ref,
          chapterIds: ids,
          onShown: close,
          refresh: (_) async {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pump();
      expect(find.text('Go'), findsNothing);
      expect(container.read(chaptersQueueingProvider).keys, ids);

      downloads.answer.complete();
      await tester.pump();
      expect(toast.said, hasLength(1));
      // The queue's feed follows; the clocks stay until then.
      expect(container.read(chaptersQueueingProvider).keys, ids);
      (container.read(downloadsMapProvider.notifier) as _Queue).list({
        for (final id in ids.take(18)) id: _Listed(),
      });
      await tester.pump();
      expect(container.read(chaptersQueueingProvider).keys, [19, 20]);
      await tester.pump(const Duration(seconds: 10));
      expect(container.read(chaptersQueueingProvider), isEmpty);
      expect(downloads.asked.single, ids);
    });

    testWidgets('a refused download takes the clocks away', (tester) async {
      final downloads = _SlowDownloads();
      final container = await _open(
        tester,
        overrides: [
          ...overrides(),
          downloadsRepositoryProvider.overrideWith((ref) => downloads),
          downloadsMapProvider.overrideWith(_Queue.new),
        ],
        mangaId: 7,
        action: (context, ref, close) => queueServerDownload(
          context: context,
          ref: ref,
          chapterIds: [1, 2],
          onShown: close,
          refresh: (_) async {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pump();
      downloads.answer.completeError(StateError('no'));
      await tester.pumpAndSettle();
      expect(container.read(chaptersQueueingProvider), isEmpty);
      expect(toast.errors, hasLength(1));
    });
  });

  group('Local mode', () {
    final mangaId = localLibraryId('series');
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('instant'));
    tearDown(() => directory.deleteSync(recursive: true));

    testWidgets('hundreds of chapters change with the tap', (tester) async {
      final services = fakeLocalCollectionServices(directory);
      final registry = LocalChapterRegistry();
      final numbers = [
        for (var i = 1; i <= _count; i++)
          registry.register((
            seriesId: 'series',
            chapterId: 'c$i',
            title: 'Chapter $i',
            extension: null,
            manga: null,
            chapter: null,
          )),
      ];
      final server = _SlowServer([
        for (final number in numbers) _chapter(number, mangaId: mangaId),
      ]);
      final actions = LocalLibraryActions();
      var changed = 0;
      actions.changed = () => changed++;
      final container = await _open(
        tester,
        overrides: [
          ...localCollectionOverrides(services),
          localLibraryActiveProvider.overrideWithValue(true),
          localChapterRegistryProvider.overrideWithValue(registry),
          localLibraryActionsProvider.overrideWithValue(actions),
          mangaBookRepositoryProvider.overrideWith((ref) => server),
          toastProvider.overrideWith((ref) => _Toast()),
        ],
        mangaId: mangaId,
        action: (context, ref, close) => markChaptersRead(
          context: context,
          ref: ref,
          chapters: ref.read(mangaChapterListProvider(mangaId: mangaId)).value!,
          isRead: true,
          onShown: close,
          refresh: (_) async {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('read 0, bookmarked 0'), findsOneWidget);
      late Map<String, LocalChapterMarks> marks;
      // The catalog is a real one, on real time.
      await tester.runAsync(() async {
        await tester.tap(find.text('Go'));
        await tester.pump();
        expect(changed, 0);
        expect(find.text('read $_count, bookmarked 0'), findsOneWidget);
        expect(find.text('Go'), findsNothing);
        while (changed == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        marks = await services.catalog.chapterMarks('series');
        await services.catalog.close();
      });
      await tester.pumpAndSettle();
      expect(marks, hasLength(_count));
      expect(marks.values.every((mark) => mark.read), isTrue);
      expect(container.read(shownMarksProvider), hasLength(_count));
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    // The clocks used to stay until the page had loaded again, which starts
    // over with every chapter saved, and a second mark spun before the title.
    testWidgets('sent chapters wait only until the queue has them', (
      tester,
    ) async {
      final sent = Completer<int>();
      final actions = LocalLibraryActions()
        ..downloadChapters = (_) => sent.future;
      final chapter = _chapter(localLibraryId('c1'), mangaId: mangaId);
      final container = await _open(
        tester,
        overrides: [
          localLibraryActiveProvider.overrideWithValue(true),
          localLibraryActionsProvider.overrideWithValue(actions),
          mangaBookRepositoryProvider.overrideWith(
            (ref) => _SlowServer([chapter]),
          ),
          toastProvider.overrideWith((ref) => _Toast()),
        ],
        mangaId: mangaId,
        action: (context, ref, close) => queueServerDownload(
          context: context,
          ref: ref,
          chapterIds: [chapter.id],
          onShown: close,
          refresh: (_) => Completer<void>().future,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pump();
      expect(container.read(chaptersQueueingProvider).keys, [chapter.id]);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: IphoneCopyMark(chapter: chapter)),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);

      sent.complete(0);
      await tester.pump();
      expect(container.read(chaptersQueueingProvider), isEmpty);
    });
  });

  test('saving asks the account in Server mode only', () {
    bool allowed({required bool local}) {
      final container = ProviderContainer(
        overrides: [
          localLibraryActiveProvider.overrideWithValue(local),
          // Signed in, but the server can't be reached.
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: AccountCapability.unknown),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container.read(canDownloadChaptersProvider);
    }

    expect(allowed(local: true), isTrue);
    expect(allowed(local: false), isFalse);
  });
}
