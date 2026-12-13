import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../library/presentation/library/controller/source_groups.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter/merged_chapters.dart';
import '../../updates/widgets/updates_row_actions.dart';
import 'manga_details_controller.dart';
import 'series_chapters.dart';

/// The chapter Resume opens for a series, on every screen that offers it.
final resumeChapterProvider = Provider.autoDispose.family<ChapterDto?, int>((
  ref,
  mangaId,
) {
  final chapters = ref
      .watch(
        seriesChaptersProvider(chapterListOf(mangaId, everyScanlator: true)),
      )
      .chapters
      .value;
  final firstUnread = ref.watch(
    firstUnreadInFilteredChapterListProvider(mangaId: mangaId),
  );
  final elsewhere = ref.watch(readElsewhereProvider(mangaId)).upTo;
  return resumeChapter(
    chapters,
    fallback:
        elsewhere == null ||
            (chapters?.any((chapter) => chapter.user.isRead) ?? false)
        ? firstUnread
        // Not read in this source yet: on from where another one got to.
        : chapters
                  ?.where(
                    (chapter) =>
                        !chapter.user.isRead &&
                        (chapterNumberKey(chapter) ?? -1) > elsewhere * 100,
                  )
                  .fold<ChapterDto?>(
                    null,
                    (next, chapter) =>
                        next == null || chapter.index < next.index
                        ? chapter
                        : next,
                  ) ??
              firstUnread,
  );
});

/// The chapter Resume opens for a series whose chapters may not be loaded yet,
/// or [fallback] of the same series when they cannot be.
Future<({int mangaId, int chapterId})> loadResumeChapter(
  WidgetRef ref,
  int mangaId, {
  required int fallback,
}) async {
  final group = ref.read(sourceGroupsProvider)[mangaId];
  if (group != null) {
    // What is known of every source picks the chapter; only the source it is
    // in has to be ready.
    final resume = ref.listenManual(resumeChapterProvider(mangaId), (_, _) {});
    try {
      final chapter = resume.read();
      final source = chapter?.mangaId ?? mangaId;
      await AsyncValue.guard(() => loadSeriesChapters(ref, source));
      if (resume.read() ?? chapter case final chapter?) {
        return (mangaId: chapter.mangaId, chapterId: chapter.id);
      }
    } finally {
      resume.close();
    }
    return (mangaId: mangaId, chapterId: fallback);
  }
  final chapters = await AsyncValue.guard(
    () => loadSeriesChapters(ref, mangaId),
  );
  return (
    mangaId: mangaId,
    chapterId: resumeChapter(chapters.value)?.id ?? fallback,
  );
}

/// Whether [chapter] was read further than its first page.
bool chapterStarted(ChapterDto chapter) =>
    chapter.user.isRead || chapter.user.lastPageRead > 0;

/// The chapter with the latest read time (not the highest number) while it is
/// unfinished, else the first unread chapter after it, else that same chapter.
/// [fallback] is for a series not read yet, or started over: its read times
/// stay in History. Taken off the history no time is left, so the furthest
/// chapter with a page kept is the one.
ChapterDto? resumeChapter(List<ChapterDto>? chapters, {ChapterDto? fallback}) {
  if (chapters == null || !chapters.any(chapterStarted)) return fallback;
  ChapterDto? latest;
  var latestAt = 0;
  for (final chapter in chapters) {
    final at = int.tryParse(chapter.user.lastReadAt) ?? 0;
    if (at > latestAt) {
      latestAt = at;
      latest = chapter;
    }
  }
  if (latest == null) {
    for (final chapter in chapters) {
      if (!chapter.user.isRead &&
          chapter.user.lastPageRead > 0 &&
          (latest == null || chapter.sourceOrder > latest.sourceOrder)) {
        latest = chapter;
      }
    }
    return latest ?? fallback;
  }
  if (!latest.user.isRead) return latest;
  ChapterDto? next;
  for (final chapter in chapters) {
    if (!chapter.user.isRead &&
        chapter.sourceOrder > latest.sourceOrder &&
        (next == null || chapter.sourceOrder < next.sourceOrder)) {
      next = chapter;
    }
  }
  return next ?? latest;
}
