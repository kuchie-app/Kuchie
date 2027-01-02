// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/reduce_motion.dart';
import '../../../../../utils/platform/platform_runtime.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/ios/apple_glass_segments.dart';
import '../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../widgets/newest_switcher_layout.dart';
import '../../../../tracking/data/tracker_repository.dart';
import 'library_filter_content.dart';
import 'library_manga_display.dart';
import 'library_manga_filter.dart';
import 'library_manga_group.dart';
import 'library_manga_sort_tile.dart';

/// Filter, Sort, Display and Group. In a sheet it always has the same height,
/// so the tabs stay where the finger is.
class LibraryMangaOrganizer extends ConsumerWidget {
  const LibraryMangaOrganizer({super.key, this.inSheet = false});

  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrackers =
        ref.watch(loggedInTrackersProvider).value?.isNotEmpty ?? false;
    final body = DefaultTabController(
      length: 4,
      animationDuration: context.reduceMotion
          ? Duration.zero
          : kTabScrollDuration,
      child: _OrganizerBody(hasTrackers: hasTrackers, inSheet: inSheet),
    );
    if (inSheet) {
      return SizedBox(height: _sheetHeight(context), child: body);
    }
    return AppSheetSurface(
      rounded: false,
      showDragHandle: false,
      toBottomEdge: true,
      child: body,
    );
  }

  /// Low enough to see the covers change behind it, and taller for large
  /// text. A phone on its side has room for the panel only.
  double _sheetHeight(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    if (height < 500) return height * .9;
    final text = MediaQuery.textScalerOf(context).scale(14) / 14;
    final most = height * .75;
    return (height * .55 * text).clamp(math.min(400, most), most);
  }
}

class _OrganizerBody extends HookWidget {
  const _OrganizerBody({required this.hasTrackers, required this.inSheet});
  final bool hasTrackers;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final controller = DefaultTabController.of(context);
    final tab = useListenableSelector(controller, () => controller.index);
    final page = useState<LibraryFilterPage?>(null);
    void back() => page.value = null;

    final labels = [
      context.l10n.filter,
      context.l10n.sort,
      context.l10n.display,
      context.l10n.group,
    ];
    final scrollable =
        inSheet && MediaQuery.textScalerOf(context).scale(14) > 18;
    final tabBar = TabBar(
      isScrollable: scrollable,
      tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
      tabs: [for (final label in labels) Tab(text: label)],
    );
    final open = page.value;
    final Widget shown;
    if (open != null) {
      shown = Column(
        key: ValueKey(open),
        children: [
          AppSheetHeader(
            title: open.title(context),
            onBack: back,
            showClose: inSheet,
            onClose: () => Navigator.of(context).pop(),
          ),
          Expanded(child: LibraryFilterPageView(page: open)),
        ],
      );
    } else {
      shown = Column(
        key: const ValueKey('tabs'),
        children: [
          if (inSheet) ...[
            AppSheetHeader(
              title: context.l10n.library,
              trailing: tab == 0 ? const _ResetButton() : null,
            ),
            AppleGlassSegments(
              labels: labels,
              selectedIndex: tab,
              onSelected: controller.animateTo,
              fallback: tabBar,
            ),
          ] else ...[
            tabBar,
            if (tab == 0)
              const Align(
                alignment: AlignmentDirectional.centerEnd,
                child: _ResetButton(),
              ),
          ],
          Expanded(
            child: switch (tab) {
              0 => LibraryMangaFilter(onOpen: (next) => page.value = next),
              1 => LibraryMangaSortList(hasTrackers: hasTrackers),
              2 => const LibraryMangaDisplay(),
              _ => const LibraryMangaGroup(),
            },
          ),
        ],
      );
    }
    return PopScope(
      // Android's back leaves the list first, then the panel.
      canPop: open == null || !isAndroidRuntime,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: AnimatedSwitcher(
        layoutBuilder: newestSwitcherLayout,
        duration: context.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) {
          final from = child.key == const ValueKey('tabs') ? -.08 : .08;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position:
                  Tween(
                    begin: Offset(
                      Directionality.of(context) == TextDirection.rtl
                          ? -from
                          : from,
                      0,
                    ),
                    end: Offset.zero,
                  ).animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                    ),
                  ),
              child: child,
            ),
          );
        },
        child: shown,
      ),
    );
  }
}

/// Only there while a filter is on.
class _ResetButton extends ConsumerWidget {
  const _ResetButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      watchLibraryFilterActiveCount(ref) == 0
      ? const SizedBox.shrink()
      : TextButton(
          onPressed: () => resetLibraryFilters(ref),
          child: Text(context.l10n.reset),
        );
}

class LibraryOrganizerButton extends StatelessWidget {
  const LibraryOrganizerButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppleGlassToolbarButton(
    id: 'organize-library',
    symbol: 'line.3.horizontal.decrease',
    label: context.l10n.filter,
    onPressed: onPressed,
    fallback: IconButton(
      tooltip: context.l10n.filter,
      onPressed: onPressed,
      icon: const Icon(FluentIcons.filter_24_regular),
    ),
  );
}
