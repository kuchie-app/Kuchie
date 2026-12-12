// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../library/presentation/library/controller/source_groups.dart';
import '../../../../offline/data/server_reachability.dart';
import '../../../../settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/chapter/merged_chapters.dart';
import '../../../domain/manga/source_group.dart';
import 'manga_details_controller.dart';
import 'scanlator_dedup.dart';

/// Which source's chapters a combined series shows on this device; null is
/// all of them as one list. By group.
class SourceView extends Notifier<int?> {
  SourceView(this.group);

  final String group;

  String get _key => 'kuchie.sourceView.$group';

  @override
  int? build() => ref.watch(sharedPreferencesProvider).getInt(_key);

  void show(int? mangaId) {
    final preferences = ref.read(sharedPreferencesProvider);
    mangaId == null
        ? preferences.remove(_key)
        : preferences.setInt(_key, mangaId);
    state = mangaId;
  }
}

final sourceViewProvider = NotifierProvider.autoDispose
    .family<SourceView, int?, String>(SourceView.new);

/// The source a combined series shows on its own; null for all of them.
final pickedSourceProvider = Provider.autoDispose.family<SourceMember?, int>((
  ref,
  mangaId,
) {
  final group = ref.watch(sourceGroupProvider(mangaId));
  return group?.member(ref.watch(sourceViewProvider(group.id)) ?? -1);
});

/// The series whose page, details and settings stand for [mangaId]: the first
/// source of a combined series, else the series itself.
final seriesPageIdProvider = Provider.autoDispose.family<int, int>(
  (ref, mangaId) =>
      ref.watch(sourceGroupProvider(mangaId))?.main.mangaId ?? mangaId,
);

/// What a chapter list is asked for: the series page's own, or the reader's,
/// which has a chapter open and follows one scanlator.
typedef ChapterListRequest = ({
  int mangaId,
  int? keepChapterId,
  String? readerScanlatorGroup,

  /// Every scanlator's chapters, whatever the reader prefers.
  bool everyScanlator,
});

ChapterListRequest chapterListOf(
  int mangaId, {
  int? keepChapterId,
  String? readerScanlatorGroup,
  bool everyScanlator = false,
}) => (
  mangaId: mangaId,
  keepChapterId: keepChapterId,
  readerScanlatorGroup: readerScanlatorGroup,
  everyScanlator: everyScanlator,
);

/// The chapters a series shows, in reading order by [ChapterDto.index].
class SeriesChapters {
  const SeriesChapters(
    this.chapters, {
    this.mixed = const [],
    this.versions = const {},
  });

  final AsyncValue<List<ChapterDto>?> chapters;

  /// The series whose chapters are mixed here; empty for one source's list.
  final List<int> mixed;

  /// Every source's own row of a chapter, by the number of any of them.
  final Map<int, List<ChapterDto>> versions;
}

/// One source's chapters by its scanlator preference.
final _sourceChaptersProvider = Provider.autoDispose
    .family<AsyncValue<List<ChapterDto>?>, ChapterListRequest>((ref, request) {
      final mangaId = request.mangaId;
      final chapters = ref.watch(mangaChapterListProvider(mangaId: mangaId));
      if (request.everyScanlator) return chapters;
      final preferred = ref.watch(
        mangaPreferredScanlatorsProvider(mangaId: mangaId),
      );
      final scanlator = request.readerScanlatorGroup;
      if (scanlator != null &&
          ref.watch(skipDuplicateChaptersProvider).ifNull(true)) {
        final offline =
            ref.watch(viewOfflineNowProvider) ||
            ref.watch(serverUnreachableProvider);
        return chapters.copyWithData(
          (data) => applyReaderSessionScanlator(
            data ?? const [],
            scanlatorGroup: scanlator,
            preferred: preferred,
            offline: offline,
            keepChapterId: request.keepChapterId,
          ),
        );
      }
      if (preferred.isEmpty ||
          ref.watch(mangaShowAllScanlatorVersionsProvider(mangaId: mangaId))) {
        return chapters;
      }
      return chapters.copyWithData(
        (data) => data == null
            ? null
            : filterPreferredScanlators(
                data,
                preferred,
                keepChapterId: request.keepChapterId,
              ),
      );
    });

/// The chapters every screen lists for a series: its own, or for a combined
/// one the sources' chapters as one list, or those of the source picked.
final seriesChaptersProvider = Provider.autoDispose
    .family<SeriesChapters, ChapterListRequest>((ref, request) {
      final group = ref.watch(sourceGroupProvider(request.mangaId));
      AsyncValue<List<ChapterDto>?> own(int mangaId) => ref.watch(
        _sourceChaptersProvider(
          chapterListOf(
            mangaId,
            keepChapterId: request.keepChapterId,
            readerScanlatorGroup: request.readerScanlatorGroup,
            everyScanlator: request.everyScanlator,
          ),
        ),
      );
      if (group == null) return SeriesChapters(own(request.mangaId));

      // The source whose chapter is open, which has to stay in the list.
      final open = request.keepChapterId == null ? null : request.mangaId;
      final picked = ref.watch(pickedSourceProvider(request.mangaId))?.mangaId;
      if (picked != null && (open == null || open == picked)) {
        return SeriesChapters(own(picked));
      }

      final lists = {for (final id in group.mangaIds) id: own(id)};
      final waiting = [
        for (final MapEntry(key: id, value: list) in lists.entries)
          if (list.value == null) id,
      ];
      // What is known of a source still to answer, so the list doesn't grow
      // source by source.
      final known = waiting.isEmpty
          ? null
          : ref.watch(combinedChaptersProvider).value;
      final chapters = {
        for (final MapEntry(key: id, value: list) in lists.entries)
          id: list.value ?? known?[id] ?? const <ChapterDto>[],
      };
      final mixed = sourcesInAll(group, chapters);
      if (mixed.isEmpty) return SeriesChapters(lists.values.first);
      if (open != null && !mixed.contains(open)) {
        return SeriesChapters(lists[open]!);
      }
      final merged = mergeChapters([
        for (final id in mixed) (mangaId: id, chapters: chapters[id]!),
      ], keepChapterId: request.keepChapterId);
      return SeriesChapters(
        AsyncData(merged.chapters),
        mixed: mixed,
        versions: merged.versions,
      );
    });

