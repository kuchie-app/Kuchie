// A chapter opened again shows its pages at once; the server is asked behind
// them.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/chapter_page_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_page/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/reader_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/recent_chapter_pages.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';

import 'reader_test_fixtures.dart';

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
    for (var id = 1; id <= 101; id++) {
      recent.keep(id, _pages(2));
    }
    expect(recent[1], isNull);
    expect(recent[2], isNotNull);
  });

  group('a chapter as it was left', () {
    ChapterDto at(int page, {bool read = false, int id = 1}) {
      final chapter = testChapter(id: id);
      return chapter.copyWith(
        pageCount: 20,
        user: chapter.user.copyWith(isRead: read, lastPageRead: page),
      );
    }

    test('follows marks given in a list since', () {
      final recent = container.read(recentChapterPagesProvider)..leave(at(4));
      recent.marked({
        1: (isRead: true, lastPageRead: 0, bookmarks: {wholeChapter}),
        2: (isRead: true, lastPageRead: null, bookmarks: null),
      });
      final left = recent.left(1)!.user;
      expect(
        (left.isRead, left.lastPageRead, left.isBookmarked),
        (true, 0, true),
      );
      expect(recent.left(2), isNull);
    });

    test('is forgotten once whole series are marked', () {
      final recent = container.read(recentChapterPagesProvider)..leave(at(4));
      recent.forgetPlaces();
      expect(recent.left(1), isNull);
    });

    test('only a hundred are kept, the last ones', () {
      final recent = container.read(recentChapterPagesProvider);
      for (var id = 1; id <= 1000; id++) {
        recent.leave(at(1, id: id));
      }
      // Opened again, one is among the last.
      recent.leave(at(1, id: 901));
      recent.leave(at(1, id: 1001));
      expect(recent.left(900), isNull);
      expect(recent.left(901), isNotNull);
      expect(recent.left(902), isNull);
    });

    test("the server's place counts when another device has read on", () async {
      final recent = container.read(recentChapterPagesProvider);
      var arrivals = 0;
      recent.arrived.addListener(() => arrivals++);
      Future<ChapterDto?> offer(ChapterDto left, ChapterDto answer) async {
        recent.elsewhere.clear();
        await offerPlaceElsewhere(recent, left: left, answer: answer, db: null);
        return recent.elsewhere[1];
      }

      expect((await offer(at(4), at(9)))?.user.lastPageRead, 9);
      expect(arrivals, 1);
      // The same place, also when one of them says "read to the end".
      expect(await offer(at(4), at(4)), isNull);
      expect(await offer(at(0), at(19, read: true)), isNull);
      // The server still waits for the place from here.
      recent.unsent.add(1);
      expect(await offer(at(4), at(2)), isNull);
      expect(arrivals, 1);
    });
  });
}
