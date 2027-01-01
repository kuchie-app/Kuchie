// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/app_sizes.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../../widgets/ios/apple_glass_capability.dart';
import '../../../widgets/ios/apple_glass_popup_button.dart';
import '../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../widgets/ios/side_bar.dart';
import '../../../widgets/shell/update_banner_state.dart';
import '../../library/data/default_category.dart';
import '../../library/domain/category/category_model.dart';
import '../../library/presentation/library/widgets/library_random_entry.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../data/updates/updates_repository.dart';
import '../presentation/manga_details/widgets/chapter_context_menu.dart';

/// The More menu of Updates and, with [library], of the Library.
class UpdateStatusPopupMenu extends ConsumerWidget {
  const UpdateStatusPopupMenu({
    super.key,
    this.getCategory,
    this.library = false,
    this.onSelect,
  });
  final CategoryDto? Function()? getCategory;
  final bool library;

  /// Starts picking series; null where the list has nothing to pick.
  final VoidCallback? onSelect;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defaultId = ref.watch(settledDefaultCategoryIdProvider);
    final failedCount = ref.watch(failedUpdateCountProvider).value ?? 0;
    final local = ref.watch(localLibraryActiveProvider);
    final page = SideControls.pageOf(context);
    void update([int? categoryId]) {
      if (local) {
        ref.read(localLibraryActionsProvider).checkUpdates?.call(categoryId);
        return;
      }
      ref.read(updateOptimisticProvider.notifier).arm();
      ref.read(updatesRepositoryProvider).fetchUpdates(categoryId: categoryId);
    }

    List<AppleGlassToolbarMenuItem> options(
      BuildContext menuContext, {
      bool showCategoryName = false,
    }) {
      final open = getCategory?.call();
      // The File tab has no source to ask for updates.
      final category = open?.id == filesTabId ? null : open;
      return [
        if (onSelect case final select?)
          AppleGlassToolbarMenuItem(
            id: 'select',
            title: menuContext.l10n.select,
            symbol: 'checkmark.circle',
            fallbackIcon: FluentIcons.checkbox_unchecked_24_regular,
            onSelected: select,
          ),
        if (category != null && defaultId != null && category.id != defaultId)
          AppleGlassToolbarMenuItem(
            id: 'category-update-${category.id}',
            title: showCategoryName
                ? '${menuContext.l10n.categoryUpdate} · ${category.name}'
                : menuContext.l10n.categoryUpdate,
            symbol: 'tag',
            fallbackIcon: FluentIcons.tag_24_regular,
            onSelected: () => update(category.id),
          ),
        AppleGlassToolbarMenuItem(
          id: 'global-update',
          title: menuContext.l10n.globalUpdate,
          symbol: 'arrow.clockwise',
          fallbackIcon: FluentIcons.arrow_clockwise_24_regular,
          onSelected: update,
        ),
        if (library && !menuContext.usesDesktopShell)
          AppleGlassToolbarMenuItem(
            id: 'random',
            title: menuContext.l10n.openRandomEntry,
            symbol: 'shuffle',
            fallbackIcon: FluentIcons.arrow_shuffle_24_regular,
            onSelected: randomLibraryEntryAction(page, ref),
          ),
        if (library)
          AppleGlassToolbarMenuItem(
            id: 'duplicates',
            title: menuContext.l10n.scanForDuplicates,
            symbol: 'square.on.square',
            fallbackIcon: FluentIcons.copy_24_regular,
            onSelected: () => const LibraryDuplicatesRoute().push(menuContext),
          ),
        AppleGlassToolbarMenuItem(
          id: 'update-errors',
          title: menuContext.l10n.libraryUpdateErrorsCount(failedCount),
          symbol: 'exclamationmark.circle',
          fallbackIcon: FluentIcons.error_circle_24_regular,
          onSelected: () => const LibraryUpdateErrorsRoute().push(menuContext),
        ),
        if (library)
          if (ref.read(localLibraryActionsProvider).importFiles
              case final import?)
            AppleGlassToolbarMenuItem(
              id: 'local-file-import',
              title: localText(menuContext, 'Import files', 'Impor file'),
              symbol: 'folder.badge.plus',
              fallbackIcon: Icons.create_new_folder_outlined,
              onSelected: import,
            ),
      ];
    }

    // Beside the page it also takes the buttons that have no room there.
    if (supportsAppleGlass(context) ||
        (SideBarAxis.uprightOf(context) && !SideBarAxis.onGlassOf(context))) {
      Widget nativeMenu(BuildContext context) => AppleGlassToolbarButton(
        id: 'update-overflow',
        symbol: 'ellipsis',
        label: context.l10n.more,
        fallbackIcon: FluentIcons.more_vertical_24_regular,
        onPressed: null,
        menu: options(context, showCategoryName: true),
      );
      final tabs = getCategory == null
          ? null
          : DefaultTabController.maybeOf(page);
      return tabs == null
          ? nativeMenu(context)
          : ListenableBuilder(
              listenable: tabs,
              builder: (context, _) => nativeMenu(context),
            );
    }
    return AppleGlassPopupButton(
      icon: const Icon(FluentIcons.more_vertical_24_regular),
      shape: RoundedRectangleBorder(borderRadius: KBorderRadius.r16.radius),
      itemBuilder: (context) => [
        for (final option in options(context))
          PopupMenuItem(
            onTap: option.onSelected,
            child: ChapterMenuRow(
              icon: option.fallbackIcon,
              label: option.title,
            ),
          ),
      ],
      popUpAnimationStyle: context.motionStyle,
    );
  }
}
