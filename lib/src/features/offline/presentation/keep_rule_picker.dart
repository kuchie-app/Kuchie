// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../graphql/__generated__/schema.graphql.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/panel/panel_rows.dart';
import '../../../widgets/panel/panel_sheet.dart';
import '../../account/data/account_providers.dart';
import '../data/offline_database.dart';

const kOfflineBufferSizes = [5, 10, 25];

/// Dismissing the sheet returns null. Stopping or deleting remains available
/// when the account can't start new downloads.
Future<({OfflineKeepRule rule, int count, bool remove})?> pickOfflineKeepRule(
  BuildContext context,
) {
  return showAppBottomSheet<({OfflineKeepRule rule, int count, bool remove})>(
    context: context,
    toBottomEdge: true,
    builder: (context) => OfflineKeepRuleSheet(
      defaultCount: 3,
      onSelected: (context, rule, count) =>
          Navigator.pop(context, (rule: rule, count: count, remove: false)),
      actions: [
        PanelRow(
          icon: FluentIcons.bookmark_off_24_regular,
          title: context.l10n.manageDownloadsStopKeep,
          onTap: () => Navigator.pop(context, (
            rule: OfflineKeepRule.off,
            count: 0,
            remove: false,
          )),
        ),
        PanelRow(
          icon: FluentIcons.delete_24_regular,
          title: context.l10n.manageDownloadsStopDelete,
          destructive: true,
          onTap: () => Navigator.pop(context, (
            rule: OfflineKeepRule.off,
            count: 0,
            remove: true,
          )),
        ),
      ],
    ),
  );
}

class OfflineKeepRuleSheet extends ConsumerWidget {
  const OfflineKeepRuleSheet({
    super.key,
    required this.defaultCount,
    required this.onSelected,
    this.current,
    this.actions = const [],
  });

  final int defaultCount;
  final void Function(BuildContext, OfflineKeepRule, int) onSelected;
  final ({OfflineKeepRule rule, int count})? current;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canDownload = ref
        .watch(settledAccountAccessProvider)
        .allows(Enum$UserPermission.DOWNLOAD_CHAPTERS);
    final l10n = context.l10n;
    Widget option(
      OfflineKeepRule rule,
      int count,
      String title,
      IconData icon,
    ) {
      final selected =
          current?.rule == rule &&
          (rule != OfflineKeepRule.nUnread || current?.count == count);
      return PanelCheckRow(
        icon: icon,
        title: title,
        chosen: selected,
        onTap: canDownload ? () => onSelected(context, rule, count) : null,
      );
    }

    return PanelSheet(
      title: l10n.offlineSheetTitle,
      note: l10n.offlineSheetSubtitle,
      children: [
        if (!canDownload) PanelNote(l10n.accountPermissionDenied, error: true),
        PanelCard(
          children: [
            for (final n in kOfflineBufferSizes)
              option(
                OfflineKeepRule.nUnread,
                n,
                l10n.keepOfflineNextUnread(n),
                FluentIcons.bookmark_add_24_regular,
              ),
            option(
              OfflineKeepRule.allUnread,
              defaultCount,
              l10n.keepOfflineAllUnread,
              FluentIcons.book_open_24_regular,
            ),
            option(
              OfflineKeepRule.all,
              defaultCount,
              l10n.keepOfflineAll,
              FluentIcons.library_24_regular,
            ),
          ],
        ),
        PanelCard(children: actions),
      ],
    );
  }
}
