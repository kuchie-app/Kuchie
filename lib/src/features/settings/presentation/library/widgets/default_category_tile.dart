// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../../../library/data/default_category.dart';
import '../../../../library/domain/category/category_model.dart';
import '../../../../library/presentation/category/controller/edit_category_controller.dart';
import '../../../../library/presentation/library/controller/library_controller.dart';
import '../../../widgets/settings_group_card/settings_group_card.dart';

/// Where a title lands when it is added to the library: a category, the
/// Default one, or a question each time. Local and Server alike.
class DefaultCategoryTile extends ConsumerWidget {
  const DefaultCategoryTile({super.key, this.icon});

  /// For pages whose rows carry icons (the Local collection's).
  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories =
        ref.watch(categoryControllerProvider).value ?? const <CategoryDto>[];
    final defaultCategory =
        ref.watch(libraryDefaultCategoryProvider) ??
        DBKeys.libraryDefaultCategory.initial;
    final specialCategoryId = ref.watch(settledDefaultCategoryIdProvider);
    String nameOf(int id) =>
        categories.where((c) => c.id == id).firstOrNull?.name ??
        (id == 0 ? 'Default' : context.l10n.alwaysAsk);
    final assignable = categories.where(
      (c) => c.id != specialCategoryId && c.id != 0,
    );
    // iOS Settings: the choice sits grey at the row's end.
    final ios = IOSSettingsGroupScope.of(context);
    return ListTile(
      leading: icon == null || ios
          ? null
          : Icon(icon, color: context.theme.colorScheme.onSurfaceVariant),
      title: Text(context.l10n.defaultCategoryOnAdd),
      subtitle: ios ? null : Text(nameOf(defaultCategory)),
      trailing: ios
          ? SettingsValue(nameOf(defaultCategory))
          : icon == null
          ? null
          : const Icon(FluentIcons.chevron_right_24_regular),
      onTap: specialCategoryId == null
          ? null
          : () => showDialog<void>(
              context: context,
              builder: (context) => RadioListPopup<int>(
                title: context.l10n.defaultCategoryOnAdd,
                optionList: [-1, 0, ...assignable.map((c) => c.id)],
                value: defaultCategory,
                getOptionTitle: nameOf,
                onChange: (v) {
                  ref.read(libraryDefaultCategoryProvider.notifier).update(v);
                  Navigator.pop(context);
                },
              ),
              animationStyle: context.motionStyle,
            ),
    );
  }
}
