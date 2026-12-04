import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../search/settings_highlight_target.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../reader_setting_tiles.dart';
import 'reader_toolbar_prefs.dart';

/// Picks the reader's bottom toolbar and, for Custom, what is on it.
class ReaderToolbarPage extends ConsumerWidget {
  const ReaderToolbarPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style =
        ref.watch(readerToolbarStyleKeyProvider) ??
        DBKeys.readerToolbarStyle.initial;
    final custom = ref.watch(customReaderToolbarProvider);
    final names = ref.read(readerToolbarButtonNamesProvider.notifier);
    // Settings has a fixed place, so only the others can be moved.
    final movable = [
      for (final button in custom)
        if (!button.besideSeekBar && button != ReaderToolbarButton.settings)
          button,
    ];
    final beside = [
      for (final button in custom)
        if (button.besideSeekBar) button,
    ];
    final available = [
      for (final button in ReaderToolbarButton.values)
        if (!custom.contains(button)) button,
    ];
    final full = movable.length + 1 >= kReaderToolbarCapacity;

    void save(List<ReaderToolbarButton> row, List<ReaderToolbarButton> ends) =>
        names.save([...row, ...ends, ReaderToolbarButton.settings]);
    void remove(ReaderToolbarButton button) =>
        save([...movable]..remove(button), [...beside]..remove(button));
    void add(ReaderToolbarButton button) => button.besideSeekBar
        ? save(movable, [...beside, button])
        : save([...movable, button], beside);

    Widget removeButton(ReaderToolbarButton button) => IconButton(
      tooltip: '${context.l10n.remove} ${button.toLocale(context)}',
      icon: const Icon(FluentIcons.subtract_circle_24_regular),
      onPressed: () => remove(button),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsHighlightTarget(
          id: 'readerToolbar',
          child: ReaderSettingSegments<ReaderToolbarStyle>(
            values: ReaderToolbarStyle.values,
            selected: style,
            labelOf: (value) => value.toLocale(context),
            onSelected: ref.read(readerToolbarStyleKeyProvider.notifier).update,
          ),
        ),
        ReaderToolbarPreview(
          compact: style == ReaderToolbarStyle.compact,
          buttons: switch (style) {
            ReaderToolbarStyle.custom => custom,
            ReaderToolbarStyle.classic => classicReaderToolbar(
              floating: supportsAppleGlass(context),
              paged: false,
              doublePages: false,
            ),
            ReaderToolbarStyle.compact => const [
              ReaderToolbarButton.bookmark,
              ReaderToolbarButton.settings,
            ],
          },
        ),
        if (style == ReaderToolbarStyle.custom) ...[
          SettingsGroupHeading(label: context.l10n.readerToolbarInUse),
          SettingsGroupCard(
            children: [
              if (movable.isNotEmpty)
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) {
                    final row = [...movable];
                    row.insert(to, row.removeAt(from));
                    save(row, beside);
                  },
                  children: [
                    for (final (index, button) in movable.indexed)
                      ListTile(
                        key: ValueKey(button),
                        shape: index == 0
                            ? null
                            : Border(top: Divider.createBorderSide(context)),
                        leading: Icon(button.icon),
                        title: Text(button.toLocale(context)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (movable.length > 1)
                              ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Icon(
                                    FluentIcons
                                        .re_order_dots_vertical_24_regular,
                                    semanticLabel:
                                        context.l10n.readerToolbarReorder,
                                  ),
                                ),
                              ),
                            removeButton(button),
                          ],
                        ),
                      ),
                  ],
                ),
              for (final button in beside)
                ListTile(
                  leading: Icon(button.icon),
                  title: Text(button.toLocale(context)),
                  trailing: removeButton(button),
                ),
              ListTile(
                leading: Icon(ReaderToolbarButton.settings.icon),
                title: Text(ReaderToolbarButton.settings.toLocale(context)),
              ),
            ],
          ),
          SettingsGroupHeading(label: context.l10n.readerToolbarMore),
          if (full)
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
              child: Text(
                context.l10n.readerToolbarFull,
                style: context.textTheme.bodySmall,
              ),
            ),
          SettingsGroupCard(
            children: [
              for (final button in available)
                ListTile(
                  leading: Icon(button.icon),
                  title: Text(button.toLocale(context)),
                  enabled: !full || button.besideSeekBar,
                  trailing: const Icon(FluentIcons.add_circle_24_regular),
                  onTap: () => add(button),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton(
              onPressed: () => names.save(kDefaultReaderToolbar),
              child: Text(context.l10n.resetToDefault),
            ),
          ),
        ],
      ],
    );
  }
}

/// The toolbar as it will look over a page.
class ReaderToolbarPreview extends StatelessWidget {
  const ReaderToolbarPreview({
    super.key,
    required this.buttons,
    this.compact = false,
  });

  final List<ReaderToolbarButton> buttons;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    Widget capsule(List<ReaderToolbarButton> buttons) => DecoratedBox(
      decoration: const ShapeDecoration(
        color: ReaderOverlayColors.toolbarPreviewSurface,
        shape: StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final button in buttons)
            SizedBox.square(
              dimension: 40,
              child: Icon(button.icon, size: 20, color: OnImage.text),
            ),
        ],
      ),
    );
    final row = [
      for (final button in buttons)
        if (!button.besideSeekBar) button,
    ];
    final ends = compact
        ? row
        : [
            for (final button in buttons)
              if (button.besideSeekBar) button,
          ];
    final leading = compact
        ? row.first
        : ends
              .where((b) => b == ReaderToolbarButton.previousChapter)
              .firstOrNull;
    final trailing = compact
        ? row.last
        : ends.where((b) => b == ReaderToolbarButton.nextChapter).firstOrNull;

    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ReaderOverlayColors.toolbarPreviewPage,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 40, 12, 12),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 320,
                child: Column(
                  children: [
                    if (!compact) ...[
                      Row(
                        mainAxisAlignment: row.length == 1
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.spaceBetween,
                        children: [
                          if (row.length > 1) capsule([row.first]),
                          if (row.length > 2)
                            capsule(row.sublist(1, row.length - 1)),
                          capsule([row.last]),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        if (leading != null) capsule([leading]),
                        const Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12),
                            child: LinearProgressIndicator(
                              value: .35,
                              minHeight: 4,
                              color: ReaderOverlayColors.seekBarAccent,
                              backgroundColor:
                                  ReaderOverlayColors.toolbarPreviewSurface,
                              borderRadius: BorderRadius.all(
                                Radius.circular(2),
                              ),
                            ),
                          ),
                        ),
                        if (trailing != null) capsule([trailing]),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
