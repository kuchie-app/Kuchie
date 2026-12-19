// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../../manga_book/domain/chapter/chapter_model.dart';

/// A tracker that has read further than this library: its name, the chapter
/// it reached, and the unread chapters up to it.
typedef TrackerAhead = ({
  String tracker,
  double chapter,
  List<ChapterDto> unread,
});

/// The tracker that read furthest past [chapters], or null when none is
/// ahead, or none is ahead of [declined] (the chapter last turned down).
TrackerAhead? trackerAhead({
  required Iterable<({String tracker, double chapter})> progress,
  required List<ChapterDto> chapters,
  double declined = 0,
}) {
  ({String tracker, double chapter})? best;
  for (final entry in progress) {
    if (entry.chapter > (best?.chapter ?? 0)) best = entry;
  }
  if (best == null || best.chapter <= declined) return null;
  final numbered = _numbered(chapters);
  final readHere = chapterReadHere(chapters);
  // Trackers count whole chapters: 45 read here and 45 on the tracker agree.
  if (best.chapter <= readHere.floorToDouble()) return null;
  final unread = [
    for (final chapter in numbered)
      if (!chapter.user.isRead &&
          chapter.chapterNumber > 0 &&
          chapter.chapterNumber <= best.chapter)
        chapter,
  ];
  if (unread.isEmpty) return null;
  return (tracker: best.tracker, chapter: best.chapter, unread: unread);
}

/// 45.0 as "45", 45.5 as "45.5".
// A chapter without a number of its own only has its place in the list.
List<ChapterDto> _numbered(List<ChapterDto> chapters) => [
  for (final chapter in chapters)
    if (!chapter.meta.any((meta) => meta.key == unnumberedChapterMetaKey))
      chapter,
];

/// The highest chapter number read in Kuchie; 0 when none is, or when the
/// chapters have no numbers (Local mode's files).
double chapterReadHere(List<ChapterDto> chapters) {
  var readHere = 0.0;
  for (final chapter in _numbered(chapters)) {
    if (chapter.user.isRead && chapter.chapterNumber > readHere) {
      readHere = chapter.chapterNumber;
    }
  }
  return readHere;
}

String trackerChapterLabel(double chapter) => chapter == chapter.truncate()
    ? chapter.toInt().toString()
    : chapter.toString();
