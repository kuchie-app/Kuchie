// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../../widgets/webui_switch_tile.dart';

/// How library search and chapter swipes behave, in Library settings of both
/// modes.
class LibraryBehaviorSettings extends ConsumerWidget {
  const LibraryBehaviorSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;

    Widget swipeTile({
      required String id,
      required String title,
      required ChapterSwipeAction value,
      required ValueChanged<ChapterSwipeAction> onChange,
    }) => SettingsHighlightTarget(
      id: id,
      child: ListTile(
        title: Text(title),
        subtitle: Text(value.toLocale(context)),
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => RadioListPopup<ChapterSwipeAction>(
            title: title,
            optionList: ChapterSwipeAction.values,
            value: value,
            getOptionTitle: (v) => v.toLocale(context),
            onChange: (v) {
              onChange(v);
              Navigator.pop(context);
            },
          ),
          animationStyle: context.motionStyle,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupHeading(label: l10n.settingsSectionBehavior),
        SettingsGroupCard(
          children: [
            WebUiSwitchTile(
              setting: 'ignoreFilters',
              title: l10n.ignoreFilters,
            ),
            WebUiSwitchTile(setting: 'fuzzySearch', title: l10n.fuzzySearch),
            swipeTile(
              id: 'chapterSwipeToLeft',
              title: l10n.chapterSwipeToLeft,
              value:
                  ref.watch(chapterSwipeToLeftProvider) ??
                  DBKeys.chapterSwipeToLeft.initial,
              onChange: ref.read(chapterSwipeToLeftProvider.notifier).update,
            ),
            swipeTile(
              id: 'chapterSwipeToRight',
              title: l10n.chapterSwipeToRight,
              value:
                  ref.watch(chapterSwipeToRightProvider) ??
                  DBKeys.chapterSwipeToRight.initial,
              onChange: ref.read(chapterSwipeToRightProvider.notifier).update,
            ),
          ],
        ),
      ],
    );
  }
}
