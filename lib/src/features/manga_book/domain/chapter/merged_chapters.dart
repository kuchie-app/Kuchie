// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';

import '../manga/source_group.dart';
import 'chapter_bookmarks.dart';
import 'chapter_model.dart';
import 'chapter_name_number.dart';
import 'graphql/__generated__/fragment.graphql.dart';
import 'missing_chapters.dart';

/// One source's chapters, as [mergeChapters] takes them.
typedef SourceChapters = ({int mangaId, List<ChapterDto> chapters});

/// Chapters of several sources as one list.
class MergedChapters {
  const MergedChapters({required this.chapters, required this.versions});

  /// One entry per chapter, first to last. Each is a real chapter of one
  /// source, showing read, bookmarked and last read as any version has them.
  final List<ChapterDto> chapters;

  /// Every version's own row, by the number of any of them.
  final Map<int, List<ChapterDto>> versions;

  int get unread => chapters.where((chapter) => !chapter.user.isRead).length;

  /// Every source's version of [chapter], which may be newer than this list.
  List<ChapterDto> versionsOf(ChapterDto chapter) {
    if (versions[chapter.id] case final known?) return known;
    final number = chapterNumberKey(chapter);
    if (number == null) return const [];
    final same = chapters.firstWhereOrNull(
      (row) => chapterNumberKey(row) == number,
    );
    return versions[same?.id] ?? const [];
  }
}

/// How much of the shared number range two sources must agree on. Sources
/// numbering alike agree on nearly all of it; one that splits chapters into
/// 1.1, 1.2 agrees with one that doesn't on almost none.
const _numbersAgree = 0.8;

/// Too few shared chapters to tell anything from.
const _tooFewToTell = 3;

/// Whether chapter numbers mean the same chapters in [a] and [b], so that
/// mixing them neither doubles chapters nor puts them out of order.
bool chapterNumbersMatch(List<ChapterDto> a, List<ChapterDto> b) {
  if (_restarts(a) || _restarts(b)) return false;
  final first = _numbers(a), second = _numbers(b);
  if (first.isEmpty || second.isEmpty) return false;
  final from = [first.min, second.min].max;
  final to = [first.max, second.max].min;
  bool shared(int key) => key >= from && key <= to;
  final here = first.where(shared).toSet();
  final there = second.where(shared).toSet();
  final fewest = [here.length, there.length].min;
  if (fewest < _tooFewToTell) return true;
  return here.intersection(there).length / fewest >= _numbersAgree;
}

/// The sources of [group] whose chapters "All sources" shows, the leading one
/// first. Unless the reader chose otherwise, only those in the first source's
/// language whose chapter numbers agree with it. [chapters] holds the lists
/// known so far.
List<int> sourcesInAll(SourceGroup group, Map<int, List<ChapterDto>> chapters) {
  final shown = <int>[];
  List<ChapterDto>? leading;
  for (final member in group.members) {
    final own = chapters[member.mangaId];
    if (own == null || own.isEmpty) continue;
    final asked = member == group.main ? true : member.inAll;
    if (asked == false) continue;
    if (asked == null) {
      if (!sameSourceLanguage(group.main.language, member.language)) continue;
      if (leading != null && !chapterNumbersMatch(leading, own)) continue;
    }
    shown.add(member.mangaId);
    leading ??= own;
  }
  return shown;
}

/// Puts [sources] together, the first one leading: its chapters come first,
/// the others fill in what it lacks. A chapter opens in the version being
/// read, then one already downloaded, then the first source's.
///
/// [keepChapterId] is the version of its chapter that stays in the list,
/// for the reader that has it open.
MergedChapters mergeChapters(
  List<SourceChapters> sources, {
  int? keepChapterId,
}) {
  final units = <_Unit>[];
  final byNumber = <int, _Unit>{};
  final byName = <String, _Unit>{};
  final added = <_Unit>[];
  for (final (index, source) in sources.indexed) {
    final lead = units.isEmpty && added.isEmpty;
    final ordered = [...source.chapters]
      ..sort((a, b) {
        final byOrder = a.sourceOrder.compareTo(b.sourceOrder);
        return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
      });
    _Unit? previous;
    for (final chapter in ordered) {
      final number = chapterNumberKey(chapter);
      final name = _name(chapter);
      final _Unit? known;
      if (lead) {
        // The leading source keeps every row; only releases of one chapter
        // by several scanlators, listed together, share theirs.
        known = number != null && previous?.number == number ? previous : null;
      } else {
        known = number != null ? byNumber[number] : byName[name];
      }
      if (known != null) {
        (known.versions[index] ??= []).add(chapter);
        previous = known;
        continue;
      }
      // Without a number there is no telling where it belongs.
      if (!lead && number == null) continue;
      final unit = _Unit(number)..versions[index] = [chapter];
      (lead ? units : added).add(unit);
      if (number == null) {
        byName.putIfAbsent(name, () => unit);
      } else {
        byNumber.putIfAbsent(number, () => unit);
      }
      previous = unit;
    }
  }
  final placed = _place(units, added);
  final chapters = <ChapterDto>[];
  final versions = <int, List<ChapterDto>>{};
  for (final unit in placed) {
    final all = [for (final rows in unit.versions.values) ...rows];
    for (final version in all) {
      versions[version.id] = all;
    }
    for (final row in unit.chosen(keepChapterId)) {
      chapters.add(_shown(row, all, order: chapters.length));
    }
  }
  return MergedChapters(chapters: chapters, versions: versions);
}

/// The numbers of the chapters read in [chapters].
ReadNumbers readNumbers(List<ChapterDto> chapters) => ReadNumbers._({
  for (final chapter in chapters)
    if (chapter.user.isRead) ?chapterNumberKey(chapter),
});

