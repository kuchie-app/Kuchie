// A chapter opened again shows its pages at once; the server is asked behind
// them.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/chapter_page_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/recent_chapter_pages.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';

class _Server extends Fake implements MangaBookRepository {
  final asked = <Completer<ChapterPagesDto?>>[];

  @override
  Future<ChapterPagesDto?> getChapterPages({required int chapterId}) {
    final answer = Completer<ChapterPagesDto?>();
    asked.add(answer);
    return answer.future;
  }
}

ChapterPagesDto _pages(int count, {int? otherDeviceAt}) => ChapterPagesDto(
  chapter: ChapterPagesChapterDto(id: 1, pageCount: count),
  pages: [for (var i = 0; i < count; i++) '/chapter/1/page/$i'],
  syncConflict: otherDeviceAt == null
      ? null
      : Fragment$ChapterPagesDto$syncConflict(
          deviceName: 'Kobo',
          remotePage: otherDeviceAt,
        ),
);

void main() {
  final pages = chapterPagesProvider(chapterId: 1);
  late _Server server;
  late ProviderContainer container;

  setUp(() {
    server = _Server();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        offlineReadDatabaseProvider.overrideWithValue(null),
        mangaBookRepositoryProvider.overrideWith((ref) => server),
      ],
    );
  });
  tearDown(() => container.dispose());

  /// Opens the chapter, reads it and closes it again.
  Future<void> read(ChapterPagesDto? answer) async {
    final reader = container.listen(pages, (_, _) {});
    await pumpEventQueue();
    server.asked.last.complete(answer);
    await pumpEventQueue();
    reader.close();
    await pumpEventQueue();
  }

  test('opened again, the pages are there before the server answers', () async {
    await read(_pages(3));

    container.listen(pages, (_, _) {});
    await pumpEventQueue();
    expect(container.read(pages).value?.pages, hasLength(3));
    expect(server.asked, hasLength(2));

    // Nor does a server that fails now take them away.
    server.asked.last.completeError(StateError('no connection'));
    await pumpEventQueue();
    expect(container.read(pages).value?.pages, hasLength(3));
    expect(container.read(pages).hasError, isFalse);
  });

  test('a chapter without pages is asked for again', () async {
    await read(_pages(0));

    container.listen(pages, (_, _) {});
    await pumpEventQueue();
    expect(container.read(pages).isLoading, isTrue);
  });

  test("another device's place still arrives, once", () async {
    await read(_pages(3, otherDeviceAt: 1));

    final reader = container.listen(pages, (_, _) {});
    await pumpEventQueue();
    expect(container.read(pages).value?.syncConflict, isNull);
    final recent = container.read(recentChapterPagesProvider);
    var arrivals = 0;
    recent.arrived.addListener(() => arrivals++);
    server.asked.last.complete(_pages(3, otherDeviceAt: 2));
    await pumpEventQueue();
    expect(recent.late[1]?.remotePage, 2);
    expect(arrivals, 1);
    expect(server.asked, hasLength(2));
    reader.close();
    await pumpEventQueue();

    // The next opening waits for the server's word about it.
    container.listen(pages, (_, _) {});
    await pumpEventQueue();
    expect(container.read(pages).value?.syncConflict, isNull);
    expect(recent.late, isEmpty);
  });

  test('another server starts without them', () async {
    await read(_pages(3));
    server = _Server();
    container.invalidate(mangaBookRepositoryProvider);

    container.listen(pages, (_, _) {});
    await pumpEventQueue();
    expect(container.read(pages).isLoading, isTrue);
  });

  test('only the chapters opened last are kept', () {
    final recent = container.read(recentChapterPagesProvider);
    for (var id = 1; id <= 21; id++) {
      recent.keep(id, _pages(2));
    }
    expect(recent[1], isNull);
    expect(recent[2], isNotNull);
  });
}
