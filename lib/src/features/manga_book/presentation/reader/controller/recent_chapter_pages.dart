import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../../offline/data/offline_database.dart';
import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter/chapter_resume.dart';
import '../../../domain/chapter_page/chapter_page_model.dart';
import '../../../domain/chapter_page/graphql/__generated__/fragment.graphql.dart';
import '../../../domain/manga/manga_model.dart';
import '../../manga_details/controller/shown_marks.dart';

/// The chapters opened since the app started: their page lists, and how they
/// were left. Their pages are kept on this device; without these, a chapter
/// opened again waited until the server, or the source behind it, had
/// answered.
final recentChapterPagesProvider = Provider<RecentChapterPages>((ref) {
  // Another server, or another account on it, numbers chapters anew.
  ref.watch(mangaBookRepositoryProvider);
  final recent = RecentChapterPages();
  // Marked read, unread or bookmarked since, in a chapter list.
  ref.listen(shownMarksProvider, (_, marks) => recent.marked(marks));
  return recent;
});

class RecentChapterPages {
  static const _most = 100;
  final _lists = <int, ChapterPagesDto>{};
  final _left = <int, ChapterDto>{};
  final _series = <int, MangaDto>{};

  /// Chapters whose place here the server has not been told.
  final unsent = <int>{};

  /// Another device's place in a chapter, come after its pages were shown;
  /// [arrived] says when.
  final late = <int, Fragment$ChapterPagesDto$syncConflict>{};

  /// The same for a chapter the server has elsewhere than it was left here.
  final elsewhere = <int, ChapterDto>{};
  final arrived = ValueNotifier(0);

  static void _put<T>(Map<int, T> map, int id, T value) {
    map
      ..remove(id)
      ..[id] = value;
    if (map.length > _most) map.remove(map.keys.first);
  }

  ChapterPagesDto? operator [](int chapterId) => _lists[chapterId];

  ChapterPagesDto? keep(int chapterId, ChapterPagesDto? pages) {
    if (pages == null || pages.pages.isEmpty) return pages;
    _put(_lists, chapterId, pages.copyWith(syncConflict: null));
    return pages;
  }

  /// The chapter as the reader was left in it, or null if it wasn't open.
  ChapterDto? left(int chapterId) => _left[chapterId];

  void leave(ChapterDto chapter) => _put(_left, chapter.id, chapter);

  void forget(int chapterId) {
    _left.remove(chapterId);
    unsent.remove(chapterId);
  }

  MangaDto? series(int mangaId) => _series[mangaId];

  void keepSeries(MangaDto manga) {
    if (!identical(_series[manga.id], manga)) _put(_series, manga.id, manga);
  }

  void marked(Map<int, ChapterMarks> marks) {
    for (final MapEntry(:key, :value) in marks.entries) {
      if (_left[key] case final chapter?) {
        _left[key] = withMarks(chapter, value);
      }
    }
  }

  /// Whole series were marked read or unread: the server knows better now.
  void forgetPlaces() => _left.clear();
}

/// Tells the open reader when the server's [answer] has the chapter at another
/// page than it was [left] at here: another device has read on. Not while the
/// server still waits for the place from here.
Future<void> offerPlaceElsewhere(
  RecentChapterPages recent, {
  required ChapterDto left,
  required ChapterDto answer,
  required OfflineDatabase? db,
}) async {
  int page(ChapterDto chapter) =>
      chapterResumePage(
        isRead: chapter.user.isRead,
        lastPageRead: chapter.user.lastPageRead,
        pageCount: recent[left.id]?.pages.length ?? left.pageCount,
      ) ??
      0;
  if (page(answer) == page(left)) return;
  final kept = await (canBeServerId(left.id) ? db?.chapterById(left.id) : null);
  if (kept != null && (kept.progressDirty || kept.readStateDirty)) return;
  if (recent.unsent.contains(left.id)) return;
  recent.elsewhere[left.id] = answer;
  recent.arrived.value++;
}
