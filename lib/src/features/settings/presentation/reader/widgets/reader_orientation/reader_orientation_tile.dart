// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import 'reader_orientation.dart';

/// The reader's default rotation, the same setting as the reader's own
/// quick settings, so it can be found without opening a chapter.
class ReaderOrientationTile extends ConsumerWidget {
  const ReaderOrientationTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orientation =
        ref.watch(readerOrientationKeyProvider) ??
        ReaderOrientation.defaultRotation;
    return SettingsChoiceTile(
      title: context.l10n.readerSectionRotation,
      value: orientation.toLocale(context),
      onTap: () => showAppDialog<void>(
        context: context,
        builder: (context) => RadioListPopup<ReaderOrientation>(
          title: context.l10n.readerSectionRotation,
          optionList: ReaderOrientation.values,
          getOptionTitle: (value) => value.toLocale(context),
          value: orientation,
          onChange: (value) async {
            ref.read(readerOrientationKeyProvider.notifier).update(value);
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ),
    );
  }
}
