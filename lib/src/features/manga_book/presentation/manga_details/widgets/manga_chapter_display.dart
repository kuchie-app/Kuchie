// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../controller/manga_details_controller.dart';

class MangaChapterDisplay extends ConsumerWidget {
  const MangaChapterDisplay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display =
        ref.watch(mangaChapterDisplayModeProvider) ??
        DBKeys.chapterDisplay.initial;
    return PanelScroll(
      children: [
        PanelCard(
          children: [
            for (final mode in ChapterDisplay.values)
              PanelCheckRow(
                title: mode.toLocale(context),
                chosen: mode == display,
                onTap: () => ref
                    .read(mangaChapterDisplayModeProvider.notifier)
                    .update(mode),
              ),
          ],
        ),
      ],
    );
  }
}
