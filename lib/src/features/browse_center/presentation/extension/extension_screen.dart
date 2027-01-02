// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../l10n/shown_names.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/app_utils.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/after_transition.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/fast_scroller.dart';
import '../../../../widgets/ios/apple_glass_floating_header.dart';
import '../../../../widgets/scroll_bottom_inset.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/settling_loading_view.dart';
import '../../../../widgets/sliver_jump_list.dart';
import '../../../sync/controller/sync_settling.dart';
import '../../domain/extension/extension_model.dart';
import '../browse/browse_no_search_results.dart';
import '../browse/browse_section_grid.dart';
import 'controller/extension_actions.dart';
import 'controller/extension_controller.dart';
import 'widgets/extension_card.dart';
import 'widgets/extension_list_tile.dart';

class ExtensionScreen extends HookConsumerWidget {
  const ExtensionScreen({super.key});

  List<Widget> extensionSet({
    Key? key,
    required String title,
    required List<Extension>? extensions,
    Widget? headerTrailing,
    bool desktop = false,
  }) {
    final list = extensions ?? const [];
    if (list.isEmpty) return <Widget>[];
    return [
      SliverToBoxAdapter(
        child: desktop
            ? BrowseSectionHeading(
                title: title,
                count: list.length,
                trailing: headerTrailing,
              )
            : ListTile(title: Text(title), trailing: headerTrailing),
      ),
      if (desktop)
        BrowseCardGrid(
          key: key,
          itemCount: list.length,
          itemBuilder: (context, index) => ExtensionCard(
            key: ValueKey(list[index].pkgName),
            extension: list[index],
          ),
        )
      else
        SliverJumpList.builder(
          key: key,
          itemCount: list.length,
          itemBuilder: (context, index) => ExtensionListTile(
            key: ValueKey(list[index].pkgName),
            extension: list[index],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extensionMapData = ref.watch(extensionMapFilteredAndQueriedProvider);

    final extensionMap = {...?extensionMapData.value};
    final installed = extensionMap.remove("installed");
    final update = extensionMap.remove("update");
    final all = extensionMap.remove("all");

    refresh() => ref.read(extensionActionsProvider).refreshList();

    final bulkUpdate = ref.watch(extensionBulkUpdateProgressProvider);

    useEffect(() {
      // Effect bodies run during build; invalidating a provider there throws.
      if (extensionMapData.isNotLoading) {
        // The refetch and its rebuild wait for the page to settle.
        runAfterAnimations(() {
          if (context.mounted) refresh();
        });
      }
      return;
    }, []);

    useEffect(() {
      final toast = ref.read(toastProvider);
      // During a sync, what isn't here yet loads instead of failing.
      if (toast != null && !ref.read(syncSettlingProvider)) {
        extensionMapData.showToastOnError(toast, withMicrotask: true);
      }
      return;
    }, [extensionMapData.value]);

    final query = ref.watch(extensionQueryProvider);
    final desktop = context.usesDesktopShell;
    // Phones search Browse from its title row (BrowseScreen).
    final ownSearch = context.windowSizeClass != WindowSizeClass.compact;
    final headerInset = AppleGlassFloatingHeader.insetOf(context);
    final searchField = SizedBox(
      width: context.windowSizeClass >= WindowSizeClass.expanded
          ? context.widthScale(scale: .5)
          : null,
      child: Padding(
        padding: KEdgeInsets.h16v4.size,
        child: SearchField(
          autofocus: false,
          labelText: context.l10n.searchForExtensions,
          initialText: ref.watch(extensionQueryProvider),
          onChanged: (val) =>
              ref.read(extensionQueryProvider.notifier).update(val),
        ),
      ),
    );
    final body = extensionMapData.showUiWhenData(context, (data) {
      final hasVisible =
          installed.isNotBlank ||
          update.isNotBlank ||
          all.isNotBlank ||
          extensionMap.values.any((list) => list.isNotBlank);
      final empty = !hasVisible
          ? query.isNotBlank
                ? const BrowseNoSearchResults()
                // A new install has no store yet; adding one is the way on.
                : EmptyUnlessFilling.extensions(
                    child: Emoticons(
                      title: context.l10n.extensionListEmpty,
                      button: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton.tonal(
                            onPressed: () =>
                                const ExtensionStoreRoute().push(context),
                            child: Text(context.l10n.extensionStores),
                          ),
                          const SizedBox(height: 4),
                          TextButton(
                            onPressed: refresh,
                            child: Text(context.l10n.refresh),
                          ),
                        ],
                      ),
                    ),
                  )
          : null;
      if (headerInset == 0 && empty != null) return empty;
      final scrollView = CustomScrollView(
        slivers: [
          if (headerInset > 0) ...[
            SliverToBoxAdapter(child: SizedBox(height: headerInset)),
            if (ownSearch) SliverToBoxAdapter(child: searchField),
          ],
          if (empty != null)
            // Emoticons sizes with a LayoutBuilder, which cannot report intrinsics.
            SliverFillRemaining(child: empty),
          if (update.isNotBlank)
            ...extensionSet(
              key: const ValueKey("update"),
              title: browseGroupName(context.l10n, "update"),
              extensions: update,
              desktop: desktop,
              headerTrailing: TextButton(
                onPressed: bulkUpdate.running
                    ? null
                    : () {
                        final toast = ref.read(toastProvider);
                        final actions = ref.read(extensionActionsProvider);
                        unawaited(
                          AppUtils.guard(
                            () => actions.updateAll([
                              for (final e in [...?update]) e.pkgName,
                            ]),
                            toast,
                          ),
                        );
                      },
                child: Text(
                  bulkUpdate.running
                      ? '${context.l10n.updating} '
                            '${bulkUpdate.position}/${bulkUpdate.total}'
                      : context.l10n.updateAll,
                ),
              ),
            ),
          if (installed.isNotBlank)
            ...extensionSet(
              key: const ValueKey("installed"),
              title: browseGroupName(context.l10n, "installed"),
              extensions: installed,
              desktop: desktop,
            ),
          if (all.isNotBlank)
            ...extensionSet(
              key: const ValueKey("all"),
              title: browseGroupName(context.l10n, "all"),
              extensions: all,
              desktop: desktop,
            ),
          for (final k in extensionMap.keys)
            if (extensionMap[k].isNotBlank)
              ...extensionSet(
                key: ValueKey(k),
                title: browseGroupName(context.l10n, k),
                extensions: extensionMap[k],
                desktop: desktop,
              ),
          if (!desktop) const SliverBottomInset(),
        ],
      );
      return RefreshIndicator(
        // Pulling asks the stores again; opening the tab may use recent
        // listings.
        onRefresh: () =>
            ref.read(extensionActionsProvider).refreshList(force: true),
        edgeOffset: headerInset,
        child: desktop
            ? Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: scrollView,
              )
            : FastScroller(
                top: headerInset > 0 ? headerInset : null,
                child: scrollView,
              ),
      );
    }, refresh: refresh);

    return Column(
      children: [
        if (!desktop && headerInset == 0 && ownSearch) searchField,
        Expanded(child: body),
      ],
    );
  }
}
