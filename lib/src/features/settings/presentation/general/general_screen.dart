// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../routes/navigation.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/platform/platform_runtime.dart';
import '../../../../widgets/app_bottom_sheet.dart';
import '../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/settings_list_view.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../widgets/shell/nav_tabs_preference.dart';
import '../../../local_collection/data/local_collection_platform.dart';
import '../../../local_collection/data/local_collection_providers.dart';
import '../../../local_collection/data/local_library_bridge.dart';
import '../../../local_collection/presentation/local_settings.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../storage/presentation/storage_screen.dart';
import '../../search/settings_search_registry.dart';
import '../../widgets/app_theme_mode_tile/app_theme_mode_tile.dart';
import '../../widgets/settings_group_card/settings_group_card.dart';
import '../appearance/widgets/app_language/app_language_tile.dart';
import '../customize_tabs/customize_tabs_screen.dart';
import '../library/widgets/persistent_search_bar/persistent_search_bar.dart';
import 'quick_search_toggle/quick_search_toggle_tile.dart';

/// Opens General over the current tab, where Local mode has no route for it.
void openGeneralSettings(BuildContext context) => unawaited(
  detailNavigator(
    context,
  ).push(AppPageRoute<void>(builder: (_) => const GeneralScreen())),
);

/// The settings people look for first: language, theme, tabs and storage.
/// Both modes share it.
class GeneralScreen extends ConsumerWidget {
  const GeneralScreen({super.key});

  String _startTabLabel(BuildContext context, AppTab? tab) =>
      tab?.data.label(context) ??
      localText(context, 'Last opened tab', 'Tab terakhir dibuka');

  Future<void> _chooseStartTab(BuildContext context, WidgetRef ref) async {
    final current = ref.read(startTabProvider);
    final chosen = await showAppBottomSheet<(AppTab?,)>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: localText(sheet, 'Default tab', 'Tab awal')),
          for (final tab in [null, ...ref.read(navTabsProvider).visible])
            ListTile(
              title: Text(_startTabLabel(sheet, tab)),
              trailing: tab == current
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, (tab,)),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen case (final tab,)) ref.read(startTabProvider.notifier).set(tab);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = context.windowSizeClass < WindowSizeClass.medium;
    final local = ref.watch(localLibraryActiveProvider);
    final services = local
        ? ref.watch(localCollectionServicesProvider).value
        : null;
    final topBar = pageShowsMergedTopBar(context);
    final colors = context.theme.colorScheme;
    final ios = settingsUseIOSGroups(context);
    final Widget chevron = ios
        ? const SettingsChevron()
        : RowChevron(color: colors.primary);
    final startTab = _startTabLabel(context, ref.watch(startTabProvider));
    // With a server, Advanced is under Settings.
    final advanced = <Widget>[
      if (services != null)
        SettingsGroupRow(
          icon: ios ? FluentIcons.code_24_filled : FluentIcons.code_24_regular,
          tint: ios ? SettingsTint.darkGray : null,
          title: context.l10n.advanced,
          subtitle: ios
              ? null
              : localText(
                  context,
                  'Network, cookies and crash log',
                  'Jaringan, cookie, dan log error',
                ),
          trailing: chevron,
          onTap: () => openLocalAdvancedSettings(context, services),
        ),
    ];
    final title = Text(context.l10n.general);
    final scaffold = ScrollUnderScaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: SettingsHighlightScope(
        child: Center(
          child: ConstrainedBox(
            constraints: settingsPageConstraints(context),
            child: ListTileTheme.merge(
              iconColor: colors.onSurfaceVariant,
              child: SettingsListView(
                padding: settingsPagePadding(context),
                children: [
                  const DesktopPageLeadingGap(16),
                  SettingsGroupCard(
                    children: [
                      SettingsHighlightTarget(
                        id: 'appLanguage',
                        child: AppLanguageTile(
                          tint: ios ? SettingsTint.blue : null,
                        ),
                      ),
                      AppThemeModeTile(
                        icon: ios
                            ? FluentIcons.dark_theme_24_filled
                            : FluentIcons.dark_theme_24_regular,
                        tint: ios ? SettingsTint.darkGray : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SettingsGroupCard(
                    children: [
                      SettingsGroupRow(
                        icon: ios
                            ? FluentIcons.home_24_filled
                            : FluentIcons.home_24_regular,
                        tint: ios ? SettingsTint.orange : null,
                        title: localText(context, 'Default tab', 'Tab awal'),
                        subtitle: ios ? null : startTab,
                        value: ios ? startTab : null,
                        onTap: () => _chooseStartTab(context, ref),
                      ),
                      // Phones only: wide screens show every tab in a rail.
                      if (phone)
                        SettingsGroupRow(
                          icon: ios
                              ? FluentIcons.apps_list_24_filled
                              : FluentIcons.apps_list_24_regular,
                          tint: ios ? SettingsTint.indigo : null,
                          title: context.l10n.customizeTabs,
                          subtitle: ios
                              ? null
                              : context.l10n.customizeTabsSubtitle,
                          trailing: chevron,
                          onTap: () => openCustomizeTabs(context),
                        ),
                    ],
                  ),
                  if (supportsLocalCollection) ...[
                    const SizedBox(height: 16),
                    SettingsGroupCard(
                      children: [
                        SettingsGroupRow(
                          icon: ios
                              ? FluentIcons.storage_24_filled
                              : FluentIcons.storage_24_regular,
                          tint: ios ? SettingsTint.teal : null,
                          title: localText(context, 'Storage', 'Penyimpanan'),
                          subtitle: ios
                              ? null
                              : localText(
                                  context,
                                  'See what takes space and free it',
                                  'Lihat yang memakan ruang dan legakan',
                                ),
                          trailing: chevron,
                          onTap: () => openStorageSettings(context),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  SettingsGroupCard(
                    children: [
                      const SettingsHighlightTarget(
                        id: 'persistentSearchBar',
                        child: PersistentSearchBarTile(),
                      ),
                      // Quick search requires a keyboard shortcut to open.
                      if (isKeyboardRuntime)
                        const SettingsHighlightTarget(
                          id: 'quickSearch',
                          child: QuickSearchToggleTile(),
                        ),
                      if (!ios) ...advanced,
                    ],
                  ),
                  // iOS: Advanced opens a page, so it is a group of its own.
                  if (ios && advanced.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    SettingsGroupCard(children: advanced),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}
