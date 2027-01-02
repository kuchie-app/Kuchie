// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../controller/manga_details_controller.dart';
import '../controller/scanlator_dedup.dart';
import 'scanlator_preference_dialog.dart';

class MangaChapterFilter extends ConsumerWidget {
  const MangaChapterFilter({super.key, required this.mangaId});

  final int mangaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scanlatorList = ref.watch(
      mangaScanlatorListProvider(mangaId: mangaId),
    );
    final preferred = ref.watch(
      mangaPreferredScanlatorsProvider(mangaId: mangaId),
    );
    final showAll = ref.watch(
      mangaShowAllScanlatorVersionsProvider(mangaId: mangaId),
    );
    return PanelScroll(
      children: [
        PanelCard(
          children: [
            PanelFilterRow(
              title: context.l10n.filterHeaderReadStatus,
              provider: mangaChapterFilterUnreadProvider,
              onChanged: ref
                  .read(mangaChapterFilterUnreadProvider.notifier)
                  .update,
              yes: context.l10n.filterOptionUnread,
              no: context.l10n.filterOptionRead,
            ),
            PanelFilterRow(
              title: context.l10n.filterShortBookmarked,
              provider: mangaChapterFilterBookmarkedProvider,
              onChanged: ref
                  .read(mangaChapterFilterBookmarkedProvider.notifier)
                  .update,
            ),
            PanelFilterRow(
              title: context.l10n.filterShortDownloaded,
              provider: mangaChapterFilterDownloadedProvider,
              onChanged: ref
                  .read(mangaChapterFilterDownloadedProvider.notifier)
                  .update,
            ),
          ],
        ),
        // Unknown-inclusive: a series with one named group plus blanks still
        // needs the section, since Unknown must be rankable too.
        if (scanlatorList.length > 1) ...[
          PanelHeading(context.l10n.scanlators),
          PanelCard(
            children: [
              PanelRow(
                title: context.l10n.preferredScanlationGroups,
                value: preferred.isEmpty
                    ? context.l10n.noGroupPreference
                    : preferred
                          .map(
                            (g) => g == kUnknownScanlatorGroup
                                ? context.l10n.unknownScanlator
                                : g,
                          )
                          .join(', '),
                active: preferred.isNotEmpty,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => ScanlatorPreferenceDialog(mangaId: mangaId),
                  animationStyle: context.motionStyle,
                ),
              ),
              PanelSwitchRow(
                title: context.l10n.showAllChapterVersions,
                value: showAll,
                onChanged: preferred.isEmpty
                    ? null
                    : ref
                          .read(
                            mangaShowAllScanlatorVersionsProvider(
                              mangaId: mangaId,
                            ).notifier,
                          )
                          .update,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
