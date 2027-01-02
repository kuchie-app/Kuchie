// Copyright (c) 2027 Contributors to the Suwayomi project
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

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../../../../../widgets/panel/panel_theme.dart';
import '../../../../../widgets/server_image.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../domain/chapter/chapter_bookmarks.dart';
import '../../../domain/chapter/chapter_model.dart';
import '../../../widgets/chapter_actions/chapter_bulk_actions.dart';
import '../../manga_details/controller/series_chapters.dart';
import '../../manga_details/widgets/source_menu.dart';
import '../controller/recent_chapter_pages.dart';
import '../widgets/chrome/reader_bookmark_button.dart';
import 'bookmark_thumbnails.dart';

/// Every bookmark of a series, by chapter, and on top whether [reading], the
/// chapter being read, is bookmarked itself. [onOpen] gets the one picked; the
/// page is null for a chapter.
Future<void> showBookmarksSheet(
  BuildContext context, {
  required int mangaId,
  ChapterDto? reading,
  required void Function(ChapterDto chapter, int? page) onOpen,
}) => showAppBottomSheet<void>(
  context: context,
  toBottomEdge: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .66,
    minChildSize: .3,
    maxChildSize: .92,
    builder: (_, scroll) => BookmarksSheet(
      mangaId: mangaId,
      reading: reading,
      onOpen: onOpen,
      scroll: scroll,
    ),
  ),
);

/// A chapter with its bookmarked pages; [whole] when it is bookmarked itself.
typedef _Marked = ({ChapterDto chapter, bool whole, List<int> pages});

class BookmarksSheet extends ConsumerStatefulWidget {
  const BookmarksSheet({
    super.key,
    required this.mangaId,
    this.reading,
    required this.onOpen,
    this.scroll,
  });

  final int mangaId;
  final ChapterDto? reading;
  final void Function(ChapterDto chapter, int? page) onOpen;
  final ScrollController? scroll;

  @override
  ConsumerState<BookmarksSheet> createState() => _BookmarksSheetState();
}

class _BookmarksSheetState extends ConsumerState<BookmarksSheet> {
  static const _gap = 12.0;
  bool _editing = false;
  SeriesChapters? _series;
  List<_Marked> _marked = const [];

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(bookmarkThumbnailsProvider).open().then((_) {}, onError: (_) {}),
    );
  }

  /// The newest chapter first, as the series page lists them. In a combined
  /// series each source's chapter has its own.
  static List<_Marked> _markedOf(SeriesChapters series) {
    final seen = <int>{};
    final rows = [...?series.chapters.value]
      ..sort((a, b) => b.index.compareTo(a.index));
    return [
      for (final row in rows)
        for (final chapter in series.versions[row.id] ?? [row])
          if (chapter.user.isBookmarked && seen.add(chapter.id))
            (
              chapter: chapter,
              whole: chapter.isChapterBookmarked,
              pages: chapter.bookmarkedPages,
            ),
    ];
  }

  void _tap(ChapterDto chapter, int page) {
    if (_editing) {
      HapticFeedback.lightImpact().ignore();
      unawaited(changeChapterBookmarks(ref, chapter, remove: {page}));
      return;
    }
    Navigator.pop(context);
    widget.onOpen(chapter, page == wholeChapter ? null : page);
  }

  @override
  Widget build(BuildContext context) {
    final series = ref.watch(
      seriesChaptersProvider(
        chapterListOf(widget.mangaId, everyScanlator: true),
      ),
    );
    if (!identical(series, _series)) {
      _series = series;
      _marked = _markedOf(series);
    }
    final colors = context.theme.colorScheme;
    final editing = _editing && _marked.isNotEmpty;
    return Column(
      children: [
        AppSheetHeader(
          title: localText(context, 'Bookmarks', 'Penanda'),
          trailing: _marked.isEmpty
              ? null
              : TextButton(
                  onPressed: () => setState(() => _editing = !editing),
                  child: Text(
                    editing
                        ? localText(context, 'Done', 'Selesai')
                        : context.l10n.edit,
                  ),
                ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bottom = math.max(
                16.0,
                MediaQuery.viewPaddingOf(context).bottom,
              );
              final reading = switch (widget.reading) {
                final chapter? => _ReadingCard(chapter: chapter),
                null => null,
              };
              if (_marked.isEmpty) {
                return ListView(
                  controller: widget.scroll,
                  padding: EdgeInsets.fromLTRB(0, 4, 0, bottom),
                  children: [
                    ?reading,
                    const SizedBox(height: 20),
                    if (series.chapters.isLoading &&
                        series.chapters.value == null)
                      const Center(child: CircularProgressIndicator())
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          localText(
                            context,
                            'No bookmarks yet.',
                            'Belum ada penanda.',
                          ),
                          textAlign: TextAlign.center,
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                );
              }
              final columns = ((constraints.maxWidth - 32) / 130).floor().clamp(
                3,
                8,
              );
              // One row at a time is made: a series can have thousands.
              final rows = [
                for (final marked in _marked) ...[
                  (marked: marked, from: -1),
                  for (var i = 0; i < marked.pages.length; i += columns)
                    (marked: marked, from: i),
                ],
              ];
              final above = reading == null ? 0 : 1;
              return ListView.builder(
                controller: widget.scroll,
                padding: EdgeInsets.fromLTRB(0, 4, 0, bottom),
                itemCount: rows.length + above,
                itemBuilder: (context, index) {
                  if (index < above) return reading;
                  final (:marked, :from) = rows[index - above];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: from < 0
                        ? _heading(context, marked, editing)
                        : _tiles(context, marked, from, columns, editing),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _heading(BuildContext context, _Marked marked, bool editing) {
    final (:chapter, :whole, pages: _) = marked;
    final colors = context.theme.colorScheme;
    final source = chapterSourceLabel(context, ref, widget.mangaId, chapter);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          if (whole) ...[
            Icon(
              FluentIcons.bookmark_24_filled,
              size: 18,
              color: colors.primary,
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              [chapter.name, ?source].join(' • '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.titleSmall?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          if (whole && editing) const _RemoveMark(),
        ],
      ),
    );
    if (!whole) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Semantics(header: true, child: row),
      );
    }
    return MergeSemantics(
      child: Semantics(
        header: true,
        button: true,
        label: editing ? context.l10n.removeBookmark : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _tap(chapter, wholeChapter),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: row,
          ),
        ),
      ),
    );
  }

  Widget _tiles(
    BuildContext context,
    _Marked marked,
    int from,
    int columns,
    bool editing,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: _gap),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _gap,
      children: [
        for (var i = from; i < from + columns; i++)
          Expanded(
            child: i < marked.pages.length
                ? _BookmarkTile(
                    key: ValueKey((marked.chapter.id, marked.pages[i])),
                    chapter: marked.chapter,
                    page: marked.pages[i],
                    editing: editing,
                    onTap: () => _tap(marked.chapter, marked.pages[i]),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    ),
  );
}

/// Whether the chapter being read is bookmarked itself, its pages aside.
class _ReadingCard extends ConsumerWidget {
  const _ReadingCard({required this.chapter});

  final ChapterDto chapter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarked = watchChapterBookmarked(ref, chapter);
    return PanelCard(
      children: [
        PanelSwitchRow(
          icon: FluentIcons.bookmark_24_regular,
          title: bookmarkChapterText(context),
          subtitle: chapter.name,
          value: bookmarked,
          onChanged: (on) => bookmarkOpenChapter(ref, chapter, on),
        ),
      ],
    );
  }
}

/// What a tap takes off while editing.
class _RemoveMark extends StatelessWidget {
  const _RemoveMark();

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: PanelColors.of(context).surface,
        border: Border.all(color: colors.onSurface.withValues(alpha: .4)),
      ),
      child: Icon(
        FluentIcons.subtract_16_filled,
        size: 16,
        color: colors.onSurface,
      ),
    );
  }
}

