// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../controller/category_library_options.dart';
import '../controller/library_controller.dart';

const List<MangaSort> librarySortDisplayOrder = [
  MangaSort.alphabetical,
  MangaSort.rating,
  MangaSort.totalChapters,
  MangaSort.lastRead,
  MangaSort.lastUpdate,
  MangaSort.unread,
  MangaSort.lastChapterDate,
  MangaSort.lastUpdated,
  MangaSort.dateAdded,
  MangaSort.trackerScore,
  MangaSort.random,
];

class LibraryMangaSortList extends ConsumerWidget {
  const LibraryMangaSortList({super.key, required this.hasTrackers});

  final bool hasTrackers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perCategory = ref.watch(useCategoryLibraryOptionsProvider);
    return PanelScroll(
      key: const PageStorageKey('library-sort'),
      children: [
        PanelCard(
          children: [
            for (final sort in librarySortDisplayOrder)
              if ((sort != MangaSort.trackerScore || hasTrackers) &&
                  (!perCategory || categorySortModes.containsKey(sort)))
                LibraryMangaSortTile(sortType: sort),
          ],
        ),
      ],
    );
  }
}

class LibraryMangaSortTile extends ConsumerWidget {
  const LibraryMangaSortTile({super.key, required this.sortType});

  final MangaSort sortType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(activeLibraryOptionsProvider);
    final notifier = ref.read(activeLibraryOptionsProvider.notifier);
    final ascending = options.ascending.ifNull(true);
    final chosen = sortType == options.sort;
    final random = sortType == MangaSort.random;
    return PanelCheckRow(
      title: sortType.toLocale(context),
      chosen: chosen,
      mark: random
          ? FluentIcons.arrow_shuffle_24_regular
          : ascending
          ? FluentIcons.arrow_up_20_regular
          : FluentIcons.arrow_down_20_regular,
      markLabel: random
          ? null
          : ascending
          ? context.l10n.opdsSortAscending
          : context.l10n.opdsSortDescending,
      onTap: () {
        if (!chosen) {
          notifier.sort(sortType);
        } else if (random) {
          // Selecting Random again re-rolls; its comparator ignores sort direction.
          final seed =
              ref.read(librarySortRandomSeedProvider) ??
              DBKeys.librarySortRandomSeed.initial;
          ref.read(librarySortRandomSeedProvider.notifier).update(seed + 1);
        } else {
          notifier.ascending(!ascending);
        }
      },
    );
  }
}
