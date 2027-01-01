// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../../../../../widgets/panel/panel_sheet.dart';
import '../controller/updates_filter_controller.dart';
import '../controller/updates_grouping_controller.dart';
import 'updates_filter_content.dart';

/// Filter and Display of Updates on a phone.
class UpdatesFilterSheet extends ConsumerWidget {
  const UpdatesFilterSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final filtering = ref.watch(updatesHasActiveFiltersProvider);
    final grouping =
        ref.watch(updatesGroupingModeProvider) ?? UpdatesGroupingMode.collapsed;
    return PanelTabs(
      title: l10n.updates,
      trailingOf: (tab) =>
          tab == 0 && filtering ? const UpdatesFilterResetButton() : null,
      labels: [l10n.filter, l10n.display],
      children: [
        PanelScroll(
          children: [
            PanelCard(
              children: [
                PanelFilterRow(
                  title: l10n.filterShortDownloaded,
                  provider: updatesFilterDownloadedProvider,
                  onChanged: ref
                      .read(updatesFilterDownloadedProvider.notifier)
                      .update,
                ),
                PanelFilterRow(
                  title: l10n.filterHeaderReadStatus,
                  provider: updatesFilterUnreadProvider,
                  onChanged: ref
                      .read(updatesFilterUnreadProvider.notifier)
                      .update,
                  yes: l10n.filterOptionUnread,
                  no: l10n.filterOptionRead,
                ),
                PanelFilterRow(
                  title: l10n.filterShortStarted,
                  provider: updatesFilterStartedProvider,
                  onChanged: ref
                      .read(updatesFilterStartedProvider.notifier)
                      .update,
                ),
                PanelFilterRow(
                  title: l10n.filterShortBookmarked,
                  provider: updatesFilterBookmarkedProvider,
                  onChanged: ref
                      .read(updatesFilterBookmarkedProvider.notifier)
                      .update,
                ),
              ],
            ),
          ],
        ),
        PanelScroll(
          children: [
            PanelHeading(l10n.updatesGroupingLabel),
            PanelCard(
              children: [
                for (final mode in const [
                  UpdatesGroupingMode.collapsed,
                  UpdatesGroupingMode.expanded,
                  UpdatesGroupingMode.disabled,
                ])
                  PanelCheckRow(
                    title: mode.toLocale(context),
                    chosen: mode == grouping,
                    onTap: () => ref
                        .read(updatesGroupingModeProvider.notifier)
                        .update(mode),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
