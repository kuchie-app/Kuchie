// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../constants/enum.dart';
import '../../../../constants/urls.dart';
import '../../../../global_providers/global_providers.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/launch_url_in_web.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../widgets/compact_switch.dart';
import '../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/ios/apple_page_title.dart';
import '../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../widgets/kuchie_logo.dart';
import '../../../../widgets/web_selection_area.dart';
import '../../../about/presentation/about/about_screen.dart';
import '../../../account/data/account_providers.dart';
import '../../../account/presentation/sign_out_action.dart';
import '../../../auth/data/auth_session_status.dart';
import '../../../auth/data/auth_state.dart';
import '../../../library/presentation/category/edit_category_screen.dart';
import '../../../local_collection/data/local_collection_platform.dart';
import '../../../local_collection/presentation/local_settings.dart';
import '../../../local_collection/presentation/local_ui.dart';
import '../../../manga_book/presentation/downloads/downloads_screen.dart';
import '../../../offline/data/server_reachability.dart';
import '../../../quick_open/presentation/unified_search/desktop_search_field.dart';
import '../../../quick_open/presentation/unified_search/phone_search_view.dart';
import '../../../quick_open/presentation/unified_search/unified_search_providers.dart';
import '../../../security/security_settings_screen.dart';
import '../../../sync/presentation/sync_settings_screen.dart';
import '../../../tracking/presentation/settings/tracking_settings_screen.dart';
import '../../data/server_connection/server_port.dart';
import '../../data/server_connection/server_url.dart';
import '../../widgets/settings_group_card/settings_group_card.dart';
import '../appearance/appearance_screen.dart';
import '../backup/backup_screen.dart';
import '../browse/browse_settings_screen.dart';
import '../connection/connection_status.dart';
import '../general/general_screen.dart';
import '../incognito/incognito_mode.dart';
import '../library/library_settings_screen.dart';
import '../library/widgets/persistent_search_bar/persistent_search_bar.dart';
import '../reader/reader_settings_screen.dart';
import '../settings/settings_screen.dart';
import 'more_split_view.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authType = ref.watch(authTypeKeyProvider);
    final account = ref.watch(currentAccountProvider);
    final showAccount = ref.watch(showAccountEntryProvider);
    final hasStoredCredentials = ref.watch(hasStoredCredentialsProvider);
    final incognito = ref.watch(incognitoModeProvider);
    final phone = context.windowSizeClass == WindowSizeClass.compact;
    final compactIOS = supportsAppleGlass(context);
    final persistentBox =
        phone && ref.watch(libraryPersistentSearchBarProvider).ifNull();
    final topBar = showsMergedTopBar(context);
    const chevron = SettingsChevron();
    // Rounded groups, as iOS Settings draws them.
    Widget group(List<Widget> rows) => SettingsGroupCard(children: rows);

    // On iOS each row has Settings' coloured icon.
    final ios = settingsUseIOSGroups(context);
    Widget routeRow(
      IconData icon,
      String title,
      VoidCallback open, {
      IconData? filled,
      Color? tint,
      Widget? page,
    }) => SettingsGroupRow(
      icon: ios && tint != null ? (filled ?? icon) : icon,
      tint: ios ? tint : null,
      title: title,
      trailing: chevron,
      // On a wide screen the row whose page is open beside the list.
      selected: MoreSplitScope.selected(context, title),
      onTap: page == null
          ? () {
              markMoreRow(context, title);
              open();
            }
          : () => openMorePage(context, title, page: page, otherwise: open),
    );

    final search = DesktopSearchField(
      query: ref.watch(unifiedSearchQueryProvider),
      onChanged: (value) =>
          ref.read(unifiedSearchQueryProvider.notifier).state = value,
      onNavigate: () =>
          ref.read(unifiedSearchQueryProvider.notifier).state = '',
    );

    Widget accountSection() {
      final host = formatServerHost(
        ref.watch(serverUrlProvider),
        ref.watch(serverPortProvider),
        ref.watch(serverPortToggleProvider).ifNull(),
      );
      final statusLabel = switch (connectionAuthStatus(
        ref.watch(authTypeKeyProvider),
        ref.watch(needsReauthProvider) ||
            ((authType ?? AuthType.none) != AuthType.none &&
                !ref.watch(hasStoredCredentialsProvider)),
      )) {
        ConnectionAuthStatus.signedIn => context.l10n.connectionAuthSignedIn,
        ConnectionAuthStatus.noAuth => context.l10n.connectionAuthNone,
        ConnectionAuthStatus.signInNeeded =>
          context.l10n.connectionAuthSignInNeeded,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compactIOS)
            SettingsGroupHeading(
              label: context.l10n.accountTitle,
              first: context.usesDesktopShell,
            ),
          group([
            if (showAccount)
              SettingsGroupRow(
                icon: ios
                    ? FluentIcons.person_24_filled
                    : FluentIcons.person_24_regular,
                tint: ios ? SettingsTint.gray : null,
                title: account?.username ?? context.l10n.accountTitle,
                subtitle: compactIOS
                    ? statusLabel
                    : (host.isEmpty ? null : host),
                trailing: chevron,
                onTap: () => const ConnectionRoute().push(context),
              )
            else
              SettingsGroupRow(
                icon: ios
                    ? FluentIcons.server_24_filled
                    : FluentIcons.server_24_regular,
                tint: ios ? SettingsTint.gray : null,
                title: compactIOS || host.isEmpty
                    ? context.l10n.connection
                    : host,
                subtitle: statusLabel,
                trailing: chevron,
                onTap: () => const ConnectionRoute().push(context),
              ),
            if (showAccount && hasStoredCredentials)
              ListTile(
                leading: Icon(
                  FluentIcons.sign_out_24_regular,
                  color: context.theme.colorScheme.error,
                ),
                title: Text(
                  context.l10n.accountSignOut,
                  style: TextStyle(color: context.theme.colorScheme.error),
                ),
                onTap: () => confirmAndSignOutAccount(context, ref),
              ),
          ]),
        ],
      );
    }

    final settingsRows = [
      if (compactIOS)
        routeRow(
          FluentIcons.options_24_regular,
          context.l10n.general,
          () => const GeneralSettingsRoute().push(context),
          filled: FluentIcons.options_24_filled,
          tint: SettingsTint.gray,
          page: const GeneralScreen(),
        ),
      routeRow(
        FluentIcons.color_24_regular,
        context.l10n.appearance,
        () => const AppearanceSettingsRoute().push(context),
        filled: FluentIcons.color_24_filled,
        tint: SettingsTint.blue,
        page: const AppearanceScreen(),
      ),
      if (compactIOS) ...[
        routeRow(
          FluentIcons.library_24_regular,
          context.l10n.library,
          () => const LibrarySettingsRoute().push(context),
          filled: FluentIcons.library_24_filled,
          tint: SettingsTint.red,
          page: const LibrarySettingsScreen(),
        ),
        routeRow(
          FluentIcons.book_open_24_regular,
          context.l10n.reader,
          () => const ReaderSettingsRoute().push(context),
          filled: FluentIcons.book_open_24_filled,
          tint: SettingsTint.green,
          page: const ReaderSettingsScreen(),
        ),
        if (translationOnThisPlatform) TranslationSettingsRow(tinted: ios),
        // iOS: Kuchie's own Sync page (pause, disconnect, what stays on this
        // iPhone); elsewhere the server's sync.
        routeRow(
          FluentIcons.cloud_sync_24_regular,
          context.l10n.sync,
          supportsLocalCollection
              ? () => openSyncSettings(context)
              : () => const SyncRoute().push(context),
          filled: FluentIcons.cloud_sync_24_filled,
          tint: SettingsTint.cyan,
        ),
        routeRow(
          FluentIcons.arrow_sync_24_regular,
          context.l10n.tracking,
          () => const TrackingSettingsRoute().push(context),
          filled: FluentIcons.arrow_sync_24_filled,
          tint: SettingsTint.orange,
          page: const TrackingSettingsScreen(),
        ),
        routeRow(
          FluentIcons.puzzle_piece_24_regular,
          context.l10n.extensions,
          () => const BrowseSettingsRoute().push(context),
          filled: FluentIcons.puzzle_piece_24_filled,
          tint: SettingsTint.purple,
          page: const BrowseSettingsScreen(),
        ),
      ] else ...[
        routeRow(
          FluentIcons.tag_24_regular,
          context.l10n.categories,
          () => const EditCategoriesRoute().push(context),
          page: const EditCategoryScreen(),
        ),
        if (translationOnThisPlatform) TranslationSettingsRow(tinted: ios),
        // An iPad, or an iPhone without glass, has no other way to pause or
        // disconnect.
        if (supportsLocalCollection)
          routeRow(
            FluentIcons.cloud_sync_24_regular,
            context.l10n.sync,
            () => openSyncSettings(context),
            filled: FluentIcons.cloud_sync_24_filled,
            tint: SettingsTint.cyan,
          ),
      ],
      routeRow(
        FluentIcons.arrow_counterclockwise_24_regular,
        context.l10n.backup,
        () => const BackupRoute().push(context),
        filled: FluentIcons.arrow_counterclockwise_24_filled,
        tint: SettingsTint.indigo,
        page: const BackupScreen(),
      ),
      routeRow(
        FluentIcons.shield_lock_24_regular,
        context.l10n.securityAndPrivacy,
        () => openSecuritySettings(context),
        filled: FluentIcons.shield_lock_24_filled,
        tint: SettingsTint.blue,
      ),
    ];
    final activityRows = [
      routeRow(
        FluentIcons.data_trending_24_regular,
        context.l10n.readingInsights,
        () => openReadingInsights(context),
        filled: FluentIcons.data_trending_24_filled,
        tint: SettingsTint.pink,
      ),
      routeRow(
        FluentIcons.arrow_download_24_regular,
        context.l10n.downloads,
        () => const MoreDownloadsRoute().push(context),
        filled: FluentIcons.arrow_download_24_filled,
        tint: SettingsTint.teal,
        page: const DownloadsScreen(),
      ),
    ];
    final appRows = [
      // Server, network and data settings; Local keeps these under General.
      routeRow(
        FluentIcons.settings_24_regular,
        context.l10n.settings,
        () => const SettingsRoute().push(context),
        filled: FluentIcons.settings_24_filled,
        tint: SettingsTint.gray,
        page: const SettingsScreen(),
      ),
      routeRow(
        FluentIcons.share_ios_24_regular,
        context.l10n.share,
        () => SharePlus.instance.share(
          ShareParams(uri: Uri.parse(KuchieLinks.website), title: 'Kuchie'),
        ),
        filled: FluentIcons.share_ios_24_filled,
        tint: SettingsTint.blue,
      ),
      routeRow(
        FluentIcons.question_circle_24_regular,
        context.l10n.help,
        () => launchUrlInWeb(
          context,
          KuchieLinks.community,
          ref.read(toastProvider),
        ),
        filled: FluentIcons.question_circle_24_filled,
        tint: SettingsTint.orange,
      ),
      routeRow(
        FluentIcons.chat_multiple_24_regular,
        localText(context, 'Feedback & forum', 'Masukan & forum'),
        () => launchUrlInWeb(
          context,
          KuchieLinks.community,
          ref.read(toastProvider),
        ),
        filled: FluentIcons.chat_multiple_24_filled,
        tint: SettingsTint.indigo,
      ),
      routeRow(
        FluentIcons.info_24_regular,
        context.l10n.about,
        () => const AboutRoute().push(context),
        filled: FluentIcons.info_24_filled,
        tint: SettingsTint.gray,
        page: const AboutScreen(),
      ),
    ];

    final scaffold = ScrollUnderScaffold(
      appBar: topBar
          ? null
          : AppBar(
              // A large title on the left, like the other tabs.
              centerTitle: ApplePageTitle.centered(context),
              title: context.usesDesktopShell
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: search,
                      ),
                    )
                  : ApplePageTitle(
                      context.l10n.more,
                      onCloud:
                          compactIOS && !ref.watch(serverUnreachableProvider)
                          ? () => openSyncSettings(context)
                          : null,
                    ),
              bottom: persistentBox
                  ? const PhoneSearchBoxBottom(origin: PhoneSearchOrigin.plain)
                  : null,
              actions: [
                if (phone && !persistentBox)
                  const PhoneSearchEntry(origin: PhoneSearchOrigin.plain),
              ],
            ),
      body: Builder(
        builder: (context) => WebSelectionArea(
          child: Center(
            child: ConstrainedBox(
              constraints: settingsPageConstraints(context),
              child: ListView(
                padding: compactIOS
                    ? EdgeInsets.fromLTRB(
                        0,
                        MediaQuery.paddingOf(context).top + 8,
                        0,
                        MediaQuery.paddingOf(context).bottom + 16,
                      )
                    : null,
                children: [
                  if (!compactIOS && !context.usesDesktopShell) ...[
                    KuchieLogo(size: context.height * .2),
                  ],
                  // The server connection lives in Sync; only a signed-in
                  // account on a multi-user server shows here.
                  if (showAccount) accountSection(),
                  if (compactIOS)
                    const SizedBox(height: 16)
                  else
                    SettingsGroupHeading(label: context.l10n.library),
                  // The same order as the Local collection's More tab, so both
                  // collections read alike.
                  group([
                    SettingsGroupRow(
                      icon: ios
                          ? FluentIcons.incognito_24_filled
                          : FluentIcons.incognito_24_regular,
                      tint: ios ? SettingsTint.darkGray : null,
                      title: context.l10n.incognitoMode,
                      subtitle: context.l10n.incognitoModeDescription,
                      trailing: CompactSwitch(
                        value: incognito,
                        onChanged: (value) =>
                            ref.read(incognitoModeProvider.notifier).set(value),
                      ),
                      onTap: () => ref
                          .read(incognitoModeProvider.notifier)
                          .set(!incognito),
                    ),
                    if (!compactIOS) ...[...settingsRows, ...activityRows],
                  ]),
                  if (compactIOS) ...[
                    const SizedBox(height: 16),
                    group(settingsRows),
                    const SizedBox(height: 16),
                    group(activityRows),
                  ],
                  const SizedBox(height: 16),
                  group(appRows),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return topBar
        ? TopBarSlot(
            content: desktopSearchSlotContent(
              search: search,
              actions: const [],
            ),
            minWidth: searchTopBarSlotMinWidth(0),
            child: scaffold,
          )
        : scaffold;
  }
}
