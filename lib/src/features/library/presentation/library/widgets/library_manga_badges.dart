// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/lifted_reorder_proxy.dart';
import '../../../../../widgets/manga_cover/providers/manga_cover_providers.dart';
import '../../../../../widgets/panel/panel_rows.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';

/// Every badge choice. The Library's own panel and the settings both show
/// this, so they always offer the same.
class LibraryMangaBadges extends ConsumerWidget {
  const LibraryMangaBadges({super.key, this.titled = true})
    : onSettingsPage = false;

  /// With the cards and headings of a settings page, which is titled itself.
  const LibraryMangaBadges.settingsPage({super.key})
    : titled = false,
      onSettingsPage = true;

  /// Whether "Badges" stands above the first card.
  final bool titled;
  final bool onSettingsPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final badges = [
      PanelMenuRow<UnreadBadgeMode>(
        title: l10n.unreadBadgeMode,
        options: [
          for (final mode in UnreadBadgeMode.values)
            (mode, mode.toLocale(context)),
        ],
        value: ref.watch(unreadBadgeStyleProvider) ?? UnreadBadgeMode.count,
        onChanged: ref.read(unreadBadgeStyleProvider.notifier).update,
      ),
      PanelPreferenceSwitch(
        title: l10n.downloaded,
        provider: downloadedBadgeProvider,
        onChanged: ref.read(downloadedBadgeProvider.notifier).update,
      ),
      // Only with a server or sync: otherwise every saved title is on device.
      if (ref.watch(onDeviceBadgeMeaningfulProvider))
        PanelPreferenceSwitch(
          title: l10n.onDevice,
          provider: onDeviceBadgeProvider,
          onChanged: ref.read(onDeviceBadgeProvider.notifier).update,
        ),
      PanelPreferenceSwitch(
        title: l10n.readProgressBar,
        provider: readProgressBarProvider,
        onChanged: ref.read(readProgressBarProvider.notifier).update,
      ),
      PanelPreferenceSwitch(
        title: l10n.continueReadingButton,
        provider: showContinueReadingButtonProvider,
        onChanged: ref.read(showContinueReadingButtonProvider.notifier).update,
      ),
      PanelPreferenceSwitch(
        title: LibraryBadge.sources.toLocale(context),
        provider: sourcesBadgeProvider,
        onChanged: ref.read(sourcesBadgeProvider.notifier).update,
      ),
      PanelPreferenceSwitch(
        title: l10n.sourceBadge,
        provider: sourceBadgeProvider,
        onChanged: ref.read(sourceBadgeProvider.notifier).update,
      ),
      PanelPreferenceSwitch(
        title: l10n.languageBadge,
        provider: languageBadgeProvider,
        onChanged: ref.read(languageBadgeProvider.notifier).update,
      ),
    ];
    const layout = [BadgeLayoutList()];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: onSettingsPage
          ? [
              SettingsGroupCard(children: badges),
              SettingsGroupHeading(label: l10n.badgeLayout),
              const SettingsGroupCard(children: layout),
              SettingsGroupFooter(l10n.badgeLayoutHint),
            ]
          : [
              if (titled) PanelHeading(l10n.badges),
              PanelCard(children: badges),
              PanelHeading(l10n.badgeLayout, hint: l10n.badgeLayoutHint),
              const PanelCard(children: layout),
            ],
    );
  }
}

class BadgeLayoutList extends ConsumerWidget {
  const BadgeLayoutList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(libraryBadgeLayoutProvider);
    final onDeviceShown = ref.watch(onDeviceBadgeMeaningfulProvider);
    final layout = [
      for (final placement in all)
        if (onDeviceShown || placement.badge != LibraryBadge.onDevice)
          placement,
    ];

    // onReorderItem already adjusts for removal; newIndex is the final slot.
    void move(int oldIndex, int newIndex) {
      final ids = layout.map((p) => p.badge.id).toList();
      ids.insert(newIndex, ids.removeAt(oldIndex));
      // A badge left out of the list keeps a place at the end.
      for (final placement in all) {
        if (!ids.contains(placement.badge.id)) ids.add(placement.badge.id);
      }
      ref.read(badgeOrderProvider.notifier).update(ids);
    }

    void toggleSide(LibraryBadge badge, BadgeSide current) {
      final right = layout
          .where((p) => p.side == BadgeSide.right)
          .map((p) => p.badge.id)
          .toSet();
      if (current == BadgeSide.right) {
        right.remove(badge.id);
      } else {
        right.add(badge.id);
      }
      // Hidden badges keep their side.
      for (final placement in all) {
        if (!layout.contains(placement) && placement.side == BadgeSide.right) {
          right.add(placement.badge.id);
        }
      }
      ref.read(badgeRightSideProvider.notifier).update(right.toList());
    }

    return ReorderableListView(
      // The organizer's outer ListView owns scrolling.
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      proxyDecorator: liftedReorderProxy(
        color: context.theme.colorScheme.surfaceContainerHigh,
      ),
      onReorderItem: move,
      children: [
        for (var i = 0; i < layout.length; i++)
          _BadgeLayoutRow(
            key: ValueKey(layout[i].badge.id),
            index: i,
            badge: layout[i].badge,
            side: layout[i].side,
            onToggleSide: () => toggleSide(layout[i].badge, layout[i].side),
          ),
      ],
    );
  }
}

class _BadgeLayoutRow extends StatelessWidget {
  const _BadgeLayoutRow({
    super.key,
    required this.index,
    required this.badge,
    required this.side,
    required this.onToggleSide,
  });

  final int index;
  final LibraryBadge badge;
  final BadgeSide side;
  final VoidCallback onToggleSide;

  @override
  Widget build(BuildContext context) {
    final isRight = side == BadgeSide.right;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          // Use an explicit drag handle so the side button stays tappable.
          ReorderableDragStartListener(
            index: index,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Icon(FluentIcons.re_order_24_regular),
            ),
          ),
          Expanded(
            child: Text(
              badge.toLocale(context),
              style: context.theme.textTheme.bodyMedium,
            ),
          ),
          IconButton(
            tooltip: isRight
                ? context.l10n.badgeMoveToLeft
                : context.l10n.badgeMoveToRight,
            onPressed: onToggleSide,
            icon: Icon(
              isRight
                  ? FluentIcons.text_align_right_24_regular
                  : FluentIcons.text_align_left_24_regular,
            ),
          ),
        ],
      ),
    );
  }
}
