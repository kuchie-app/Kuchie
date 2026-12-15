// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../../widgets/custom_circular_progress_indicator.dart';
import '../../../../../domain/chapter/chapter_model.dart';
import '../../../../../domain/chapter/merged_chapters.dart';
import '../../../../../domain/chapter_page/chapter_page_model.dart';
import '../../reader_chapter_gap_warning.dart';

/// The quiet marker between two chapters in the reader: "Finished:" with the
/// chapter just read and "Current:" with the one that follows, so chapters
/// run on like one long strip. At the very end it says so in [note].
class InfinityContinuousChapterSeparator extends StatelessWidget {
  const InfinityContinuousChapterSeparator({
    super.key,
    required this.chapterName,
    required this.isChapterStart,
    this.nextChapterName,
    this.chapterGroup,
    this.nextChapterGroup,
    this.alwaysShow = true,
    this.gapCount = 0,
    this.note,
    this.loadingNext = false,
    this.padded = true,
  });

  /// The chapter that just ended, or with [isChapterStart] the one beginning.
  final String chapterName;
  final bool isChapterStart;

  /// The chapter after [chapterName], once it is known.
  final String? nextChapterName;

  /// The scanlator groups of [chapterName] and [nextChapterName]. They show
  /// only when they differ, so two releases of one chapter can be told apart.
  final String? chapterGroup;
  final String? nextChapterGroup;
  final int gapCount;
  final String? note;

  /// The next chapter is on its way: a spinner says so instead of a blank
  /// space the pages suddenly fill.
  final bool loadingNext;

  /// False drops the space above and below, for [ReaderChapterStartLabel].
  final bool padded;

  /// "Always show chapter transition": off collapses this to a slim label so
  /// chapters run together with less interruption.
  final bool alwaysShow;

  @override
  Widget build(BuildContext context) {
    final readerBackground =
        Scaffold.maybeOf(context)?.widget.backgroundColor ??
        context.theme.scaffoldBackgroundColor;
    final foreground = readerCanvasForeground(readerBackground);
    final secondary = foreground.withValues(alpha: 0.6);
    final current = isChapterStart ? chapterName : nextChapterName;
    String? group(String? name) =>
        name == null || name.trim().isEmpty ? null : name.trim();
    final showGroups =
        !isChapterStart &&
        current != null &&
        group(chapterGroup) != group(nextChapterGroup);
    final finishedGroup = showGroups ? group(chapterGroup) : null;
    final currentGroup = showGroups ? group(nextChapterGroup) : null;
    final loading = loadingNext
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MiniCircularProgressIndicator(size: 16, color: secondary),
              const Gap(8),
              Flexible(
                child: Text(
                  context.l10n.loadingNextChapter,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: secondary,
                  ),
                ),
              ),
            ],
          )
        : null;
    if (!alwaysShow && gapCount == 0 && note == null) {
      if (loading != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Center(heightFactor: 1, child: loading),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          [current ?? chapterName, ?currentGroup].join(' · '),
          textAlign: TextAlign.center,
          style: context.textTheme.bodySmall?.copyWith(color: secondary),
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    final labelStyle = context.textTheme.labelMedium?.copyWith(
      color: secondary,
    );
    final nameStyle = context.textTheme.titleSmall?.copyWith(
      color: foreground,
      fontWeight: FontWeight.w600,
    );
    Widget line(String label, String name, String? group) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, textAlign: TextAlign.center, style: labelStyle),
        const Gap(2),
        Text(name, textAlign: TextAlign.center, style: nameStyle),
        if (group != null)
          Text(group, textAlign: TextAlign.center, style: labelStyle),
      ],
    );
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 352),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 24,
            vertical: padded ? 20 : 0,
          ),
          child: MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isChapterStart)
                  line(
                    context.l10n.readerChapterFinished,
                    chapterName,
                    finishedGroup,
                  ),
                if (current case final current?) ...[
                  if (!isChapterStart) const Gap(12),
                  line(
                    context.l10n.readerChapterCurrent,
                    current,
                    currentGroup,
                  ),
                ],
                if (loading != null) ...[const Gap(16), loading],
                if (note case final note?) ...[
                  const Gap(12),
                  Text(
                    note,
                    textAlign: TextAlign.center,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: foreground,
                    ),
                  ),
                ],
                if (gapCount > 0) ...[
                  const Gap(16),
                  DefaultTextStyle.merge(
                    style: TextStyle(color: foreground),
                    child: ReaderChapterGapWarning(count: gapCount),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static ({
    String chapterName,
    String? nextChapterName,
    String? chapterGroup,
    String? nextChapterGroup,
    bool isChapterStart,
    int gapCount,
  })?
  getSeparatorInfo(
    int index,
    List<({ChapterPagesDto pages, ChapterDto chapter, int chapterId})>
    loadedChapters,
  ) {
    int currentIndex = 0;
    for (int i = 0; i < loadedChapters.length; i++) {
      final chapterData = loadedChapters[i];

      if (index == currentIndex + chapterData.pages.pages.length - 1 &&
          i < loadedChapters.length - 1) {
        return (
          chapterName: chapterData.chapter.name,
          nextChapterName: loadedChapters[i + 1].chapter.name,
          chapterGroup: chapterData.chapter.scanlator,
          nextChapterGroup: loadedChapters[i + 1].chapter.scanlator,
          isChapterStart: false,
          gapCount: chaptersBetween(
            chapterData.chapter,
            loadedChapters[i + 1].chapter,
          ),
        );
      }

      currentIndex += chapterData.pages.pages.length;
    }
    return null;
  }
}

/// "Current:" and the chapter's name where a chapter starts, centred on the
/// top bar's row (the safe area's top + 4, 48 high, like the chapter button),
/// so it lines up with that button and the button covers it whole. The
/// loading screen and the first page use it alike, so it never moves when
/// the pages come in.
class ReaderChapterStartLabel extends StatelessWidget {
  const ReaderChapterStartLabel({
    super.key,
    required this.chapterName,
    this.loadingPrevious = false,
  });

  final String chapterName;

  /// The chapter before is loading after a pull past the top: a spinner
  /// takes the name's place in the row, so nothing below it moves.
  final bool loadingPrevious;

  /// The top bar's chapter button row.
  static const rowTop = 4.0;
  static const rowHeight = 48.0;

  /// From the row's bottom to where the first page starts: under the top
  /// bar's link line (one line of its label style, right under the row), so the
  /// link sits on the black and not over the page.
  static double pageGap(BuildContext context) {
    final style = context.textTheme.labelSmall;
    final line =
        MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 11) *
        (style?.height ?? 1.45);
    return line + 6;
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      top: MediaQuery.viewPaddingOf(context).top + rowTop,
    ),
    // Its own height, at least the row's, wherever it sits.
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: rowHeight),
      child: Align(
        heightFactor: 1,
        child: loadingPrevious
            ? const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : InfinityContinuousChapterSeparator(
                chapterName: chapterName,
                isChapterStart: true,
                padded: false,
              ),
      ),
    ),
  );
}