/// What to say in a list of one source: which of its chapters were read in
/// another one, and after which number that other reading stopped.
class ReadElsewhere {
  const ReadElsewhere({this.sources = const {}, this.upTo});

  /// The other source's name, by chapter.
  final Map<int, String> sources;
  final double? upTo;
}

final readElsewhereProvider = Provider.autoDispose.family<ReadElsewhere, int>((
  ref,
  mangaId,
) {
  final group = ref.watch(sourceGroupProvider(mangaId));
  if (group == null) return const ReadElsewhere();
  final picked = ref.watch(pickedSourceProvider(mangaId));
  if (picked == null) return const ReadElsewhere();
  final known = ref.watch(combinedChaptersProvider).value ?? const {};
  List<ChapterDto> own(int mangaId) =>
      ref.watch(mangaChapterListProvider(mangaId: mangaId)).value ??
      known[mangaId] ??
      const [];
  final chapters = own(picked.mangaId);
  final sources = <int, String>{};
  double? upTo;
  for (final member in group.members) {
    if (member == picked) continue;
    final theirs = own(member.mangaId);
    if (!chapterNumbersMatch(chapters, theirs)) continue;
    final read = readNumbers(theirs);
    if (read.furthest case final furthest?
        when upTo == null || furthest > upTo) {
      upTo = furthest;
    }
    for (final chapter in chapters) {
      if (!chapter.user.isRead && read.contains(chapter)) {
        sources.putIfAbsent(chapter.id, () => member.sourceName);
      }
    }
  }
  return ReadElsewhere(sources: sources, upTo: upTo);
});

/// The latest check for new chapters of the sources a series shows. Sources
/// often bring the same chapter, so what counts as new in a combined series
/// is what its own list gained.
class SeriesChapterCheck extends Notifier<ChapterCheck?> {
  SeriesChapterCheck(this.mangaId);

  final int mangaId;

  bool _checking = false;

  /// How many chapters the list had when the check began.
  int? _before;

  @override
  ChapterCheck? build() {
    final group = ref.watch(sourceGroupProvider(mangaId));
    final picked = ref.watch(pickedSourceProvider(mangaId))?.mangaId;
    ChapterCheck? own(int id) =>
        ref.watch(mangaChapterCheckProvider(mangaId: id));
    if (group == null || picked != null) return own(picked ?? mangaId);

    final checks = [for (final id in group.mangaIds) ?own(id)];
    bool any(ChapterCheckState state) =>
        checks.any((check) => check.state == state);
    final listed = ref.watch(
      seriesChaptersProvider(
        chapterListOf(mangaId),
      ).select((series) => series.chapters.value?.length ?? 0),
    );
    if (any(ChapterCheckState.checking)) {
      if (!_checking) _before = listed;
      _checking = true;
      return (state: ChapterCheckState.checking, count: 0);
    }
    _checking = false;
    if (checks.isEmpty) return null;
    // At most what the sources brought: the list also grows as they load.
    final brought = checks.map((check) => check.count).sum;
    final added = min(brought, listed - (_before ?? 0));
    if (added > 0) {
      return (state: ChapterCheckState.newChapters, count: added);
    }
    return any(ChapterCheckState.failed)
        ? (state: ChapterCheckState.failed, count: 0)
        : (state: ChapterCheckState.upToDate, count: 0);
  }
}

final seriesChapterCheckProvider = NotifierProvider.autoDispose
    .family<SeriesChapterCheck, ChapterCheck?, int>(SeriesChapterCheck.new);

/// [chapter] as its own source has it: a row of a combined list also shows
/// what was read in the other sources.
ChapterDto ownChapterRow(WidgetRef ref, ChapterDto chapter) => !chapter.isMerged
    ? chapter
    : ref
              .read(mangaChapterListProvider(mangaId: chapter.mangaId))
              .value
              ?.firstWhereOrNull((row) => row.id == chapter.id) ??
          chapter;

/// Every source's version of [chapters] that the list they are in mixes, for
/// what has to change in all of them: one read anywhere shows as read.
List<ChapterDto> chapterVersions(WidgetRef ref, List<ChapterDto> chapters) {
  final byManga = <int, SeriesChapters>{};
  final all = <int, ChapterDto>{};
  for (final chapter in chapters) {
    final series = byManga[chapter.mangaId] ??=
        ref.read(sourceGroupProvider(chapter.mangaId)) == null
        ? const SeriesChapters(AsyncData(null))
        : ref.read(
            seriesChaptersProvider(
              chapterListOf(chapter.mangaId, everyScanlator: true),
            ),
          );
    for (final version in series.versions[chapter.id] ?? [chapter]) {
      all.putIfAbsent(version.id, () => version);
    }
  }
  return all.values.toList();
}
