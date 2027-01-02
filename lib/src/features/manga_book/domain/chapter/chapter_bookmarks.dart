// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'chapter_model.dart';
import 'graphql/__generated__/fragment.graphql.dart';

/// The chapter meta that holds which pages are bookmarked, as a JSON list of
/// zero-based pages. It only counts while the chapter's own bookmark is on,
/// the one other clients know and change.
const bookmarkPagesMetaKey = 'kuchie_bookmark_pages';

/// Stands among the bookmarked pages for the chapter itself: bookmarked from
/// a list, or before its pages could be. Without it, taking the last page's
/// bookmark off would lose that one too.
const wholeChapter = -1;

/// [bookmarks] with the chapter's own on or off; those of its pages stay.
Set<int> withWholeChapter(Set<int> bookmarks, bool on) => on
    ? {...bookmarks, wholeChapter}
    : bookmarks.difference(const {wholeChapter});

/// What is bookmarked of a chapter: pages, [wholeChapter], or nothing.
/// [pages] is the value kept under [bookmarkPagesMetaKey].
Set<int> decodeBookmarks({required bool isBookmarked, String? pages}) {
  if (!isBookmarked) return const {};
  final marked = bookmarkPagesOf(pages);
  return marked.isEmpty ? const {wholeChapter} : marked;
}

/// The pages in [value], without what isn't one.
Set<int> bookmarkPagesOf(String? value) {
  if (value == null || value.isEmpty) return const {};
  try {
    return switch (jsonDecode(value)) {
      final List<Object?> pages => {
        for (final page in pages)
          if (page is int && page >= wholeChapter) page,
      },
      _ => const {},
    };
  } on FormatException {
    return const {};
  }
}

/// [bookmarks] as [bookmarkPagesMetaKey] keeps them; null when the chapter's
/// own bookmark says it all.
String? encodeBookmarks(Set<int> bookmarks) =>
    bookmarks.any((page) => page != wholeChapter)
    ? jsonEncode(bookmarks.toList()..sort())
    : null;

/// [theirs] with what changed here between [before] and [now], so pages
/// bookmarked on two devices all stay.
Set<int> mergeBookmarks({
  required Set<int> before,
  required Set<int> now,
  required Set<int> theirs,
}) => {
  for (final page in theirs)
    if (now.contains(page) || !before.contains(page)) page,
  for (final page in now)
    if (!before.contains(page)) page,
};

/// The numbers of [pages] as a chapter row has room for, the first ones.
String bookmarkPagesText(List<int> pages) => [
  for (final page in pages.take(12)) '${page + 1}',
  if (pages.length > 12) '…',
].join(', ');

extension ChapterBookmarks on ChapterDto {
  /// Its bookmarked pages as [bookmarkPagesMetaKey] keeps them.
  String? get bookmarkPagesKept {
    for (final entry in meta) {
      if (entry.key == bookmarkPagesMetaKey) return entry.value;
    }
    return null;
  }

  Set<int> get bookmarks => decodeBookmarks(
    isBookmarked: user.isBookmarked,
    pages: bookmarkPagesKept,
  );

  /// The bookmarked pages, first to last, counted from 0.
  List<int> get bookmarkedPages => [
    for (final page in bookmarks)
      if (page != wholeChapter) page,
  ]..sort();

  /// Whether the chapter itself is bookmarked, not only pages of it. In a
  /// combined series that of any source counts.
  bool get isChapterBookmarked {
    if (!user.isBookmarked) return false;
    for (final entry in meta) {
      if (entry.key == mergedChapterMetaKey) {
        return entry.value == mergedChapterBookmarked;
      }
    }
    return bookmarks.contains(wholeChapter);
  }

  /// Whether pages of it are bookmarked and the chapter itself is not.
  bool get onlyPagesBookmarked => user.isBookmarked && !isChapterBookmarked;

  /// Whether pages are kept for it, even of a bookmark that is off: another
  /// client took it off and knows nothing of them.
  bool get hasBookmarkPages => bookmarkPagesKept != null;

  /// Its meta with [bookmarks] in it, which the chapter's own bookmark goes
  /// along with.
  List<Fragment$ChapterDto$meta> metaWithBookmarks(Set<int> bookmarks) =>
      metaWithPages(encodeBookmarks(bookmarks));

  /// Its meta with [pages] as its [bookmarkPagesKept].
  List<Fragment$ChapterDto$meta> metaWithPages(String? pages) => [
    for (final entry in meta)
      if (entry.key != bookmarkPagesMetaKey) entry,
    if (pages != null)
      Fragment$ChapterDto$meta(key: bookmarkPagesMetaKey, value: pages),
  ];

  ChapterDto withBookmarks(Set<int> bookmarks) => copyWith(
    user: user.copyWith(isBookmarked: bookmarks.isNotEmpty),
    meta: metaWithBookmarks(bookmarks),
  );
}

extension UpdatesRowBookmarks on ChapterWithMangaDto {
  /// [ChapterBookmarks.metaWithPages], as a row of Updates takes it.
  List<Fragment$ChapterWithMangaDto$meta> rowMetaWithPages(String? pages) => [
    for (final entry in metaWithPages(pages))
      Fragment$ChapterWithMangaDto$meta(key: entry.key, value: entry.value),
  ];
}
