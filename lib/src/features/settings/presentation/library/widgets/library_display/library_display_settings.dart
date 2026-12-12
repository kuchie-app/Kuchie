// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/manga_cover/providers/manga_cover_providers.dart';
import '../../../../../../widgets/manga_cover/widgets/manga_badges.dart';
import '../../../../../library/presentation/library/controller/library_controller.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../search/settings_search_registry.dart';

/// How the library lays out its covers: the same choices as the library's
/// own display sheet, reachable from Settings too. Columns only mean
/// something for a grid, so that row leaves with the grid. [icons] matches
/// pages whose rows carry icons (the Local collection's).
List<Widget> libraryDisplayTiles(DisplayMode mode, {bool icons = false}) => [
  SettingsHighlightTarget(
    id: 'libraryDisplayMode',
    child: _DisplayModeTile(
      icon: icons ? FluentIcons.apps_list_24_regular : null,
    ),
  ),
  if (mode.isGrid)
    SettingsHighlightTarget(
      id: 'itemsPerRow',
      child: _ItemsPerRowTile(icon: icons ? FluentIcons.grid_24_regular : null),
    ),
  SettingsHighlightTarget(
    id: 'libraryBadges',
    child: _BadgesTile(icon: icons ? FluentIcons.bookmark_24_regular : null),
  ),
];

Widget? _leading(BuildContext context, IconData? icon) => icon == null
    ? null
    : Icon(icon, color: context.theme.colorScheme.onSurfaceVariant);

class _DisplayModeTile extends ConsumerWidget {
  const _DisplayModeTile({this.icon});

  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode =
        ref.watch(libraryDisplayModeProvider) ??
        DBKeys.libraryDisplayMode.initial;
    return ListTile(
      leading: _leading(context, icon),
      title: Text(context.l10n.displayMode),
      subtitle: Text(mode.toLibraryLocale(context)),
      trailing: const Icon(FluentIcons.chevron_right_24_regular),
      onTap: () => _chooseMode(context, ref, mode),
    );
  }

  Future<void> _chooseMode(
    BuildContext context,
    WidgetRef ref,
    DisplayMode current,
  ) async {
    final chosen = await showAppBottomSheet<DisplayMode>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: sheet.l10n.displayMode),
          for (final mode in DisplayMode.libraryDisplayList)
            ListTile(
              title: Text(mode.toLibraryLocale(sheet)),
              trailing: mode == current
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, mode),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen != null) {
      ref.read(libraryDisplayModeProvider.notifier).update(chosen);
    }
  }
}

/// Portrait columns up front; landscape folds out under the arrow, since
/// most people only ever change the one they hold the phone in.
class _ItemsPerRowTile extends HookConsumerWidget {
  const _ItemsPerRowTile({this.icon});

  final IconData? icon;

  static const _max = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expanded = useState(false);
    final portrait = ref.watch(libraryPortraitColumnsProvider) ?? 0;
    final landscape = ref.watch(libraryLandscapeColumnsProvider) ?? 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: _leading(context, icon),
          title: Text(context.l10n.itemsPerRow),
          subtitle: Text(context.l10n.portrait),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Stepper(
                value: portrait,
                max: _max,
                onChanged: ref
                    .read(libraryPortraitColumnsProvider.notifier)
                    .update,
              ),
              IconButton(
                tooltip: context.l10n.landscape,
                onPressed: () => expanded.value = !expanded.value,
                icon: AnimatedRotation(
                  turns: expanded.value ? .5 : 0,
                  duration: context.reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  child: const Icon(FluentIcons.chevron_down_24_regular),
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded.value
              ? ListTile(
                  // Keeps the title under the portrait row's title.
                  leading: icon == null ? null : const SizedBox(width: 24),
                  title: Text(context.l10n.landscape),
                  // Lines the stepper up with the portrait one above.
                  trailing: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 48),
                    child: _Stepper(
                      value: landscape,
                      max: _max,
                      onChanged: ref
                          .read(libraryLandscapeColumnsProvider.notifier)
                          .update,
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// − value +, where 0 reads "Auto": the grid then fits covers to the
/// screen at the cover size chosen in Appearance.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.max,
    required this.onChanged,
  });

  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = value == 0 ? context.l10n.itemsPerRowAuto : '$value';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.decrease,
          onPressed: value > 0 ? () => onChanged(value - 1) : null,
          icon: const Icon(FluentIcons.subtract_24_regular, size: 18),
        ),
        SizedBox(
          width: 44,
          child: Semantics(
            liveRegion: true,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: context.theme.textTheme.titleMedium,
            ),
          ),
        ),
        IconButton.filledTonal(
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.increase,
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(FluentIcons.add_24_regular, size: 18),
        ),
      ],
    );
  }
}

