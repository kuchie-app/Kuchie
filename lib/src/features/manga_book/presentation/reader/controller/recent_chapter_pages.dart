import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../data/manga_book/manga_book_repository.dart';
import '../../../domain/chapter_page/chapter_page_model.dart';
import '../../../domain/chapter_page/graphql/__generated__/fragment.graphql.dart';

/// The page lists of the chapters opened last. Their pages are kept on this
/// device; without the list, a chapter opened again waited until the server
/// had asked the source for it.
final recentChapterPagesProvider = Provider<RecentChapterPages>((ref) {
  // Another server, or another account on it, numbers chapters anew.
  ref.watch(mangaBookRepositoryProvider);
  return RecentChapterPages();
});

class RecentChapterPages {
  static const _most = 20;
  final _lists = <int, ChapterPagesDto>{};

  /// Another device's place in a chapter, come after its pages were shown;
  /// [arrived] says when.
  final late = <int, Fragment$ChapterPagesDto$syncConflict>{};
  final arrived = ValueNotifier(0);

  ChapterPagesDto? operator [](int chapterId) => _lists[chapterId];

  ChapterPagesDto? keep(int chapterId, ChapterPagesDto? pages) {
    if (pages == null || pages.pages.isEmpty) return pages;
    _lists
      ..remove(chapterId)
      ..[chapterId] = pages.copyWith(syncConflict: null);
    if (_lists.length > _most) _lists.remove(_lists.keys.first);
    return pages;
  }
}
