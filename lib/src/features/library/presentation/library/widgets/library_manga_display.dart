// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/manga_cover/grid/cover_grid_columns.dart';
import '../../../../../widgets/manga_cover/providers/manga_cover_providers.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../controller/library_controller.dart';
import 'display_mode_tiles.dart';
import 'library_manga_badges.dart';

class LibraryMangaDisplay extends ConsumerWidget {
  const LibraryMangaDisplay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode =
        ref.watch(libraryDisplayModeProvider) ??
        DBKeys.libraryDisplayMode.initial;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final columns = coverGridColumnsFor(context, ref, landscape: landscape);
    return PanelScroll(
      key: const PageStorageKey('library-display'),
      topPadding: 6,
      children: [
        PanelHeading(l10n.displayMode),
        PanelCard(
          children: [
            DisplayModeTiles(
              modes: DisplayMode.libraryDisplayList,
              labelOf: (mode) => mode.toLibraryLocale(context),
              value: mode,
              onChanged: ref.read(libraryDisplayModeProvider.notifier).update,
            ),
          ],
        ),
        PanelCard(
          children: [
            if (mode.isGrid) ...[
              PanelSliderRow(
                title: landscape
                    ? l10n.libraryColumnsLandscape
                    : l10n.libraryColumnsPortrait,
                value: columns.toDouble(),
                min: 1,
                max: kMaxCoverGridColumns.toDouble(),
                divisions: kMaxCoverGridColumns - 1,
                labelOf: (value) => '${value.round()}',
                onChanged: (value) => landscape
                    ? ref
                          .read(libraryLandscapeColumnsProvider.notifier)
                          .update(value.round())
                    : ref
                          .read(libraryPortraitColumnsProvider.notifier)
                          .update(value.round()),
              ),
              PanelSegmentRow<LibraryGridStyle>(
                title: l10n.gridStyle,
                options: [
                  for (final style in LibraryGridStyle.values)
                    (style, style.toLocale(context)),
                ],
                value:
                    ref.watch(libraryGridStyleKeyProvider) ??
                    LibraryGridStyle.uniform,
                onChanged: ref
                    .read(libraryGridStyleKeyProvider.notifier)
                    .update,
              ),
            ] else
              PanelSliderRow(
                title: l10n.listSize,
                value:
                    ref.watch(libraryListScaleProvider) ??
                    DBKeys.listScale.initial,
                min: 0.7,
                max: 1.6,
                divisions: 18,
                labelOf: (value) => '${(value * 100).round()}%',
                onChanged: (value) => ref
                    .read(libraryListScaleProvider.notifier)
                    .update(double.parse(value.toStringAsFixed(2))),
              ),
            // Uncapped titles require surface space; compact-grid titles would grow over the cover art.
            if (mode == DisplayMode.comfortableGrid ||
                mode == DisplayMode.list ||
                mode == DisplayMode.descriptiveList)
              PanelPreferenceSwitch(
                title: l10n.limitTitleLines,
                provider: limitTitleLinesProvider,
                onChanged: ref.read(limitTitleLinesProvider.notifier).update,
              ),
            PanelPreferenceSwitch(
              title: l10n.outlineOnCovers,
              provider: outlineOnCoversProvider,
              onChanged: ref.read(outlineOnCoversProvider.notifier).update,
            ),
          ],
        ),
        const LibraryMangaBadges(),
      ],
    );
  }
}
