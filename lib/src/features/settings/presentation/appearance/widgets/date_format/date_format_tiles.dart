// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/date_format/app_date_format.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

/// Picks how dates read across the app. Each choice shows today's date in
/// it, so nobody has to decode a pattern.
class DateFormatTile extends ConsumerWidget {
  const DateFormatTile({super.key});

  static String _example(BuildContext context, String pattern) => AppDateFormat(
    pattern: pattern,
  ).format(DateTime.now(), context.currentLocale.toLanguageTag());

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final current = ref.read(appDatePatternProvider) ?? '';
    final chosen = await showAppBottomSheet<String>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: sheet.l10n.dateFormat),
          for (final pattern in kAppDatePatterns)
            ListTile(
              title: Text(_example(sheet, pattern)),
              subtitle: Text(
                pattern.isEmpty ? sheet.l10n.dateFormatDefault : pattern,
              ),
              trailing: pattern == current
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, pattern),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen != null) {
      ref.read(appDatePatternProvider.notifier).update(chosen);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pattern = ref.watch(appDatePatternProvider) ?? '';
    return ListTile(
      leading: settingsLeading(context, Icon(FluentIcons.calendar_24_regular)),
      title: Text(context.l10n.dateFormat),
      subtitle: Text(_example(context, pattern)),
      trailing: const RowChevron(),
      onTap: () => _choose(context, ref),
    );
  }
}

/// "Today" and "2 days ago" for recent dates, or always the date itself.
class RelativeTimestampsTile extends ConsumerWidget {
  const RelativeTimestampsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CompactSwitchListTile(
      secondary: settingsLeading(context, Icon(FluentIcons.history_24_regular)),
      controlAffinity: ListTileControlAffinity.trailing,
      title: Text(context.l10n.relativeTimestamps),
      subtitle: Text(context.l10n.relativeTimestampsSubtitle),
      value: ref.watch(appRelativeTimestampsProvider) ?? true,
      onChanged: (value) =>
          ref.read(appRelativeTimestampsProvider.notifier).update(value),
    );
  }
}
