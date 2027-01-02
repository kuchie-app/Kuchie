// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../sync/data/sync_state_store.dart';
import '../../../domain/chapter/chapter_bookmarks.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'manga_details_controller.dart';

/// What to change of a chapter; null leaves a mark as it is.
typedef ChapterMarks = ({bool? isRead, int? lastPageRead, Set<int>? bookmarks});

ChapterMarks marksOf(ChapterDto chapter) => (
  isRead: chapter.user.isRead,
  lastPageRead: chapter.user.lastPageRead,
  bookmarks: chapter.bookmarks,
);

/// Whether [marks] would change [chapter].
bool marksChange(ChapterDto chapter, ChapterMarks marks) {
  final user = chapter.user;
  return (marks.isRead ?? user.isRead) != user.isRead ||
      (marks.lastPageRead ?? user.lastPageRead) != user.lastPageRead ||
      marks.bookmarks != null && !setEquals(marks.bookmarks, chapter.bookmarks);
}

/// [chapter] with [marks] on it; itself when they change nothing.
ChapterDto withMarks(ChapterDto chapter, ChapterMarks? marks) {
  if (marks == null || !marksChange(chapter, marks)) return chapter;
  final bookmarks = marks.bookmarks;
  if (bookmarks != null) chapter = chapter.withBookmarks(bookmarks);
  return chapter.copyWith(
    user: chapter.user.copyWith(
      isRead: marks.isRead,
      lastPageRead: marks.lastPageRead,
    ),
  );
}

/// [chapters] with each one's [marks] on; the same list when nothing changes.
List<ChapterDto> allWithMarks(
  List<ChapterDto> chapters,
  Map<int, ChapterMarks> marks,
) {
  if (marks.isEmpty) return chapters;
  final next = [
    for (final chapter in chapters) withMarks(chapter, marks[chapter.id]),
  ];
  for (final (index, chapter) in chapters.indexed) {
    if (!identical(chapter, next[index])) return next;
  }
  return chapters;
}

/// A change that shows already, until it is saved.
class MarksChange {
  MarksChange._(this.marks);

  final Map<int, ChapterMarks> marks;

  /// When it was saved, by [ShownMarks]' own count; null while it is not.
  int? _savedAt;
}

/// Marks the reader changed, shown before they are saved. An open chapter
/// list takes them at once, and one that loads meanwhile gets them on top of
/// what was stored before. The state is the latest change, for the lists
/// that hold rows of their own (Updates).
class ShownMarks extends Notifier<Map<int, ChapterMarks>> {
  final List<MarksChange> _changes = [];
  int _count = 0;

  @override
  Map<int, ChapterMarks> build() => const {};

  /// Taken before a list loads and given to [over] with the answer.
  int get now => _count;

  /// Shows [marks] on the chapters of the series [mangaIds].
  MarksChange show(Iterable<int> mangaIds, Map<int, ChapterMarks> marks) {
    // Lists that were loading when an older change was saved are long in.
    if (_changes.length > 20) {
      _changes.removeWhere((change) => change._savedAt != null);
    }
    final change = MarksChange._(marks);
    _changes.add(change);
    _tell(mangaIds, marks);
    return change;
  }

  void saved(MarksChange change) => change._savedAt = ++_count;

  /// Puts the chapters back as [before] had them: it was not saved.
  void takeBack(
    MarksChange change,
    Iterable<int> mangaIds,
    Map<int, ChapterMarks> before,
  ) {
    _changes.remove(change);
    _tell(mangaIds, before);
  }

  void _tell(Iterable<int> mangaIds, Map<int, ChapterMarks> marks) {
    for (final id in mangaIds.toSet()) {
      final list = mangaChapterListProvider(mangaId: id);
      if (ref.read(list.exists)) ref.read(list.notifier).showMarks(marks);
    }
    state = marks;
  }

  /// [loaded] with the changes it may have missed: those still being saved,
  /// and those saved after the load began, at [since].
  List<ChapterDto>? over(List<ChapterDto>? loaded, int since) {
    if (loaded == null || _changes.isEmpty) return loaded;
    var chapters = loaded;
    for (final change in _changes) {
      if (change._savedAt case final saved? when saved <= since) continue;
      chapters = allWithMarks(chapters, change.marks);
    }
    return chapters;
  }
}

final shownMarksProvider = NotifierProvider<ShownMarks, Map<int, ChapterMarks>>(
  ShownMarks.new,
);

/// Chapters just sent for download whose queue doesn't list them yet, and
/// where they go: their rows wait with the queue's clock from the first tap.
class ChaptersQueueing extends Notifier<Map<int, DownloadsTarget>> {
  @override
  Map<int, DownloadsTarget> build() => const {};

  void start(Iterable<int> ids, DownloadsTarget target) =>
      state = {...state, for (final id in ids) id: target};

  void finish(Iterable<int> ids) {
    final done = ids.toSet();
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!done.contains(key)) key: value,
    };
  }
}

final chaptersQueueingProvider =
    NotifierProvider<ChaptersQueueing, Map<int, DownloadsTarget>>(
      ChaptersQueueing.new,
    );