class _BookmarkTile extends ConsumerWidget {
  const _BookmarkTile({
    super.key,
    required this.chapter,
    required this.page,
    required this.editing,
    required this.onTap,
  });

  final ChapterDto chapter;
  final int page;
  final bool editing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final label = localText(context, 'Page ${page + 1}', 'Halaman ${page + 1}');
    return Semantics(
      button: true,
      label: editing ? '${context.l10n.removeBookmark}, $label' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: BookmarkThumbnails.width / BookmarkThumbnails.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ColoredBox(
                      color: PanelColors.of(context).track,
                      child: _PagePicture(chapter: chapter, page: page),
                    ),
                  ),
                  if (editing)
                    const PositionedDirectional(
                      top: 6,
                      end: 6,
                      child: _RemoveMark(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture kept when the page was bookmarked here. For one bookmarked on
/// another device, the page itself if its chapter was opened lately.
class _PagePicture extends ConsumerWidget {
  const _PagePicture({required this.chapter, required this.page});

  final ChapterDto chapter;
  final int page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumbnails = ref.watch(bookmarkThumbnailsProvider);
    final name = BookmarkThumbnails.nameOf(ref, chapter.id, page);
    return ValueListenableBuilder(
      valueListenable: thumbnails.changed,
      builder: (context, _, _) {
        if (thumbnails.find(name) case final file?) {
          return Image.file(
            file,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            errorBuilder: (_, _, _) => const _NoPicture(),
          );
        }
        final image = ref
            .read(recentChapterPagesProvider)[chapter.id]
            ?.pages
            .elementAtOrNull(page);
        if (image == null) return const _NoPicture();
        return ServerImage(
          imageUrl: image,
          fit: BoxFit.cover,
          memCacheWidth: BookmarkThumbnails.width,
          showNoImage: false,
          imageBuilder: (context, provider) => Image(
            image: provider,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
        );
      },
    );
  }
}

class _NoPicture extends StatelessWidget {
  const _NoPicture();

  @override
  Widget build(BuildContext context) => Icon(
    FluentIcons.bookmark_24_regular,
    size: 28,
    color: context.theme.colorScheme.onSurfaceVariant,
  );
}
