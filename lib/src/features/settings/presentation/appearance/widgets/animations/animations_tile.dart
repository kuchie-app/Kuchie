// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/motion_tier.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

String animationsModeLabel(BuildContext context, AnimationsMode mode) =>
    switch (mode) {
      AnimationsMode.automatic => context.l10n.animationsAutomatic,
      AnimationsMode.full => context.l10n.animationsFull,
      AnimationsMode.light => context.l10n.animationsLight,
      AnimationsMode.off => context.l10n.animationsOff,
    };

/// How much the app moves; every feature and flow stays the same.
class AnimationsTile extends ConsumerWidget {
  const AnimationsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode =
        ref.watch(animationsModeKeyProvider) ?? AnimationsMode.automatic;
    final title = context.l10n.animations;
    return SettingsGroupRow(
      title: title,
      value: animationsModeLabel(context, mode),
      onTap: () => showDialog(
        context: context,
        animationStyle: context.motionStyle,
        builder: (dialogContext) => RadioListPopup<AnimationsMode>(
          title: title,
          optionList: AnimationsMode.values,
          value: mode,
          getOptionTitle: (value) => animationsModeLabel(context, value),
          onChange: (value) {
            ref.read(animationsModeKeyProvider.notifier).update(value);
            Navigator.pop(dialogContext);
          },
        ),
      ),
    );
  }
}
