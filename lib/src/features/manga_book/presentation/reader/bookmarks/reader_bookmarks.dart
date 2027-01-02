// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/router_config.dart';
import '../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../domain/chapter/chapter_bookmarks.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../manga_details/controller/scanlator_dedup.dart';
import '../controller/reader_controller.dart';
import '../widgets/chrome/reader_bookmark_button.dart';
import 'bookmarks_sheet.dart';
import 'reader_return.dart';

/// What the reader's bars do with the bookmarked pages of the open chapter.
class ReaderBookmarks {
  const ReaderBookmarks({
    required this.context,
    required this.ref,
    required this.chapter,
    required this.pages,
    required this.page,
    required this.transVertical,
    required this.onJump,
  });

  final BuildContext context;
  final WidgetRef ref;
  final ChapterDto chapter;
  final ReaderPagesShown pages;

  /// The page being read, counted from 0.
  final int page;
  final bool transVertical;

  /// Goes to a page of the open chapter.
  final ValueChanged<int> onJump;

  void _leaveFor(int chapterId, int page) => ref
      .read(readerReturnProvider.notifier)
      .jumped(
        (
          mangaId: chapter.mangaId,
          chapterId: chapter.id,
          number: chapter.chapterNumber,
          scanlatorGroup: scanlatorGroupOf(chapter),
          page: this.page,
        ),
        chapterId: chapterId,
        page: page,
      );

  void _openChapter(int mangaId, int chapterId, String group, int? page) =>
      ReaderRoute(
        mangaId: mangaId,
        chapterId: chapterId,
        readerScanlatorGroup: group,
        showReaderLayoutAnimation: true,
        transVertical: transVertical,
        openAt: page,
      ).pushReplacement(context);

  /// A mark on the page slider was tapped.
  void onMark(int page) {
    _leaveFor(chapter.id, page);
    onJump(page);
  }

  void onBack() {
    final place = readerWayBack(
      ref.read(readerReturnProvider),
      chapterId: chapter.id,
      page: page,
    );
    ref.read(readerReturnProvider.notifier).clear();
    if (place == null) return;
    if (place.chapterId == chapter.id) return onJump(place.page);
    _openChapter(
      place.mangaId,
      place.chapterId,
      place.scanlatorGroup,
      place.page,
    );
  }

  void onOpenList() => showBookmarksSheet(
    context,
    mangaId: chapter.mangaId,
    reading: chapter,
    onOpen: (target, page) {
      if (!context.mounted) return;
      if (target.id == chapter.id) {
        if (page != null) onMark(page);
        return;
      }
      _leaveFor(target.id, page ?? wholeChapter);
      _openChapter(target.mangaId, target.id, scanlatorGroupOf(target), page);
    },
  );
}

/// The bookmarked pages of [chapter], for the page slider.
List<int> watchBookmarkMarks(WidgetRef ref, ChapterDto chapter) =>
    (ref.watch(chapterProvider(chapterId: chapter.id)).value ?? chapter)
        .bookmarkedPages;

/// The button that leads back from a bookmark, while there is a way back.
AppleGlassToolbarAction? watchReaderWayBack(
  BuildContext context,
  WidgetRef ref, {
  required ChapterDto chapter,
  required int page,
  required VoidCallback onBack,
}) {
  final place = readerWayBack(
    ref.watch(readerReturnProvider),
    chapterId: chapter.id,
    page: page,
  );
  if (place == null) return null;
  final number = place.number;
  final title = place.chapterId == chapter.id || number < 0
      ? localText(
          context,
          'Back to page ${place.page + 1}',
          'Kembali ke halaman ${place.page + 1}',
        )
      : () {
          final shown = number == number.roundToDouble()
              ? '${number.toInt()}'
              : '$number';
          return localText(
            context,
            'Back to chapter $shown',
            'Kembali ke chapter $shown',
          );
        }();
  return wordedGlassAction(
    context,
    id: 'reader-way-back',
    title: title,
    label: title,
    symbol: 'arrow.uturn.backward',
    icon: FluentIcons.arrow_undo_24_regular,
    onPressed: onBack,
  );
}

/// Gives [builder] the bookmarked pages of [chapter] as they change. While
/// nobody sees the slider it asks for nothing: each chapter scrolled into
/// would be one more request to the server.
class ReaderBookmarkMarks extends ConsumerStatefulWidget {
  const ReaderBookmarkMarks({
    super.key,
    required this.chapter,
    required this.shown,
    required this.builder,
  });

  /// Null for a book, whose bookmarks are no pages.
  final ChapterDto? chapter;
  final bool shown;
  final Widget Function(List<int> marks) builder;

  @override
  ConsumerState<ReaderBookmarkMarks> createState() =>
      _ReaderBookmarkMarksState();
}

class _ReaderBookmarkMarksState extends ConsumerState<ReaderBookmarkMarks> {
  ({int chapterId, List<int> marks})? _last;

  @override
  Widget build(BuildContext context) {
    final chapter = widget.chapter;
    if (chapter == null) return widget.builder(const []);
    if (widget.shown) {
      _last = (chapterId: chapter.id, marks: watchBookmarkMarks(ref, chapter));
    } else if (_last?.chapterId != chapter.id) {
      _last = (chapterId: chapter.id, marks: chapter.bookmarkedPages);
    }
    return widget.builder(_last!.marks);
  }
}