/// The badges most people change: the two counts, and the on-device mark
/// when a server or sync is involved.
/// The library's display sheet keeps the rest (source, language, order).
class _BadgesTile extends ConsumerWidget {
  const _BadgesTile({this.icon});

  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadMode =
        ref.watch(unreadBadgeStyleProvider) ?? UnreadBadgeMode.count;
    final downloaded = ref.watch(downloadedBadgeProvider).ifNull(true);
    final onDeviceShown = ref.watch(onDeviceBadgeMeaningfulProvider);
    final onDevice =
        onDeviceShown && ref.watch(onDeviceBadgeProvider).ifNull(true);
    final sources = ref.watch(sourcesBadgeProvider).ifNull(true);
    final shown = [
      if (unreadMode.isVisible) context.l10n.unread,
      if (downloaded) context.l10n.downloaded,
      if (onDevice) context.l10n.onDevice,
      if (sources) LibraryBadge.sources.toLocale(context),
    ];
    return ListTile(
      leading: _leading(context, icon),
      title: Text(context.l10n.badges),
      subtitle: Text(shown.isEmpty ? context.l10n.none : shown.join(', ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MangaBadgePreview(
            unread: unreadMode.isVisible,
            unreadAsDot: unreadMode == UnreadBadgeMode.dot,
            downloaded: downloaded,
            onDevice: onDevice,
            sources: sources,
          ),
          const SizedBox(width: 8),
          const Icon(FluentIcons.chevron_right_24_regular),
        ],
      ),
      onTap: () => showAppBottomSheet<void>(
        context: context,
        builder: (_) => const _BadgesSheet(),
      ),
    );
  }
}

class _BadgesSheet extends ConsumerWidget {
  const _BadgesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadMode =
        ref.watch(unreadBadgeStyleProvider) ?? UnreadBadgeMode.count;
    final downloaded = ref.watch(downloadedBadgeProvider).ifNull(true);
    // Only with a server or sync: otherwise every saved title is on device.
    final onDeviceShown = ref.watch(onDeviceBadgeMeaningfulProvider);
    final onDevice =
        onDeviceShown && ref.watch(onDeviceBadgeProvider).ifNull(true);
    final sources = ref.watch(sourcesBadgeProvider).ifNull(true);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetHeader(
          title: context.l10n.badges,
          trailing: MangaBadgePreview(
            unread: unreadMode.isVisible,
            unreadAsDot: unreadMode == UnreadBadgeMode.dot,
            downloaded: downloaded,
            onDevice: onDevice,
            sources: sources,
          ),
        ),
        CheckboxListTile(
          title: Text(context.l10n.unread),
          subtitle: Text(context.l10n.badgeUnreadSubtitle),
          value: unreadMode.isVisible,
          onChanged: (on) => ref
              .read(unreadBadgeStyleProvider.notifier)
              .update(
                on ?? false
                    ? (unreadMode.isVisible
                          ? unreadMode
                          : UnreadBadgeMode.count)
                    : UnreadBadgeMode.hidden,
              ),
        ),
        CheckboxListTile(
          title: Text(context.l10n.downloaded),
          subtitle: Text(context.l10n.badgeDownloadedSubtitle),
          value: downloaded,
          onChanged: (on) =>
              ref.read(downloadedBadgeProvider.notifier).update(on ?? false),
        ),
        if (onDeviceShown)
          CheckboxListTile(
            title: Text(context.l10n.onDevice),
            subtitle: Text(context.l10n.badgeOnDeviceSubtitle),
            value: onDevice,
            onChanged: (on) =>
                ref.read(onDeviceBadgeProvider.notifier).update(on ?? false),
          ),
        CheckboxListTile(
          title: Text(LibraryBadge.sources.toLocale(context)),
          subtitle: Text(
            localText(
              context,
              'How many sources a combined series has',
              'Berapa source yang digabung dalam satu seri',
            ),
          ),
          value: sources,
          onChanged: (on) =>
              ref.read(sourcesBadgeProvider.notifier).update(on ?? false),
        ),
        SizedBox(height: MediaQuery.paddingOf(context).bottom + 8),
      ],
    );
  }
}
