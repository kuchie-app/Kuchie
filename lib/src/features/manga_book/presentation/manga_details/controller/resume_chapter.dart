import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../domain/chapter/chapter_model.dart';
import '../../updates/widgets/updates_row_actions.dart';
import 'manga_details_controller.dart';

/// The chapter Resume opens for a series, on every screen that offers it.
final resumeChapterProvider = Provider.autoDispose.family<ChapterDto?, int>(
  (ref, mangaId) => resumeChapter(
    ref.watch(mangaChapterListProvider(mangaId: mangaId)).value,
    fallback: ref.watch(
      firstUnreadInFilteredChapterListProvider(mangaId: mangaId),
    ),
  ),
);

/// The chapter Resume opens for a series whose chapters may not be loaded yet,
/// or [fallback] when they cannot be.
Future<int> loadResumeChapterId(
  WidgetRef ref,
  int mangaId, {
  required int fallback,
}) async {
  final chapters = await AsyncValue.guard(
    () => loadSeriesChapters(ref, mangaId),
  );
  return resumeChapter(chapters.value)?.id ?? fallback;
}

/// The chapter with the latest read time (not the highest number) while it is
/// unfinished, else the first unread chapter after it, else that same chapter.
/// [fallback] is for a series not read yet.
ChapterDto? resumeChapter(List<ChapterDto>? chapters, {ChapterDto? fallback}) {
  if (chapters == null || chapters.isEmpty) return fallback;
  ChapterDto? latest;
  var latestAt = 0;
  for (final chapter in chapters) {
    final at = int.tryParse(chapter.user.lastReadAt) ?? 0;
    if (at > latestAt) {
      latestAt = at;
      latest = chapter;
    }
  }
  if (latest == null) return fallback;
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
