// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/panel/panel_sheet.dart';
import '../controller/series_chapters.dart';
import 'manga_chapter_display.dart';
import 'manga_chapter_filter.dart';
import 'manga_chapter_sort.dart';

/// Filter, Sort and Display of a title's chapters.
class MangaChapterOrganizer extends ConsumerWidget {
  const MangaChapterOrganizer({
    super.key,
    required this.mangaId,
    this.inSheet = false,
  });
  final int mangaId;
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tabs = PanelTabs(
      title: inSheet ? l10n.includeChapters : null,
      labels: [l10n.filter, l10n.sort, l10n.display],
      children: [
        // Scanlators belong to a source: the one shown, or the first.
        MangaChapterFilter(
          mangaId: ref.watch(pickedSourceProvider(mangaId))?.mangaId ?? mangaId,
        ),
        MangaChapterSort(mangaId: mangaId),
        const MangaChapterDisplay(),
      ],
    );
    return inSheet
        ? tabs
        : AppSheetSurface(
            rounded: false,
            showDragHandle: false,
            toBottomEdge: true,
            child: tabs,
          );
  }
}
