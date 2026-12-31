// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_theme.dart';
import '../../../../utils/device_name.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/platform/refresh_rate.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/settings_list_view.dart';
import '../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../app_icon/data/apple_app_icon.dart';
import '../../../app_icon/presentation/app_icon_settings_tile.dart';
import '../../search/settings_search_registry.dart';
import '../../widgets/app_theme_mode_tile/app_theme_mode_tile.dart';
import '../../widgets/settings_group_card/settings_group_card.dart';
import '../general/widgets/force_portrait_tile.dart';
import 'widgets/animations/animations_tile.dart';
import 'widgets/app_theme_selector/app_theme_providers.dart';
import 'widgets/app_theme_selector/app_theme_selector.dart';
import 'widgets/date_format/date_format_tiles.dart';
import 'widgets/download_island/download_island_preference.dart';
import 'widgets/download_island/download_island_settings_tile.dart';
import 'widgets/grid_cover_width_slider/grid_cover_width_slider.dart';
import 'widgets/is_true_black/is_true_black_tile.dart';
import 'widgets/liquid_glass/liquid_glass_tile.dart';
import 'widgets/reading_widget/reading_widget_settings_tile.dart';
import 'widgets/refresh_rate/highest_refresh_rate_tile.dart';

class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(context, ref) {
    final themeMode = ref.watch(appThemeModeProvider);
    final theme = ref.watch(appThemeKeyProvider);
    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.appearance);
    final scaffold = ScrollUnderScaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: SettingsHighlightScope(
        child: Center(
          child: ConstrainedBox(
            constraints: settingsPageConstraints(context),
            child: SettingsListView(
              padding: settingsPagePadding(context),
              children: [
                SettingsGroupHeading(
                  label: context.l10n.appThemeTitle,
                  first: true,
                ),
                SettingsGroupCard(
                  children: [
                    // The themes first, as the mockup and iOS show a picker
                    // above the rows that set it up.
                    const SettingsHighlightTarget(
                      id: 'theme',
                      child: ThemeSelector(),
                    ),
                    const SettingsHighlightTarget(
                      id: 'appThemeMode',
                      child: AppThemeModeTile(),
                    ),
                    if (theme == AppTheme.custom)
                      const SettingsHighlightTarget(
                        id: 'customColor',
                        child: CustomColorTile(),
                      ),
                    if (themeMode != ThemeMode.light)
                      const SettingsHighlightTarget(
                        id: 'pureBlack',
                        child: IsTrueBlackTile(),
                      ),
                  ],
                ),
                SettingsGroupHeading(label: context.l10n.display),
                SettingsGroupCard(
                  children: [
                    if (LiquidGlassTile.isIOS)
                      const SettingsHighlightTarget(
                        id: 'liquidGlass',
                        child: LiquidGlassTile(),
                      ),
                    if (AppleAppIcon.supported)
                      const SettingsHighlightTarget(
                        id: 'appIcon',
                        child: AppIconSettingsTile(),
                      ),
                    if (DownloadIslandPreference.isIOS)
                      const SettingsHighlightTarget(
                        id: 'downloadIsland',
                        child: DownloadIslandSettingsTile(),
                      ),
                    if (ReadingWidgetSettingsTile.supported)
                      const SettingsHighlightTarget(
                        id: 'readingWidget',
                        child: ReadingWidgetSettingsTile(),
                      ),
                    // Rotation is how the app looks on a phone, so it sits
                    // with the rest of the display settings.
                    if (canForcePortrait(
                      MediaQuery.sizeOf(context).shortestSide,
                    ))
                      const SettingsHighlightTarget(
                        id: 'lockToPortrait',
                        child: ForcePortraitTile(),
                      ),
                    if (canRaiseRefreshRate)
                      const SettingsHighlightTarget(
                        id: 'highestRefreshRate',
                        child: HighestRefreshRateTile(),
                      ),
                  ],
                ),
                SettingsGroupHeading(label: context.l10n.animations),
                const SettingsGroupCard(
                  children: [
                    SettingsHighlightTarget(
                      id: 'animations',
                      child: AnimationsTile(),
                    ),
                  ],
                ),
                SettingsGroupFooter(deviceText(context.l10n.animationsFooter)),
                SettingsGroupHeading(label: context.l10n.coverGrid),
                const SettingsGroupCard(
                  children: [
                    SettingsHighlightTarget(
                      id: 'mangaGridSize',
                      child: GridCoverWidthSlider(),
                    ),
                  ],
                ),
                SettingsGroupHeading(label: context.l10n.dates),
                const SettingsGroupCard(
                  children: [
                    SettingsHighlightTarget(
                      id: 'dateFormat',
                      child: DateFormatTile(),
                    ),
                    SettingsHighlightTarget(
                      id: 'relativeTimestamps',
                      child: RelativeTimestampsTile(),
                    ),
                  ],
                ),
              ],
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
