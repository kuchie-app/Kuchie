// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import 'manga_chapter_sort_tile.dart';

class MangaChapterSort extends StatelessWidget {
  const MangaChapterSort({super.key, required this.mangaId});

  final int mangaId;

  @override
  Widget build(BuildContext context) => PanelScroll(
    children: [
      PanelCard(
        children: [
          for (final sort in ChapterSort.values)
            MangaChapterSortTile(mangaId: mangaId, sortType: sort),
        ],
      ),
    ],
  );
}
