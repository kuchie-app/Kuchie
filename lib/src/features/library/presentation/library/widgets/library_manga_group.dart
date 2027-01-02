// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../../../../tracking/data/tracker_repository.dart';
import '../../../domain/library_group.dart';
import '../controller/library_controller.dart';
import '../controller/library_grouping.dart';

class LibraryMangaGroup extends ConsumerWidget {
  const LibraryMangaGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref.watch(libraryGroupTypeProvider) ?? kDefaultLibraryGroupType;
    final style =
        ref.watch(libraryGroupStyleKeyProvider) ?? LibraryGroupStyle.tabs;
    final hasTrackers =
        ref.watch(loggedInTrackersProvider).value?.isNotEmpty ?? false;

    String label(int type) => switch (type) {
      LibraryGroup.byDefault => context.l10n.groupByDefault,
      LibraryGroup.byTag => context.l10n.groupByTag,
      LibraryGroup.bySource => context.l10n.groupBySource,
      LibraryGroup.byStatus => context.l10n.groupByStatus,
      LibraryGroup.byTrackStatus => context.l10n.groupByTrackStatus,
      LibraryGroup.byLanguage => context.l10n.groupByLanguage,
      _ => context.l10n.groupUngrouped,
    };

    return PanelScroll(
      key: const PageStorageKey('library-group'),
      children: [
        PanelCard(
          children: [
            for (final type in LibraryGroup.all)
              if (type != LibraryGroup.byTrackStatus || hasTrackers)
                PanelCheckRow(
                  title: label(type),
                  chosen: type == current,
                  onTap: () =>
                      ref.read(libraryGroupTypeProvider.notifier).update(type),
                ),
          ],
        ),
        if (LibraryGroup.isGrouped(current))
          PanelCard(
            children: [
              PanelSegmentRow<LibraryGroupStyle>(
                title: context.l10n.groupStyle,
                options: [
                  for (final option in LibraryGroupStyle.values)
                    (option, option.toLocale(context)),
                ],
                value: style,
                onChanged: ref
                    .read(libraryGroupStyleKeyProvider.notifier)
                    .update,
              ),
              if (style == LibraryGroupStyle.tabs)
                PanelPreferenceSwitch(
                  title: context.l10n.categoryTabs,
                  provider: categoryTabsProvider,
                  onChanged: ref.read(categoryTabsProvider.notifier).update,
                )
              else
                PanelPreferenceSwitch(
                  title: context.l10n.sectionHeadersShowAllCategories,
                  provider: sectionHeadersShowAllCategoriesProvider,
                  onChanged: ref
                      .read(sectionHeadersShowAllCategoriesProvider.notifier)
                      .update,
                ),
              if (current == LibraryGroup.byDefault) ...[
                PanelPreferenceSwitch(
                  title: context.l10n.showHiddenCategories,
                  provider: showHiddenCategoriesProvider,
                  onChanged: ref
                      .read(showHiddenCategoriesProvider.notifier)
                      .update,
                ),
                PanelPreferenceSwitch(
                  title: context.l10n.showEmptyCategoriesSearch,
                  provider: showEmptyCategoriesSearchProvider,
                  onChanged: ref
                      .read(showEmptyCategoriesSearchProvider.notifier)
                      .update,
                ),
              ],
              PanelPreferenceSwitch(
                title: context.l10n.categoryNumberOfItems,
                provider: categoryNumberOfItemsProvider,
                onChanged: ref
                    .read(categoryNumberOfItemsProvider.notifier)
                    .update,
                initial:
                    style == LibraryGroupStyle.tabs &&
                    supportsAppleGlass(context),
              ),
            ],
          ),
      ],
    );
  }
}
