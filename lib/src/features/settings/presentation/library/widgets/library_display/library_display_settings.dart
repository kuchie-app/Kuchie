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
import '../../../../../../routes/router_config.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/motion_tier.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../../widgets/manga_cover/grid/cover_grid_columns.dart';
import '../../../../../../widgets/manga_cover/providers/manga_cover_providers.dart';
import '../../../../../../widgets/manga_cover/widgets/manga_badges.dart';
import '../../../../../library/presentation/library/controller/library_controller.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import 'display_mode_page.dart';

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

Widget? _leading(BuildContext context, IconData? icon) =>
    icon == null || IOSSettingsGroupScope.of(context)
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
    final ios = IOSSettingsGroupScope.of(context);
    return ListTile(
      leading: _leading(context, icon),
      title: Text(context.l10n.displayMode),
      subtitle: ios ? null : Text(mode.toLibraryLocale(context)),
      trailing: ios
          ? SettingsValue(mode.toLibraryLocale(context))
          : const Icon(FluentIcons.chevron_right_24_regular),
      // iOS: its own page, with a preview of the library.
      onTap: ios
          ? () => openDisplayModePage(context)
          : () => _chooseMode(context, ref, mode),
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

/// Items per row for the way the phone is held now, with − and +; the arrow
/// opens Portrait and Landscape, each with its own − and +.
class _ItemsPerRowTile extends HookConsumerWidget {
  const _ItemsPerRowTile({this.icon});

  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expanded = useState(false);
    final landscapeNow =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final portrait = coverGridColumnsFor(context, ref, landscape: false);
    final landscape = coverGridColumnsFor(context, ref, landscape: true);
    final setPortrait = ref
        .read(libraryPortraitColumnsProvider.notifier)
        .update;
    final setLandscape = ref
        .read(libraryLandscapeColumnsProvider.notifier)
        .update;
    final duration = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final ios = IOSSettingsGroupScope.of(context);
    final arrow = AnimatedRotation(
      turns: expanded.value ? .5 : 0,
      duration: duration,
      // iOS: the size, colour and place of the other rows' chevrons.
      child: ios
          ? Icon(
              FluentIcons.chevron_down_16_regular,
              size: 18,
              color: context.theme.colorScheme.onSurfaceVariant.withValues(
                alpha: .6,
              ),
            )
          : const Icon(FluentIcons.chevron_down_24_regular),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: _leading(context, icon),
          title: Text(
            context.l10n.itemsPerRow,
            style: expanded.value
                ? TextStyle(color: context.theme.colorScheme.primary)
                : null,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!expanded.value)
                _Stepper(
                  value: landscapeNow ? landscape : portrait,
                  onChanged: landscapeNow ? setLandscape : setPortrait,
                ),
              // iOS: no button box around it, so it lines up with the
              // chevrons above and below; the whole row opens it.
              if (ios) ...[
                const SizedBox(width: 12),
                Semantics(
                  button: true,
                  label: context.l10n.itemsPerRow,
                  expanded: expanded.value,
                  child: arrow,
                ),
              ] else
                IconButton(
                  tooltip: context.l10n.itemsPerRow,
                  onPressed: () => expanded.value = !expanded.value,
                  icon: arrow,
                ),
            ],
          ),
          onTap: () => expanded.value = !expanded.value,
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded.value
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (title, value, onChanged) in [
                      (context.l10n.portrait, portrait, setPortrait),
                      (context.l10n.landscape, landscape, setLandscape),
                    ])
                      ListTile(
                        // Keeps the title under the row's title.
                        leading:
                            icon == null || IOSSettingsGroupScope.of(context)
                            ? null
                            : const SizedBox(width: 24),
                        title: Text(title),
                        trailing: _Stepper(value: value, onChanged: onChanged),
                      ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// − value +, from 1 to [kMaxCoverGridColumns].
class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (IOSSettingsGroupScope.of(context)) {
      return _IOSStepper(value: value, onChanged: onChanged);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.decrease,
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
          icon: const Icon(FluentIcons.subtract_24_regular, size: 18),
        ),
        SizedBox(
          width: 44,
          child: Semantics(
            liveRegion: true,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: context.theme.textTheme.titleMedium,
            ),
          ),
        ),
        IconButton.filledTonal(
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.increase,
          onPressed: value < kMaxCoverGridColumns
              ? () => onChanged(value + 1)
              : null,
          icon: const Icon(FluentIcons.add_24_regular, size: 18),
        ),
      ],
    );
  }
}

