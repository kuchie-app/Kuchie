// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../library/presentation/library/controller/source_groups.dart';
import '../../../../local_collection/data/local_library_bridge.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter/graphql/__generated__/fragment.graphql.dart';
import '../../../domain/manga/graphql/__generated__/fragment.graphql.dart';
import '../../../domain/manga/manga_model.dart';

/// How Updates lists combined series: a new chapter once, from the source
/// that had it first, under the first source's name.
class CombinedUpdates {
  CombinedUpdates(
    Iterable<CombinedSeries> series,
    this._library, {
    required this.foundWhenListed,
  }) : _series = {
         for (final combined in series)
           for (final id in combined.mixed) id: combined,
       };

  final Map<int, CombinedSeries> _series;
  final Map<int, MangaDto> _library;

  /// Local mode keeps no time a chapter was found: one that isn't in the
  /// list was there before.
  final bool foundWhenListed;

  /// The series [mangaId]'s rows are grouped under.
  int seriesOf(int mangaId) => _series[mangaId]?.group.main.mangaId ?? mangaId;

  /// The rows to show of [rows], by chapter.
  Map<int, ChapterWithMangaDto> shown(List<ChapterWithMangaDto> rows) {
    final listed = {for (final row in rows) row.id: row};
    final alike = <(String, int), List<ChapterWithMangaDto>>{};
    for (final row in rows) {
      final combined = _series[row.mangaId];
      if (combined == null) continue;
      (alike[(combined.group.id, _number(row))] ??= []).add(row);
    }
    // When a version was found, and its source's place: earliest wins.
    (int, int)? found(CombinedSeries combined, ChapterDto version) {
      final at = int.tryParse((listed[version.id] ?? version).fetchedAt) ?? 0;
      final known = listed.containsKey(version.id);
      if (!known && !foundWhenListed && at == 0) return null;
      return (
        known || !foundWhenListed ? at : 0,
        combined.mixed.indexOf(version.mangaId),
      );
    }

    ChapterWithMangaDto? show(ChapterWithMangaDto row) {
      final combined = _series[row.mangaId];
      if (combined == null) return row;
      final others = <int, ChapterDto>{
        for (final version in combined.chapters.versionsOf(row))
          version.id: version,
        for (final other in alike[(combined.group.id, _number(row))]!)
          other.id: other,
      };
      final own = found(combined, row)!;
      for (final other in others.values) {
        if (other.mangaId == row.mangaId) continue;
        final theirs = found(combined, other);
        if (theirs == null) continue;
        if (theirs.$1 < own.$1 || (theirs.$1 == own.$1 && theirs.$2 < own.$2)) {
          return null;
        }
      }
      final main = _library[combined.group.main.mangaId];
      return row.copyWith(
        user: row.user.copyWith(
          isRead:
              row.user.isRead ||
              others.values.any((version) => version.user.isRead),
        ),
        manga: main == null || main.id == row.manga.id
            ? row.manga
            : row.manga.copyWith(
                title: main.title,
                thumbnailUrl: main.thumbnailUrl,
                thumbnailUrlLastFetched: main.thumbnailUrlLastFetched,
                meta: [
                  for (final meta in main.meta)
                    Fragment$MangaBaseDto$meta(
                      key: meta.key,
                      value: meta.value,
                    ),
                ],
              ),
      );
    }

    return {for (final row in rows) row.id: ?show(row)};
  }

  static int _number(ChapterDto chapter) =>
      // Without a number only itself is alike.
      chapter.chapterNumber >= 0 &&
          chapter.chapterNumber.isFinite &&
          !chapter.meta.any((meta) => meta.key == unnumberedChapterMetaKey)
      ? (chapter.chapterNumber * 100).round()
      : -chapter.id.abs() - 1;
}

/// Null without combined series: the list is as the collection has it.
final combinedUpdatesProvider = Provider.autoDispose<CombinedUpdates?>((ref) {
  final series = ref.watch(combinedSeriesProvider);
  if (series.isEmpty) return null;
  final mains = series.values
      .map((combined) => combined.group.main.mangaId)
      .sorted((a, b) => a - b)
      .join(',');
  return CombinedUpdates(
    series.values,
    ref.watch(librarySeriesProvider(mains)),
    foundWhenListed: ref.watch(localLibraryActiveProvider),
  );
});
