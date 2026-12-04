// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../appearance/widgets/manga_thumbnail_backdrop/manga_thumbnail_backdrop_tile.dart';
import '../../../appearance/widgets/show_recommendations/show_recommendations_tile.dart';

/// How a series' page looks, in Library settings of both modes.
class SeriesPageSettings extends ConsumerWidget {
  const SeriesPageSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showRecommendations = ref.watch(showRecommendationsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupHeading(label: context.l10n.seriesPage),
        SettingsGroupCard(
          children: [
            const SettingsHighlightTarget(
              id: 'mangaThumbnailBackdrop',
              child: MangaThumbnailBackdropTile(),
            ),
            const SettingsHighlightTarget(
              id: 'showRecommendations',
              child: ShowRecommendationsTile(),
            ),
            if (showRecommendations.ifNull(true))
              const SettingsHighlightTarget(
                id: 'recommendsInOverflow',
                child: RecommendsInOverflowTile(),
              ),
            if (showRecommendations.ifNull(true))
              const SettingsHighlightTarget(
                id: 'recommendationSources',
                child: RecommendationSourceTiles(),
              ),
          ],
        ),
      ],
    );
  }
}
