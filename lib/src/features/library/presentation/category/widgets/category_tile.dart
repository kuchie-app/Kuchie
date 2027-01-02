// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../widgets/popup_widgets/pop_button.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../../data/default_category.dart';
import '../../../domain/category/category_model.dart';
import '../controller/edit_category_controller.dart';
import 'edit_category_dialog.dart';

class CategoryTile extends HookConsumerWidget {
  const CategoryTile({super.key, required this.category, required this.index});

  final CategoryDto category;

  /// Reorderable-list position for the drag handle.
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defaultId = ref.watch(settledDefaultCategoryIdProvider);
    final isDefault = defaultId == null || category.id == defaultId;
    final isHidden = category.isHidden;
    final baseColor = context.theme.colorScheme.onSurface;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SettingsGroupCard(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4.0),
            child: Row(
              children: [
                if (!isDefault)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Icon(
                        FluentIcons.re_order_24_regular,
                        color: context.theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Icon(
                      FluentIcons.tag_24_regular,
                      color: context.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                Expanded(
                  child: Text(
                    category.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isHidden ? baseColor.withValues(alpha: 0.6) : null,
                      decoration: isHidden ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.l10n.editCategory,
                  onPressed: isDefault
                      ? null
                      : () => showDialog(
                          context: context,
                          builder: (context) => EditCategoryDialog(
                            category: category,
                            editCategory: (updated) async {
                              final toast = ref.read(toastProvider);
                              final result = await ref
                                  .read(categoryControllerProvider.notifier)
                                  .editCategory(category.id, updated);
                              if (result case AsyncError(:final error)) {
                                toast?.showServerError(error);
                              }
                            },
                          ),
                          animationStyle: context.motionStyle,
                        ),
                  icon: const Icon(FluentIcons.edit_24_regular),
                  color: context.theme.colorScheme.onSurfaceVariant,
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: isHidden
                      ? context.l10n.showCategory
                      : context.l10n.hideCategory,
                  // Offline visibility changes affect only the device mirror until the next server sync.
                  onPressed: () async {
                    final toast = ref.read(toastProvider);
                    final deviceOnly =
                        context.l10n.categoryVisibilityDeviceOnly;
                    final result = await ref
                        .read(categoryControllerProvider.notifier)
                        .setHidden(category.id, !isHidden);
                    switch (result) {
                      case AsyncData(
                        value: CategoryVisibilityOutcome.deviceOnly,
                      ):
                        toast?.show(deviceOnly);
                      case AsyncError(:final error):
                        toast?.showServerError(error);
                      default:
                    }
                  },
                  icon: Icon(
                    isHidden
                        ? FluentIcons.eye_24_regular
                        : FluentIcons.eye_off_24_regular,
                  ),
                  color: context.theme.colorScheme.onSurfaceVariant,
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.l10n.delete,
                  onPressed: !isDefault
                      ? () => showDialog(
                          context: context,
                          builder: (dialogContext) => AdaptiveAppAlert(
                            title: Text(dialogContext.l10n.deleteCategoryTitle),
                            content: Text(
                              dialogContext.l10n.deleteCategoryDescription,
                            ),
                            actions: [
                              const PopButton(),
                              ElevatedButton(
                                onPressed: () async {
                                  // The row goes at once, so it can't say why
                                  // deleting failed.
                                  final toast = ref.read(toastProvider);
                                  final controller = ref.read(
                                    categoryControllerProvider.notifier,
                                  );
                                  Navigator.pop(dialogContext);
                                  final result = await controller
                                      .deleteCategory(category.id);
                                  if (result case AsyncError(:final error)) {
                                    toast?.showServerError(error);
                                  }
                                },
                                child: Text(dialogContext.l10n.delete),
                              ),
                            ],
                          ),
                          animationStyle: context.motionStyle,
                        )
                      : null,
                  icon: const Icon(FluentIcons.delete_24_regular),
                  color: context.theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
