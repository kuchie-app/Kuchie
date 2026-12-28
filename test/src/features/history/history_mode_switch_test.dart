import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/history/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/history/data/history_repository.dart';
import 'package:kuchie/src/features/history/domain/history_item.dart';
import 'package:kuchie/src/features/history/presentation/history_controller.dart';
import 'package:kuchie/src/features/library/data/server_library_changes.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_history_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repository extends Mock implements HistoryRepository {}

class _Local extends Notifier<bool> {
  @override
  bool build() => true;

  void show(bool local) => state = local;
}

final _localProvider = NotifierProvider<_Local, bool>(_Local.new);

HistoryItemDto _read(int mangaId) => HistoryItemDto(
  id: mangaId * 10,
  chapterNumber: 1,
  fetchedAt: '0',
  mangaId: mangaId,
  name: 'Chapter',
  pageCount: 10,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/c',
  meta: const [],
  manga: Fragment$HistoryChapterDto$manga(
    id: mangaId,
    title: 'Series $mangaId',
    meta: const [],
    user: Fragment$HistoryChapterDto$manga$user(
      inLibrary: true,
      unreadCount: 0,
    ),
  ),
  user: Fragment$HistoryChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: false,
    lastPageRead: 4,
    lastReadAt: '1700000000',
  ),
);

void main() {
  late _Repository server;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    server = _Repository();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWith(
          (ref) => ref.watch(_localProvider),
        ),
        historyRepositoryProvider.overrideWithValue(server),
        localHistoryIndexProvider.overrideWith(
          (ref) async => LocalHistoryIndex(
            items: [_read(1)],
            entries: const {},
            covers: const {},
          ),
        ),
        libraryMangaListProvider.overrideWith((ref) async => const []),
        sourceGroupsProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(container.dispose);
    container.listen(historyGroupedByDateProvider, (_, _) {});
  });

  List<int> shown() => [
    for (final group in container.read(historyGroupedByDateProvider))
      for (final item in group.items) item.mangaId,
  ];
  Future<void> show({required bool local}) async {
    container.read(_localProvider.notifier).show(local);
    await pumpEventQueue();
  }

  test("a server that takes long never lists this iPhone's rows", () async {
    await pumpEventQueue();
    expect(shown(), [1]);
    final answer = Completer<List<HistoryItemDto>>();
    when(server.getReadingHistory).thenAnswer((_) => answer.future);
    await show(local: false);
    // Series 1 has no cover and no page on the server.
    expect(shown(), isEmpty);
    answer.complete([_read(7)]);
    await pumpEventQueue();
    expect(shown(), [7]);
  });

  test('away and back, each keeps its own rows and reads them again', () async {
    when(server.getReadingHistory).thenAnswer((_) async => [_read(7)]);
    await show(local: false);
    expect(shown(), [7]);
    await show(local: true);
    expect(shown(), [1]);
    final answer = Completer<List<HistoryItemDto>>();
    when(server.getReadingHistory).thenAnswer((_) => answer.future);
    container.read(_localProvider.notifier).show(false);
    await pumpEventQueue();
    expect(shown(), [7]);
    answer.complete([_read(8), _read(7)]);
    await pumpEventQueue();
    expect(shown(), [8, 7]);
  });

  test('what a sync brought to the server shows by itself', () async {
    when(server.getReadingHistory).thenAnswer((_) async => [_read(7)]);
    await show(local: false);
    final answer = Completer<List<HistoryItemDto>>();
    when(server.getReadingHistory).thenAnswer((_) => answer.future);
    container.read(serverLibraryChangesProvider.notifier).changed();
    await pumpEventQueue();
    expect(shown(), [7], reason: 'not empty meanwhile');
    answer.complete([_read(8), _read(7)]);
    await pumpEventQueue();
    expect(shown(), [8, 7]);
  });

  test('a refresh that ends after the switch stays with the server', () async {
    when(server.getReadingHistory).thenAnswer((_) async => [_read(7)]);
    await show(local: false);
    final answer = Completer<List<HistoryItemDto>>();
    when(server.getReadingHistory).thenAnswer((_) => answer.future);
    final refresh = container
        .read(readingHistoryProvider(local: false).notifier)
        .refresh();
    await show(local: true);
    answer.complete([_read(9)]);
    await refresh;
    await pumpEventQueue();
    expect(shown(), [1]);
  });
}