class ReadNumbers {
  const ReadNumbers._(this._read);

  final Set<int> _read;

  double? get furthest => _read.isEmpty ? null : _read.max / 100;

  bool contains(ChapterDto chapter) =>
      _read.contains(chapterNumberKey(chapter));
}

/// A chapter and every source's versions of it, by source index.
class _Unit {
  _Unit(this.number);

  final int? number;
  final versions = <int, List<ChapterDto>>{};

  List<ChapterDto> chosen(int? keepChapterId) {
    final all = versions.values;
    if (all.length == 1) return all.first;
    final kept = all.firstWhereOrNull(
      (rows) => rows.any((row) => row.id == keepChapterId),
    );
    if (kept != null) return kept;
    if (!all.any((rows) => rows.any((row) => row.user.isRead))) {
      List<ChapterDto>? started;
      var startedAt = -1;
      for (final rows in all) {
        for (final row in rows) {
          final at = int.tryParse(row.user.lastReadAt) ?? 0;
          if (row.user.lastPageRead > 0 && at > startedAt) {
            started = rows;
            startedAt = at;
          }
        }
      }
      if (started != null) return started;
    }
    return all.firstWhereOrNull(
          (rows) => rows.any((row) => row.user.isDownloaded),
        ) ??
        all.first;
  }
}

/// Slips the chapters the leading source lacks in behind the nearest lower
/// number it has.
List<_Unit> _place(List<_Unit> lead, List<_Unit> added) {
  if (added.isEmpty) return lead;
  final anchors = [
    for (final (index, unit) in lead.indexed)
      if (unit.number case final number?) (number: number, index: index),
  ]..sort((a, b) => a.number.compareTo(b.number));
  final after = <int, List<_Unit>>{};
  for (final unit in [...added]..sort((a, b) => a.number! - b.number!)) {
    var low = 0, high = anchors.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (anchors[middle].number < unit.number!) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    (after[low == 0 ? -1 : anchors[low - 1].index] ??= []).add(unit);
  }
  return [
    ...?after[-1],
    for (final (index, unit) in lead.indexed) ...[unit, ...?after[index]],
  ];
}

ChapterDto _shown(
  ChapterDto row,
  List<ChapterDto> versions, {
  required int order,
}) {
  var lastReadAt = row.user.lastReadAt;
  // Its own bookmarked pages, or else another source's.
  final pages = row.bookmarkedPages.isNotEmpty
      ? row
      : versions.firstWhereOrNull((v) => v.bookmarkedPages.isNotEmpty);
  for (final version in versions) {
    if ((int.tryParse(version.user.lastReadAt) ?? 0) >
        (int.tryParse(lastReadAt) ?? 0)) {
      lastReadAt = version.user.lastReadAt;
    }
  }
  return row.copyWith(
    // Its place in its own source's list says nothing in this one.
    chapterNumber: _unnumbered(row)
        ? chapterNumberInName(row.name) ?? -1
        : row.chapterNumber,
    sourceOrder: order,
    meta: [
      for (final entry in row.meta)
        if (entry.key != bookmarkPagesMetaKey) entry,
      for (final entry in pages?.meta ?? const <Fragment$ChapterDto$meta>[])
        if (entry.key == bookmarkPagesMetaKey) entry,
      Fragment$ChapterDto$meta(
        key: mergedChapterMetaKey,
        value: versions.any((version) => version.isChapterBookmarked)
            ? mergedChapterBookmarked
            : 'true',
      ),
    ],
    user: row.user.copyWith(
      isRead: versions.any((version) => version.user.isRead),
      isBookmarked: versions.any((version) => version.user.isBookmarked),
      lastReadAt: lastReadAt,
    ),
  );
}

/// A chapter's number to tell it by among several sources, by the hundredth,
/// the tolerance chapter matching uses elsewhere. From a source that gives
/// none it is the one in its name; null without that.
int? chapterNumberKey(ChapterDto chapter) {
  final number = _unnumbered(chapter)
      ? chapterNumberInName(chapter.name) ?? -1
      : chapter.chapterNumber;
  return number.isFinite && number >= 0 ? (number * 100).round() : null;
}

bool _unnumbered(ChapterDto chapter) =>
    chapter.meta.any((meta) => meta.key == unnumberedChapterMetaKey);

/// How many chapters are missing between [lower] and [higher]. Places in the
/// list that stand in for numbers only compare within one source's own list.
int chaptersBetween(ChapterDto? lower, ChapterDto? higher) {
  if (lower == null || higher == null) return 0;
  if (lower.mangaId == higher.mangaId && !lower.isMerged && !higher.isMerged) {
    return chapterGap(higher: higher.chapterNumber, lower: lower.chapterNumber);
  }
  double? number(ChapterDto chapter) => switch (chapterNumberKey(chapter)) {
    final key? => key / 100,
    null => null,
  };
  return chapterGap(higher: number(higher), lower: number(lower));
}

Set<int> _numbers(List<ChapterDto> chapters) => {
  for (final chapter in chapters) ?chapterNumberKey(chapter),
};

String _name(ChapterDto chapter) =>
    chapter.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Whether the numbers start over, as with a new season: the same number
/// then means different chapters.
bool _restarts(List<ChapterDto> chapters) {
  final ordered = [...chapters]
    ..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder));
  final seen = <int>{};
  int? previous;
  var again = 0;
  for (final chapter in ordered) {
    final number = chapterNumberKey(chapter);
    if (number == null || number == previous) continue;
    if (!seen.add(number)) again++;
    previous = number;
  }
  return again >= _tooFewToTell && again / seen.length > 1 - _numbersAgree;
}
