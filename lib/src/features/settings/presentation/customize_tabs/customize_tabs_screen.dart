import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/compact_switch.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../widgets/shell/nav_tabs_preference.dart';
import '../../widgets/settings_group_card/settings_group_card.dart';

/// Opens Customize tabs. [local] hides Downloads, which the on-device
/// collection keeps under More.
///
/// It goes on the detail navigator, like Storage. In Server mode General is a
/// page of the settings shell; pushed on that shell's own navigator, back
/// closed the whole shell and landed on More instead of General.
Future<void> openCustomizeTabs(BuildContext context, {bool local = false}) =>
    detailNavigator(context).push<void>(
      MaterialPageRoute(builder: (_) => CustomizeTabsScreen(local: local)),
    );

/// Arrange the bottom tabs like Tachimanga: a live preview, a Labels switch,
/// and the tabs to show, dragged into order. More always stays.
class CustomizeTabsScreen extends ConsumerWidget {
  const CustomizeTabsScreen({super.key, this.local = false});

  final bool local;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(navTabsProvider);
    final notifier = ref.read(navTabsProvider.notifier);
    final order = [
      for (final tab in tabs.order)
        if (!local || tab.localSection != null) tab,
    ];
    final shown = local ? tabs.visibleLocal : tabs.visible;
    final cs = context.theme.colorScheme;
    final ios = settingsUseIOSGroups(context);
    final labelsSwitch = CompactSwitchListTile(
      secondary: ios ? null : const Icon(FluentIcons.text_font_24_regular),
      title: Text(context.l10n.customizeTabsLabels),
      subtitle: Text(context.l10n.customizeTabsLabelsSubtitle),
      value: tabs.labels,
      onChanged: notifier.setLabels,
    );
    final tabList = ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) {
        final arranged = [...order];
        arranged.insert(to, arranged.removeAt(from));
        notifier.arrange(arranged);
      },
      children: [
        for (final (index, tab) in order.indexed)
          if (ios)
            // iOS: a check circle, the name, the three-line handle, with a
            // hairline between rows as in a Settings group.
            Column(
              key: ValueKey(tab),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (index > 0)
                  Divider(
                    height: .5,
                    thickness: .5,
                    indent: 56,
                    color: cs.onSurface.withValues(alpha: .14),
                  ),
                ListTile(
                  leading: Icon(
                    shown.contains(tab)
                        ? FluentIcons.checkmark_circle_24_filled
                        : FluentIcons.circle_24_regular,
                    color: tab == AppTab.more
                        ? cs.primary.withValues(alpha: .4)
                        : shown.contains(tab)
                        ? cs.primary
                        : cs.onSurfaceVariant,
                  ),
                  title: Text(tab.data.label(context)),
                  onTap: tab == AppTab.more
                      ? null
                      : () => notifier.setVisible(tab, !shown.contains(tab)),
                  trailing: ReorderableDragStartListener(
                    index: index,
                    child: Icon(
                      FluentIcons.re_order_24_regular,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          else
            ListTile(
              key: ValueKey(tab),
              leading: Checkbox(
                value: shown.contains(tab),
                onChanged: tab == AppTab.more
                    ? null
                    : (on) => notifier.setVisible(tab, on ?? false),
              ),
              title: Text(tab.data.label(context)),
              trailing: ReorderableDragStartListener(
                index: index,
                child: const Icon(
                  FluentIcons.re_order_dots_vertical_24_regular,
                ),
              ),
            ),
      ],
    );
    return Scaffold(
      appBar: detailNavigationAppBar(
        context,
        title: Text(context.l10n.customizeTabs),
        actions: [
          TextButton(
            onPressed: notifier.reset,
            child: Text(context.l10n.reset),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        children: [
          // Preview of the bar as it will look.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                children: [
                  for (final tab in shown)
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(tab.data.icon, size: 22),
                          if (tabs.labels) ...[
                            const SizedBox(height: 3),
                            Text(
                              tab.data.label(context),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.labelSmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (ios) ...[
            SettingsGroupCard(children: [labelsSwitch]),
            const SizedBox(height: 24),
            SettingsGroupCard(children: [tabList]),
          ] else ...[
            labelsSwitch,
            const Divider(height: 16),
            tabList,
          ],
        ],
      ),
    );
  }
}
