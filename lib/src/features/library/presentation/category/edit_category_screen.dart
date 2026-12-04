// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../data/default_category.dart';
import '../../domain/category/category_model.dart';
import 'controller/edit_category_controller.dart';
import 'widgets/category_create_fab.dart';
import 'widgets/category_tile.dart';

class EditCategoryScreen extends HookConsumerWidget {
  const EditCategoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defaultId = ref.watch(settledDefaultCategoryIdProvider);
    final categoryList = ref.watch(categoryControllerProvider);
    // The dropped order, shown until the saved list comes back.
    final moved = useState<List<CategoryDto>?>(null);
    useEffect(() {
      moved.value = null;
      return;
    }, [categoryList.value]);

    useEffect(() {
      categoryList.showToastOnError(
        ref.read(toastProvider),
        withMicrotask: true,
      );
      return;
    }, [categoryList.value]);

    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.editCategory);
    final scaffold = Scaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      floatingActionButton: categoryList.asError?.error != null
          ? null
          : const CategoryCreateFab(),
      body: categoryList.showUiWhenData(context, (fetched) {
        final data = moved.value ?? fetched;
        if (data.isBlank ||
            (data.isSingletonList && data?.firstOrNull?.id == defaultId)) {
          return Emoticons(
            title: context.l10n.noCategoriesFound,
            button: TextButton(
              onPressed: () => ref.refresh(categoryControllerProvider.future),
              child: Text(context.l10n.refresh),
            ),
          );
        } else {
          return RefreshIndicator(
            onRefresh: () => ref.refresh(categoryControllerProvider.future),
            child: Center(
              child: ConstrainedBox(
                constraints: settingsPageConstraints(context),
                child: ReorderableListView.builder(
                  padding: settingsPagePadding(context),
                  // CategoryTile owns drag handles; the default category must have none.
                  buildDefaultDragHandles: false,
                  // The default proxy paints an opaque dark sheet behind the
                  // rounded card; lift the card itself instead.
                  proxyDecorator: (child, _, animation) => AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) => Transform.scale(
                      scale: context.reduceMotion
                          ? 1
                          : 1 + .03 * Curves.easeOut.transform(animation.value),
                      child: Material(
                        type: MaterialType.transparency,
                        child: child,
                      ),
                    ),
                  ),
                  itemCount: data!.length,
                  itemBuilder: (context, index) {
                    final category = data[index];
                    return CategoryTile(
                      key: ValueKey(category.id),
                      index: index,
                      category: category,
                    );
                  },
                  onReorderItem: (oldIndex, newIndex) {
                    if (defaultId == null || data[oldIndex].id == defaultId) {
                      return;
                    }
                    final protectedIndex = data.indexWhere(
                      (category) => category.id == defaultId,
                    );
                    if (newIndex == protectedIndex) {
                      newIndex += oldIndex > protectedIndex ? 1 : -1;
                    }
                    if (newIndex < 0 || newIndex >= data.length) return;
                    if (newIndex == oldIndex) return;
                    final category = data[oldIndex];
                    // reorderCategory expects the server order value, not the list index.
                    final targetOrder = data[newIndex].order
                        .getValueOnNullOrNegative();
                    moved.value = [...data]
                      ..removeAt(oldIndex)
                      ..insert(newIndex, category);
                    ref
                        .read(categoryControllerProvider.notifier)
                        .reorderCategory(category.id, targetOrder);
                  },
                ),
              ),
            ),
          );
        }
      }, refresh: () => ref.refresh(categoryControllerProvider.future)),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}