/// iOS Settings' stepper: the value in grey, then one rounded − | + control.
class _IOSStepper extends HookWidget {
  const _IOSStepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final canLess = value > 1;
    final canMore = value < kMaxCoverGridColumns;
    final previous = usePrevious(value);
    final rising = previous == null || value >= previous;
    Widget half({
      required IconData icon,
      required String tooltip,
      required bool enabled,
      required int to,
    }) => Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? () => onChanged(to) : null,
        child: SizedBox(
          width: 46,
          height: 32,
          child: Icon(
            icon,
            size: 18,
            color: enabled
                ? colors.onSurface
                : colors.onSurface.withValues(alpha: .3),
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The number slides the way it moves.
        SizedBox(
          width: 28,
          child: Semantics(
            liveRegion: true,
            child: AnimatedSwitcher(
              duration: context.motionDuration(
                const Duration(milliseconds: 180),
              ),
              transitionBuilder: (child, animation) {
                // More comes up from below, less down from above; the old
                // number leaves the other way.
                final incoming = (child.key as ValueKey<int>?)?.value == value;
                final below = incoming == rising;
                return ClipRect(
                  child: SlideTransition(
                    position: Tween(
                      begin: Offset(0, below ? .6 : -.6),
                      end: Offset.zero,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                );
              },
              child: Text(
                '$value',
                key: ValueKey(value),
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 17),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Material(
          color: colors.onSurface.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(9),
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              half(
                icon: FluentIcons.subtract_16_regular,
                tooltip: context.l10n.decrease,
                enabled: canLess,
                to: value - 1,
              ),
              SizedBox(
                width: 1,
                height: 18,
                child: ColoredBox(
                  color: colors.onSurface.withValues(alpha: .2),
                ),
              ),
              half(
                icon: FluentIcons.add_16_regular,
                tooltip: context.l10n.increase,
                enabled: canMore,
                to: value + 1,
              ),
            ],
          ),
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
          if (IOSSettingsGroupScope.of(context))
            const SettingsChevron()
          else
            const Icon(FluentIcons.chevron_right_24_regular),
        ],
      ),
      // iOS: its own page with a cover that shows the badges.
      onTap: IOSSettingsGroupScope.of(context)
          ? () => detailNavigator(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const _BadgesPage()))
          : () => showAppBottomSheet<void>(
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

/// iOS: the badges as a page, with a cover that shows them; each badge
/// springs in when it is turned on.
/// About a library cover on a phone, two to a row (the mockup's own).
const double _previewCoverWidth = 150;

class _BadgesPage extends ConsumerWidget {
  const _BadgesPage();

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
    final colors = context.theme.colorScheme;
    final key = '${unreadMode.isVisible}$downloaded$onDevice$sources';
    return SettingsListPage(
      title: context.l10n.badges,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.theme.cardTheme.color ?? colors.surfaceContainer,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    // A library cover at its real size, badges at theirs and
                    // where covers carry them: what the library will show.
                    child: Container(
                      width: _previewCoverWidth,
                      height: _previewCoverWidth * 3 / 2,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: AlignmentDirectional.topStart,
                      padding: kCoverBadgeInsets,
                      child: AnimatedSwitcher(
                        duration: context.motionDuration(
                          const Duration(milliseconds: 420),
                        ),
                        switchInCurve: context.motionCurve(Curves.elasticOut),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                              alignment: Alignment.topLeft,
                              scale: animation,
                              child: child,
                            ),
                        child: KeyedSubtree(
                          key: ValueKey(key),
                          child: MangaBadgePreview(
                            unread: unreadMode.isVisible,
                            unreadAsDot: unreadMode == UnreadBadgeMode.dot,
                            downloaded: downloaded,
                            onDevice: onDevice,
                            sources: sources,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [
            CompactSwitchListTile(
              title: Text(context.l10n.unread),
              subtitle: Text(context.l10n.badgeUnreadSubtitle),
              value: unreadMode.isVisible,
              onChanged: (on) => ref
                  .read(unreadBadgeStyleProvider.notifier)
                  .update(
                    on
                        ? (unreadMode.isVisible
                              ? unreadMode
                              : UnreadBadgeMode.count)
                        : UnreadBadgeMode.hidden,
                  ),
            ),
            CompactSwitchListTile(
              title: Text(context.l10n.downloaded),
              subtitle: Text(context.l10n.badgeDownloadedSubtitle),
              value: downloaded,
              onChanged: ref.read(downloadedBadgeProvider.notifier).update,
            ),
            if (onDeviceShown)
              CompactSwitchListTile(
                title: Text(context.l10n.onDevice),
                subtitle: Text(context.l10n.badgeOnDeviceSubtitle),
                value: onDevice,
                onChanged: ref.read(onDeviceBadgeProvider.notifier).update,
              ),
            CompactSwitchListTile(
              title: Text(LibraryBadge.sources.toLocale(context)),
              subtitle: Text(
                localText(
                  context,
                  'How many sources a combined series has',
                  'Berapa source yang digabung dalam satu seri',
                ),
              ),
              value: sources,
              onChanged: ref.read(sourcesBadgeProvider.notifier).update,
            ),
          ],
        ),
      ],
    );
  }
}
