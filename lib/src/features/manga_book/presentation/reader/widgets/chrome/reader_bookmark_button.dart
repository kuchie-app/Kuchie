// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../library/presentation/library/controller/source_groups.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../domain/chapter/chapter_bookmarks.dart';
import '../../../../domain/chapter/chapter_model.dart';
import '../../../../widgets/chapter_actions/chapter_bulk_actions.dart';
import '../../../manga_details/controller/series_chapters.dart';
import '../../bookmarks/bookmark_thumbnails.dart';
import '../../controller/reader_controller.dart';

class ReaderBookmarkButton extends ConsumerWidget {
  const ReaderBookmarkButton({
    super.key,
    required this.chapter,
    required this.pages,
    required this.onOpenList,
    this.dark,
  });

  final ChapterDto chapter;
  final ReaderPagesShown pages;
  final VoidCallback onOpenList;
  final bool? dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppleGlassToolbar(
    dark: dark,
    actions: [
      watchReaderBookmarkAction(
        context,
        ref,
        chapter: chapter,
        pages: pages,
        onOpenList: onOpenList,
      ),
    ],
  );
}

/// The pages on screen, two in double-page view, and all of the chapter's as
/// they are loaded.
typedef ReaderPagesShown = ({List<int> shown, List<String> all});

/// The bookmark toggle of the page on screen, for a toolbar that holds other
/// buttons too. Held down it opens every bookmark of the series.
AppleGlassToolbarAction watchReaderBookmarkAction(
  BuildContext context,
  WidgetRef ref, {
  required ChapterDto chapter,
  required ReaderPagesShown pages,
  required VoidCallback onOpenList,
}) {
  final bookmarks =
      (ref.watch(chapterProvider(chapterId: chapter.id)).value ?? chapter)
          .bookmarks;
  final marked = pages.shown.any(bookmarks.contains);
  return AppleGlassToolbarAction(
    id: 'reader-bookmark',
    pops: true,
    symbol: marked ? 'bookmark.fill' : 'bookmark',
    label: marked ? context.l10n.removeBookmark : context.l10n.bookmark,
    fallbackIcon: marked
        ? FluentIcons.bookmark_24_filled
        : FluentIcons.bookmark_24_regular,
    onPressed: pages.shown.isEmpty
        ? null
        : () => _toggle(ref, chapter: chapter, pages: pages),
    hold: (
      label: localText(context, 'Bookmarks', 'Penanda'),
      onHold: () {
        HapticFeedback.mediumImpact().ignore();
        onOpenList();
      },
    ),
  );
}

Future<void> _toggle(
  WidgetRef ref, {
  required ChapterDto chapter,
  required ReaderPagesShown pages,
}) async {
  HapticFeedback.lightImpact().ignore();
  final now =
      ref.read(chapterProvider(chapterId: chapter.id)).value ?? chapter;
  final marked = pages.shown.where(now.bookmarks.contains).toSet();
  if (marked.isNotEmpty) {
    await changeChapterBookmarks(ref, now, remove: marked);
    return;
  }
  final page = pages.shown.reduce(math.min);
  if (pages.all.elementAtOrNull(page) case final image?) {
    unawaited(ref.read(bookmarkThumbnailsProvider).keep(ref, now, page, image));
  }
  await changeChapterBookmarks(ref, now, add: {page});
}

String bookmarkChapterText(BuildContext context) =>
    localText(context, 'Bookmark this chapter', 'Tandai chapter ini');

/// Whether [chapter] is bookmarked itself. In a combined series another
/// source's version counts too, as it does in the chapter list.
bool watchChapterBookmarked(WidgetRef ref, ChapterDto chapter) {
  final open =
      ref.watch(chapterProvider(chapterId: chapter.id)).value ?? chapter;
  if (ref.watch(sourceGroupProvider(chapter.mangaId)) == null) {
    return open.isChapterBookmarked;
  }
  final elsewhere = ref.watch(
    seriesChaptersProvider(
      chapterListOf(chapter.mangaId, everyScanlator: true),
    ).select(
      (series) =>
          series.versions[chapter.id]?.any(
            (version) =>
                version.id != chapter.id && version.isChapterBookmarked,
          ) ??
          false,
    ),
  );
  return open.isChapterBookmarked || elsewhere;
}

/// Bookmarks the chapter being read, or takes its own bookmark off; its
/// bookmarked pages stay.
Future<void> bookmarkOpenChapter(WidgetRef ref, ChapterDto chapter, bool on) {
  HapticFeedback.lightImpact().ignore();
  final now =
      ref.read(chapterProvider(chapterId: chapter.id)).value ?? chapter;
  return setChaptersBookmark(
    ref: ref,
    chapters: [now],
    isBookmarked: on,
    refresh: (_) async {},
  );
}

/// The bookmark toggle of the chapter itself, for the toolbar.
AppleGlassToolbarAction watchChapterBookmarkAction(
  BuildContext context,
  WidgetRef ref, {
  required ChapterDto chapter,
}) {
  final marked = watchChapterBookmarked(ref, chapter);
  return AppleGlassToolbarAction(
    id: 'reader-bookmark-chapter',
    pops: true,
    symbol: marked ? 'bookmark.square.fill' : 'bookmark.square',
    // Beside the page's button, so it says what it is about.
    label: marked
        ? '${context.l10n.removeBookmark}, ${chapter.name}'
        : bookmarkChapterText(context),
    fallbackIcon: marked
        ? Icons.collections_bookmark_rounded
        : Icons.collections_bookmark_outlined,
    onPressed: () => bookmarkOpenChapter(ref, chapter, !marked),
  );
}
