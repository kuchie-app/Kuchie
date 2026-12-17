// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/app_utils.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/webui_meta/webui_meta_codec.dart';
import '../../../../../utils/webui_meta/webui_settings.dart';
import '../../../../../widgets/input_popup/domain/settings_prop_type.dart';
import '../../../../../widgets/input_popup/settings_prop_tile.dart';
import '../../../search/settings_search_registry.dart';
import '../../../widgets/settings_group_card/settings_group_card.dart';

/// Download ahead while reading, the same rows in Local and Server mode.
class DownloadAheadSettings extends ConsumerWidget {
  const DownloadAheadSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final limit = ref.watch(downloadAheadLimitProvider);
    final canWrite = ref.watch(webUiSettingsProvider).hasValue;
    Future<void> write(int value) async {
      await AppUtils.guard(
        () => ref
            .read(webUiSettingsProvider.notifier)
            .write('downloadAheadLimit', encodeWebUiInt(value)),
        ref.read(toastProvider),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupHeading(label: context.l10n.downloadAhead),
        SettingsGroupCard(
          children: [
            SettingsHighlightTarget(
              id: 'autoDownloadWhileReading',
              child: SettingsPropTile(
                title: context.l10n.autoDownloadWhileReading,
                type: SettingsPropType.switchTile(
                  value: limit != 0,
                  onChanged: canWrite ? (on) => write(on ? 2 : 0) : null,
                ),
              ),
            ),
            SettingsHighlightTarget(
              id: 'downloadAheadLimit',
              child: SettingsPropTile(
                title: context.l10n.downloadAheadLimit,
                subtitle: '${limit == 0 ? 2 : limit}',
                type: SettingsPropType.numberPicker(
                  min: 2,
                  max: 10,
                  value: limit == 0 ? 2 : limit,
                  onChanged: canWrite && limit != 0 ? write : null,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
