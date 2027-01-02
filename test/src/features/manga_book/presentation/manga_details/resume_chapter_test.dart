// Resume follows the chapter read most recently, not the highest one read.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/resume_chapter.dart';
import 'package:material_ui/material_ui.dart';

ChapterDto _chapter(
  int order, {
  bool read = false,
  int page = 0,
  int readAt = 0,
}) => Fragment$ChapterDto(
  chapterNumber: order.toDouble(),
  fetchedAt: '0',
  id: order,
  mangaId: 1,
  name: 'Chapter $order',
  pageCount: 20,
  sourceOrder: order,
  uploadDate: '0',
  url: '/chapter/$order',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: read,
    lastPageRead: page,
    lastReadAt: '$readAt',
  ),
);

/// Answers after a while, as a server does, or not at all once dropped.
class _SlowChapters extends MangaChapterList {
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!ref.mounted) return null;
    ref.keepAlive();
    return [_chapter(1), _chapter(2), _chapter(3, read: true, readAt: 9)];
  }
}

void main() {
  testWidgets('a cover resumes a series that was not opened yet', (
    tester,
  ) async {
    int? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mangaChapterListProvider(mangaId: 1).overrideWith(_SlowChapters.new),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async => opened = (await loadResumeChapter(
                ref,
                1,
                fallback: 1,
              )).chapterId,
              child: const Text('continue'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('continue'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(opened, 3);
  });

  test('reading chapter 7 after chapter 10 resumes chapter 7', () {
    final chapters = [
      for (var i = 1; i <= 12; i++)
        switch (i) {
          10 => _chapter(10, page: 4, readAt: 1000),
          7 => _chapter(7, page: 6, readAt: 2000),
          _ => _chapter(i),
        },
    ];
    expect(resumeChapter(chapters)?.id, 7);
  });

  test('a finished latest chapter resumes the next unread after it', () {
    final chapters = [
      _chapter(5, read: true, readAt: 500),
      _chapter(6, read: true, readAt: 3000),
      _chapter(7, read: true),
      _chapter(8),
      _chapter(9),
    ];
    expect(resumeChapter(chapters)?.id, 8);
  });

  group('chapters read before, up to part of 23', () {
    List<ChapterDto> chapters(ChapterDto again) => [
      for (var i = 1; i <= 25; i++)
        if (i == again.id)
          again
        else if (i < 23)
          _chapter(i, read: true, page: 19, readAt: i)
        else
          _chapter(i, page: i == 23 ? 5 : 0, readAt: i == 23 ? 23 : 0),
    ];

    test('reading 3 again resumes 3', () {
      final again = _chapter(3, read: true, page: 7, readAt: 100);
      expect(resumeChapter(chapters(again))?.id, 3);
    });

    test('3 finished again goes on with 4', () {
      final again = _chapter(3, read: true, page: 19, readAt: 100);
      expect(resumeChapter(chapters(again))?.id, 4);
    });

    test('marking 3 as read again is not reading it', () {
      final marked = _chapter(3, read: true, readAt: 100);
      expect(resumeChapter(chapters(marked))?.id, 23);
    });
  });

  test('scrolling back at the end of the newest one read goes on', () {
    final chapters = [
      _chapter(1, read: true, page: 19, readAt: 1),
      _chapter(2, read: true, page: 18, readAt: 2),
      _chapter(3),
    ];
    expect(resumeChapter(chapters)?.id, 3);
  });

  group('marked as read in one go', () {
    List<ChapterDto> marked(int upTo) => [
      for (var i = 1; i <= 3000; i++)
        if (i <= upTo)
          _chapter(i, read: true, page: 19, readAt: 50)
        else
          _chapter(i),
    ];

    test('the first part of a long series goes on after it', () {
      expect(resumeChapter(marked(1500))?.id, 1501);
      expect(resumeChapter(marked(1500).reversed.toList())?.id, 1501);
    });

    test('a whole series stays with its last chapter', () {
      expect(resumeChapter(marked(3000))?.id, 3000);
      expect(resumeChapter(marked(3000).reversed.toList())?.id, 3000);
    });
  });

  test('nothing read yet falls back to the first unread chapter', () {
    final first = _chapter(1);
    expect(resumeChapter([first, _chapter(2)], fallback: first)?.id, 1);
  });

  test('off the history, the page kept still resumes', () {
    final first = _chapter(1);
    final chapters = [first, _chapter(2, page: 3), _chapter(3, page: 1)];
    expect(resumeChapter(chapters, fallback: first)?.id, 3);
  });

  test('the newest chapter finished stays the one to resume', () {
    final first = _chapter(1);
    final chapters = [
      first,
      _chapter(2),
      _chapter(3, read: true, readAt: 3000),
    ];
    expect(resumeChapter(chapters, fallback: first)?.id, 3);
  });
}
