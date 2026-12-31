import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pub_semver/pub_semver.dart';

import '../../../constants/db_keys.dart';
import '../../../constants/urls.dart';
import '../../../global_providers/global_providers.dart';
import '../../../global_providers/package_info.dart';
import '../../../l10n/shown_names.dart';
import '../../../routes/navigation.dart';
import '../../../routes/router_config.dart';
import '../../../utils/device_name.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/launch_url_in_web.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/compact_switch.dart';
import '../../../widgets/desktop/desktop_page_frame.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/emoticons.dart';
import '../../../widgets/faq_card.dart';
import '../../../widgets/ios/apple_glass_capability.dart';
import '../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../widgets/kuchie_character_motion.dart';
import '../../../widgets/kuchie_logo.dart';
import '../../../widgets/server_image.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../about/data/about_repository.dart';
import '../../about/presentation/about/widget/app_update_dialog.dart';
import '../../browse_center/presentation/extension/controller/extension_controller.dart';
import '../../browse_center/presentation/source/controller/source_controller.dart';
import '../../library/domain/category/category_model.dart';
import '../../library/presentation/category/controller/edit_category_controller.dart';
import '../../library/presentation/library/controller/library_controller.dart';
import '../../security/security_settings_screen.dart';
import '../../settings/data/backup/mihon_backup_codec.dart';
import '../../settings/presentation/advanced/copy_crash_log_tile.dart';
import '../../settings/presentation/backup/widgets/mihon_backup/mihon_backup_section.dart';
import '../../settings/presentation/browse/widgets/show_nsfw_switch/show_nsfw_switch.dart';
import '../../settings/presentation/downloads/widgets/download_ahead_settings.dart';
import '../../settings/presentation/downloads/widgets/downloads_overview.dart';
import '../../settings/presentation/library/widgets/behavior/library_behavior_settings.dart';
import '../../settings/presentation/library/widgets/default_category_tile.dart';
import '../../settings/presentation/library/widgets/library_display/library_display_settings.dart';
import '../../settings/presentation/library/widgets/refresh_chapters_from_source_tile/refresh_chapters_from_source_tile.dart';
import '../../settings/presentation/library/widgets/refresh_library_covers_tile.dart';
import '../../settings/presentation/library/widgets/series_page/series_page_settings.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../settings/widgets/settings_hero/settings_hero_card.dart';
import '../../settings/widgets/webui_switch_tile.dart';
import '../../storage/data/app_storage.dart';
import '../../sync/controller/sync_engine_provider.dart';
import '../data/local_backups.dart';
import '../data/local_catalog.dart';
import '../data/local_collection_services.dart';
import '../data/local_data_eraser.dart';
import '../data/local_download_queue.dart';
import '../data/local_history_bridge.dart';
import '../data/local_library_bridge.dart';
import '../data/local_mihon_backup.dart';
import '../data/local_network_settings.dart';
import '../data/local_preferences.dart';
import '../data/local_reading_stats.dart';
import '../data/local_sources.dart';
import '../data/local_updates_bridge.dart';
import 'local_ui.dart';

const _chevron = SettingsChevron();

/// Settings confirmations use snack bars, like the rest of the Local
/// collection.
void _notify(BuildContext context, String message) => ProviderScope.containerOf(
  context,
  listen: false,
).read(toastProvider)?.show(message);

// Pages open over the tab bar: it belongs to More's own screen only.
void _push(BuildContext context, Widget page) => unawaited(
  detailNavigator(context).push(AppPageRoute<void>(builder: (_) => page)),
);

void openLocalLibrarySettings(
  BuildContext context, {
  required VoidCallback onEditCategories,
}) => _push(context, _LocalLibrarySettings(onEditCategories: onEditCategories));

void openLocalDownloadSettings(BuildContext context) =>
    _push(context, const _LocalDownloadSettings());

/// Titles with chapters saved on this iPhone, newest download first. A
/// chapter's folder is last modified when its final page is written.
Future<List<({LocalSeries book, DateTime? savedAt})>>
localSavedTitlesNewestFirst(LocalCatalog catalog) async {
  final saved = <({LocalSeries book, DateTime? savedAt})>[];
  for (final book in await catalog.list()) {
    if (book.chapters.isEmpty) continue;
    DateTime? newest;
    for (final chapter in book.chapters) {
      final folder = chapter.pages.firstOrNull?.parent;
      if (folder == null) continue;
      try {
        final modified = (await folder.stat()).modified;
        if (newest == null || modified.isAfter(newest)) newest = modified;
      } on FileSystemException {
        // Removed while measuring.
      }
    }
    saved.add((book: book, savedAt: newest));
  }
  saved.sort((a, b) {
    final left = a.savedAt;
    final right = b.savedAt;
    if (left == null || right == null) {
      return left == null ? (right == null ? 0 : 1) : -1;
    }
    return right.compareTo(left);
  });
  return saved;
}

void openLocalBrowseSettings(
  BuildContext context,
  LocalCollectionServices services,
) => _push(context, _LocalBrowseSettings(services: services));

class _LocalLibrarySettings extends ConsumerWidget {
  const _LocalLibrarySettings({required this.onEditCategories});

  final VoidCallback onEditCategories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = LocalPreferences.instance;
    unawaited(preferences.load());
    final mode =
        ref.watch(libraryDisplayModeProvider) ??
        DBKeys.libraryDisplayMode.initial;
    // Unset follows the library's own default: the glass tab bar shows
    // counts beside each name.
    final showCounts =
        ref.watch(categoryNumberOfItemsProvider) ?? supportsAppleGlass(context);
    return SettingsListPage(
      title: context.l10n.library,
      children: [
        SettingsGroupHeading(label: context.l10n.categories, first: true),
        SettingsGroupCard(
          children: [
            SettingsGroupRow(
              icon: FluentIcons.tag_24_regular,
              title: localText(context, 'Edit categories', 'Ubah kategori'),
              trailing: _chevron,
              onTap: onEditCategories,
            ),
            const DefaultCategoryTile(icon: FluentIcons.radio_button_24_filled),
            // The library screen reads these, in Local as in Server mode.
            SettingsGroupRow(
              icon: FluentIcons.number_symbol_24_regular,
              title: context.l10n.categoryNumberOfItems,
              trailing: CompactSwitch(
                value: showCounts,
                onChanged: ref
                    .read(categoryNumberOfItemsProvider.notifier)
                    .update,
              ),
              onTap: () => ref
                  .read(categoryNumberOfItemsProvider.notifier)
                  .update(!showCounts),
            ),
          ],
        ),
        SettingsGroupHeading(label: context.l10n.display),
        SettingsGroupCard(children: libraryDisplayTiles(mode, icons: true)),
        SettingsGroupHeading(label: localText(context, 'Update', 'Pembaruan')),
        ListenableBuilder(
          listenable: preferences.updates,
          builder: (context, _) => SettingsGroupCard(
            children: [
              _LocalSkipUpdatingRow(preferences: preferences),
              _LocalExcludedCategoriesRow(preferences: preferences),
              const RefreshChaptersFromSourceTile(
                icon: FluentIcons.arrow_clockwise_24_regular,
              ),
              CompactSwitchListTile(
                controlAffinity: ListTileControlAffinity.trailing,
                secondary: settingsLeading(
                  context,
                  Icon(
                    FluentIcons.document_search_24_regular,
                    color: context.theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                title: Text(context.l10n.automaticallyRefreshMetadata),
                subtitle: Text(
                  context.l10n.automaticallyRefreshMetadataSubtitle,
                ),
                value: preferences.refreshMetadata.value,
                onChanged: preferences.setRefreshMetadata,
              ),
              const RefreshLibraryCoversTile(
                icon: FluentIcons.image_arrow_counterclockwise_24_regular,
              ),
            ],
          ),
        ),
        const SeriesPageSettings(),
        const LibraryBehaviorSettings(),
      ],
    );
  }
}

/// Which titles a Local update check leaves out. Local titles carry no
/// publishing status, so "completed" is not offered here.
class _LocalSkipUpdatingRow extends StatelessWidget {
  const _LocalSkipUpdatingRow({required this.preferences});

  final LocalPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final skipped = [
      if (preferences.skipUpdatingUnread.value) context.l10n.withUnreadChapter,
      if (preferences.skipUpdatingNotStarted.value)
        context.l10n.thatHaventBeenStarted,
    ];
    return SettingsGroupRow(
      icon: FluentIcons.filter_24_regular,
      title: context.l10n.skipUpdatingEntries,
      value: skipped.isEmpty ? context.l10n.none : skipped.join(', '),
      onTap: () => showAppBottomSheet<void>(
        context: context,
        builder: (sheet) => ListenableBuilder(
          listenable: preferences.updates,
          builder: (sheet, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetHeader(title: sheet.l10n.skipUpdatingEntries),
              CheckboxListTile(
                title: Text(sheet.l10n.withUnreadChapter),
                value: preferences.skipUpdatingUnread.value,
                onChanged: (on) =>
                    preferences.setSkipUpdatingUnread(on ?? false),
              ),
              CheckboxListTile(
                title: Text(sheet.l10n.thatHaventBeenStarted),
                value: preferences.skipUpdatingNotStarted.value,
                onChanged: (on) =>
                    preferences.setSkipUpdatingNotStarted(on ?? false),
              ),
              SizedBox(height: MediaQuery.paddingOf(sheet).bottom + 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Categories a Local update check leaves out. Titles in no category stay
/// in, so the Default category is not listed.
class _LocalExcludedCategoriesRow extends ConsumerWidget {
  const _LocalExcludedCategoriesRow({required this.preferences});

  final LocalPreferences preferences;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = [
      for (final category
          in ref.watch(categoryControllerProvider).value ??
              const <CategoryDto>[])
        if (category.id != 0) category.name,
    ];
    final excluded = preferences.updateExcludedCategories.value
        .where(names.contains)
        .toList();
    return SettingsGroupRow(
      icon: FluentIcons.prohibited_24_regular,
      title: context.l10n.excludedCategories,
      value: excluded.isEmpty ? context.l10n.none : excluded.join(', '),
      onTap: () => showAppBottomSheet<void>(
        context: context,
        builder: (sheet) => ListenableBuilder(
          listenable: preferences.updates,
          builder: (sheet, _) {
            final current = preferences.updateExcludedCategories.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSheetHeader(title: sheet.l10n.excludedCategories),
                if (names.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(sheet.l10n.noCategoriesFound),
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final name in names)
                        CheckboxListTile(
                          title: Text(name),
                          value: current.contains(name),
                          onChanged: (on) =>
                              preferences.setUpdateExcludedCategories(
                                on ?? false
                                    ? {...current, name}
                                    : ({...current}..remove(name)),
                              ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: MediaQuery.paddingOf(sheet).bottom + 8),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// How Local downloads behave: how many at once, whether they continue in the
/// background, and whether read chapters are removed.
class _LocalDownloadSettings extends StatelessWidget {
  const _LocalDownloadSettings();

  Future<void> _chooseConcurrency(BuildContext context) async {
    final preferences = LocalPreferences.instance;
    final chosen = await pickDownloadConcurrency(
      context,
      current: preferences.downloadConcurrency.value,
      max: LocalDownloadQueue.maxConcurrency,
      note: localText(
        context,
        'Some sources slow down or block many requests at once.',
        'Beberapa sumber melambat atau memblokir terlalu banyak permintaan '
            'sekaligus.',
      ),
    );
    if (chosen != null) await preferences.setDownloadConcurrency(chosen);
  }

  Future<void> _chooseBackground(BuildContext context) async {
    final preferences = LocalPreferences.instance;
    final chosen = await pickBackgroundDownloads(
      context,
      current: preferences.backgroundDownloads.value,
    );
    if (chosen != null) await preferences.setBackgroundDownloads(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final preferences = LocalPreferences.instance;
    unawaited(preferences.load());
    return SettingsListPage(
      title: localText(context, 'Download settings', 'Setelan unduhan'),
      actions: [downloadSettingsHelpButton(context, server: false)],
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([
            preferences.downloadConcurrency,
            preferences.backgroundDownloads,
            preferences.deleteAfterReading,
          ]),
          builder: (context, _) => SettingsGroupCard(
            children: [
              SettingsGroupRow(
                icon: FluentIcons.flash_24_regular,
                title: localText(
                  context,
                  'Concurrent downloads',
                  'Unduhan bersamaan',
                ),
                subtitle: '${preferences.downloadConcurrency.value}',
                trailing: _chevron,
                onTap: () => _chooseConcurrency(context),
              ),
              SettingsGroupRow(
                icon: FluentIcons.arrow_sync_24_regular,
                title: localText(
                  context,
                  'Background Download',
                  'Unduh di Latar Belakang',
                ),
                subtitle: preferences.backgroundDownloads.value
                    ? localText(context, 'Enable', 'Aktif')
                    : localText(context, 'Disable', 'Nonaktif'),
                trailing: _chevron,
                onTap: () => _chooseBackground(context),
              ),
              SettingsGroupRow(
                icon: FluentIcons.delete_24_regular,
                title: localText(
                  context,
                  'Delete download after reading',
                  'Hapus unduhan setelah dibaca',
                ),
                trailing: CompactSwitch(
                  value: preferences.deleteAfterReading.value,
                  onChanged: preferences.setDeleteAfterReading,
                ),
                onTap: () => preferences.setDeleteAfterReading(
                  !preferences.deleteAfterReading.value,
                ),
              ),
            ],
          ),
        ),
        SettingsGroupHeading(label: context.l10n.autoDownload),
        _LocalAutoDownloadCard(preferences: preferences),
        const DownloadAheadSettings(),
      ],
    );
  }
}

/// Saves new chapters an update check finds, with the same choices as a
/// server's auto-download.
class _LocalAutoDownloadCard extends ConsumerWidget {
  const _LocalAutoDownloadCard({required this.preferences});

  final LocalPreferences preferences;

  static const _limits = [0, 1, 2, 3, 5, 10, 20];

  String _limitText(BuildContext context, int value) => value == 0
      ? localText(context, 'No limit', 'Tanpa batas')
      : context.l10n.nChapters(value);

  Future<void> _chooseLimit(BuildContext context) async {
    final chosen = await showAppBottomSheet<int>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: sheet.l10n.chapterDownloadLimit),
          for (final value in _limits)
            ListTile(
              title: Text(_limitText(sheet, value)),
              trailing: preferences.autoDownloadLimit.value == value
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, value),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen != null) await preferences.setAutoDownloadLimit(chosen);
  }

  void _chooseCategories(BuildContext context, Map<String, String> names) =>
      showAppBottomSheet<void>(
        context: context,
        builder: (sheet) => ListenableBuilder(
          listenable: preferences.autoDownload,
          builder: (sheet, _) {
            final current = preferences.autoDownloadCategories.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSheetHeader(title: sheet.l10n.autoDownloadCategories),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final MapEntry(key: name, value: label)
                          in names.entries)
                        CheckboxListTile(
                          title: Text(label),
                          value: current.contains(name),
                          onChanged: (on) =>
                              preferences.setAutoDownloadCategories(
                                on ?? false
                                    ? {...current, name}
                                    : ({...current}..remove(name)),
                              ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: MediaQuery.paddingOf(sheet).bottom + 8),
              ],
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Category name → label; Default is the empty name.
    final categories =
        ref.watch(categoryControllerProvider).value ?? const <CategoryDto>[];
    final names = {
      LocalPreferences.defaultCategoryKey:
          categories.firstWhereOrNull((c) => c.id == 0)?.name ?? 'Default',
      for (final category in categories)
        if (category.id != 0) category.name: category.name,
    };
    return ListenableBuilder(
      listenable: preferences.autoDownload,
      builder: (context, _) {
        final on = preferences.autoDownloadNew.value;
        final wanted = [
          for (final MapEntry(key: name, value: label) in names.entries)
            if (preferences.autoDownloadCategories.value.contains(name)) label,
        ];
        return SettingsGroupCard(
          children: [
            SettingsGroupRow(
              icon: FluentIcons.arrow_download_24_regular,
              title: l10n.autoDownloadNewChapters,
              subtitle: localText(
                context,
                'When checking for updates',
                'Saat memeriksa pembaruan',
              ),
              trailing: CompactSwitch(
                value: on,
                onChanged: preferences.setAutoDownloadNew,
              ),
              onTap: () => preferences.setAutoDownloadNew(!on),
            ),
            if (on) ...[
              SettingsGroupRow(
                icon: FluentIcons.book_open_24_regular,
                title: l10n.excludeEntryWithUnreadChapters,
                trailing: CompactSwitch(
                  value: preferences.autoDownloadSkipUnread.value,
                  onChanged: preferences.setAutoDownloadSkipUnread,
                ),
                onTap: () => preferences.setAutoDownloadSkipUnread(
                  !preferences.autoDownloadSkipUnread.value,
                ),
              ),
              SettingsGroupRow(
                icon: FluentIcons.tag_24_regular,
                title: l10n.autoDownloadCategories,
                subtitle: wanted.isEmpty ? l10n.all : wanted.join(', '),
                trailing: _chevron,
                onTap: () => _chooseCategories(context, names),
              ),
              SettingsGroupRow(
                icon: FluentIcons.number_symbol_24_regular,
                title: l10n.chapterDownloadLimit,
                subtitle: _limitText(
                  context,
                  preferences.autoDownloadLimit.value,
                ),
                trailing: _chevron,
                onTap: () => _chooseLimit(context),
              ),
            ],
          ],
        );
      },
    );
  }
}

void openLocalAdvancedSettings(
  BuildContext context,
  LocalCollectionServices services,
) => _push(context, _LocalAdvancedSettings(services: services));

void openLocalAbout(BuildContext context) =>
    _push(context, const _LocalAbout());

class _LocalBrowseSettings extends StatelessWidget {
  const _LocalBrowseSettings({required this.services});

  final LocalCollectionServices services;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsListPage(
      title: l10n.extensions,
      children: [
        SettingsGroupCard(
          children: [
            SettingsGroupRow(
              icon: FluentIcons.puzzle_piece_24_regular,
              title: l10n.extensionStores,
              trailing: _chevron,
              onTap: () => const ExtensionStoreRoute().push(context),
            ),
            SettingsGroupRow(
              icon: FluentIcons.settings_24_regular,
              title: localText(context, 'Source settings', 'Pengaturan sumber'),
              trailing: _chevron,
              onTap: () => _push(
                context,
                _LocalSourceSettingsList(sources: services.sources),
              ),
            ),
            // The same switch as Server mode: Browse follows this one.
            const ShowNSFWTile(),
            WebUiSwitchTile(
              icon: FluentIcons.library_24_regular,
              setting: 'hideLibraryEntries',
              title: l10n.hideLibraryEntries,
            ),
          ],
        ),
      ],
    );
  }
}

class _LocalAdvancedSettings extends ConsumerWidget {
  const _LocalAdvancedSettings({required this.services});

  final LocalCollectionServices services;

  String _userAgentLabel(BuildContext context, LocalUserAgent mode) =>
      switch (mode) {
        LocalUserAgent.desktopChrome => context.l10n.userAgentDesktopChrome,
        LocalUserAgent.desktopFirefox => context.l10n.userAgentDesktopFirefox,
        LocalUserAgent.device => deviceText(context.l10n.userAgentDevice),
        LocalUserAgent.desktopSafari => context.l10n.userAgentDesktopSafari,
        LocalUserAgent.custom => context.l10n.userAgentCustom,
      };

  Future<void> _chooseUserAgent(BuildContext context) async {
    final settings = LocalNetworkSettings.instance;
    final chosen = await showAppBottomSheet<LocalUserAgent>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: sheet.l10n.userAgent),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              sheet.l10n.userAgentNote,
              style: Theme.of(sheet).textTheme.bodySmall,
            ),
          ),
          for (final mode in LocalUserAgent.values)
            ListTile(
              title: Text(_userAgentLabel(sheet, mode)),
              subtitle:
                  mode == LocalUserAgent.custom &&
                      settings.customUserAgent.value.isNotEmpty
                  ? Text(
                      settings.customUserAgent.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  : null,
              trailing: settings.userAgent.value == mode
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, mode),
            ),
        ],
      ),
    );
    if (chosen == null || !context.mounted) return;
    if (chosen != LocalUserAgent.custom) {
      await settings.setUserAgent(chosen);
      return;
    }
    final initial = settings.customUserAgent.value.isEmpty
        ? await settings.effectiveUserAgent()
        : settings.customUserAgent.value;
    if (!context.mounted) return;
    final custom = await localInput(
      context,
      context.l10n.userAgentCustom,
      context.l10n.userAgentCustomHint,
      initial: initial,
    );
    if (custom != null) {
      await settings.setUserAgent(LocalUserAgent.custom, custom: custom);
    }
  }

  Future<void> _chooseDns(BuildContext context) async {
    final settings = LocalNetworkSettings.instance;
    final chosen = await showAppBottomSheet<LocalDnsOverHttps>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(
            title: localText(sheet, 'DNS over HTTPS', 'DNS over HTTPS (DoH)'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              localText(
                sheet,
                'Extensions look up sites through this service instead of '
                    'your network, so sites your provider blocks still open. '
                    'Takes full effect after restarting Kuchie.',
                'Extension mencari alamat situs lewat layanan ini, bukan '
                    'lewat jaringanmu, jadi situs yang diblokir provider tetap '
                    'terbuka. Berlaku penuh setelah Kuchie dibuka ulang.',
              ),
              style: Theme.of(sheet).textTheme.bodySmall,
            ),
          ),
          for (final mode in LocalDnsOverHttps.values)
            ListTile(
              title: Text(mode.label),
              trailing: settings.dnsOverHttps.value == mode
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, mode),
            ),
        ],
      ),
    );
    if (chosen != null) await settings.setDnsOverHttps(chosen);
  }

  Future<void> _clearCookies(BuildContext context) async {
    final l10n = context.l10n;
    if (!await localConfirm(
      context,
      l10n.clearCookies,
      l10n.clearCookiesSubtitle,
    )) {
      return;
    }
    try {
      await LocalNetworkSettings.instance.clearWebViewCookies();
      await services.sources.clearRuntimeCookies();
      if (context.mounted) _notify(context, l10n.cookiesCleared);
    } catch (error) {
      if (context.mounted) localFailure(context, error);
    }
  }

  Future<void> _clearCache(BuildContext context) async {
    final message = context.l10n.cacheCleared;
    await clearAppCache(
      ProviderScope.containerOf(context, listen: false),
      services,
    );
    if (context.mounted) _notify(context, message);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = LocalNetworkSettings.instance;
    unawaited(settings.load());
    final l10n = context.l10n;
    return SettingsListPage(
      title: l10n.advanced,
      children: [
        SettingsGroupHeading(
          label: localText(context, 'Data usage', 'Penggunaan data'),
          first: true,
        ),
        SettingsGroupCard(
          children: [
            SettingsGroupRow(
              icon: FluentIcons.broom_24_regular,
              title: l10n.clearCache,
              onTap: () => _clearCache(context),
            ),
          ],
        ),
        SettingsGroupHeading(label: l10n.network),
        ListenableBuilder(
          listenable: Listenable.merge([
            settings.autoBypass,
            settings.mutedHosts,
            settings.userAgent,
            settings.customUserAgent,
            settings.dnsOverHttps,
          ]),
          builder: (context, _) => SettingsGroupCard(
            children: [
              SettingsGroupRow(
                icon: FluentIcons.cookies_24_regular,
                title: l10n.clearCookies,
                subtitle: l10n.clearCookiesSubtitle,
                onTap: () => _clearCookies(context),
              ),
              SettingsGroupRow(
                icon: FluentIcons.shield_checkmark_24_regular,
                title: l10n.cloudflareAutoBypass,
                subtitle: l10n.cloudflareAutoBypassSubtitle,
                trailing: CompactSwitch(
                  value: settings.autoBypass.value,
                  onChanged: settings.setAutoBypass,
                ),
                onTap: () => settings.setAutoBypass(!settings.autoBypass.value),
              ),
              SettingsGroupRow(
                icon: FluentIcons.alert_off_24_regular,
                title: l10n.cloudflareClearMutes,
                subtitle: l10n.cloudflareMutedCount(
                  settings.mutedHosts.value.length,
                ),
                onTap: () async {
                  await settings.clearMutes();
                  if (context.mounted) {
                    _notify(context, l10n.cloudflareMutesCleared);
                  }
                },
              ),
              SettingsGroupRow(
                icon: FluentIcons.globe_person_24_regular,
                title: l10n.userAgent,
                subtitle: _userAgentLabel(context, settings.userAgent.value),
                trailing: _chevron,
                onTap: () => _chooseUserAgent(context),
              ),
              SettingsGroupRow(
                icon: FluentIcons.globe_shield_24_regular,
                title: localText(
                  context,
                  'DNS over HTTPS',
                  'DNS over HTTPS (DoH)',
                ),
                subtitle: settings.dnsOverHttps.value.label,
                trailing: _chevron,
                onTap: () => _chooseDns(context),
              ),
            ],
          ),
        ),
        SettingsGroupHeading(
          label: localText(context, 'Troubleshoot', 'Pemecahan masalah'),
        ),
        const SettingsGroupCard(children: [CopyCrashLogTile()]),
      ],
    );
  }
}

class _LocalAbout extends ConsumerStatefulWidget {
  const _LocalAbout();

  @override
  ConsumerState<_LocalAbout> createState() => _LocalAboutState();
}

class _LocalAboutState extends ConsumerState<_LocalAbout> {
  bool _checking = false;

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() => _checking = true);
    final toast = ref.read(toastProvider);
    final l10n = context.l10n;
    try {
      final result = await ref.read(aboutRepositoryProvider).checkUpdate();
      if (!mounted) return;
      result.when(
        data: (Version? latest) {
          if (latest == null) {
            _notify(context, l10n.noUpdatesAvailable);
          } else {
            appUpdateDialog(
              title: ref.read(packageInfoProvider).appName,
              newRelease: 'v$latest',
              context: context,
              toast: toast,
            );
          }
        },
        error: (_, _) => _notify(context, l10n.updateCheckFailed),
        loading: () {},
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final info = ref.watch(packageInfoProvider);
    final toast = ref.watch(toastProvider);
    final version = info.buildNumber.isEmpty
        ? info.version
        : '${info.version} (${info.buildNumber})';
    void open(String url) => launchUrlInWeb(context, url, toast);
    return SettingsListPage(
      title: l10n.about,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            children: [
              const KuchieLogo(size: 88),
              const SizedBox(height: 12),
              Text(info.appName, style: context.textTheme.titleLarge),
              Text(
                version,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SettingsGroupCard(
          children: [
            SettingsGroupRow(
              icon: FluentIcons.arrow_sync_24_regular,
              title: l10n.checkForUpdates,
              subtitle: _checking ? l10n.checkingForUpdates : null,
              trailing: _checking
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: _checkForUpdates,
            ),
            if (KuchieLinks.releaseNotes.isNotEmpty)
              SettingsGroupRow(
                icon: FluentIcons.sparkle_24_regular,
                title: l10n.whatsNew,
                trailing: _chevron,
                onTap: () => open(KuchieLinks.releaseNotes),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          children: [
            if (KuchieLinks.project.isNotEmpty)
              SettingsGroupRow(
                icon: FluentIcons.code_24_regular,
                title: l10n.githubKuchie,
                trailing: _chevron,
                onTap: () => open(KuchieLinks.project),
              ),
            if (KuchieLinks.privacyPolicy.isNotEmpty)
              SettingsGroupRow(
                icon: FluentIcons.shield_24_regular,
                title: l10n.privacyPolicy,
                trailing: _chevron,
                onTap: () => open(KuchieLinks.privacyPolicy),
              ),
            SettingsGroupRow(
              icon: FluentIcons.document_24_regular,
              title: l10n.openSourceLicenses,
              trailing: _chevron,
              onTap: () => showLicensePage(
                context: context,
                applicationName: info.appName,
                applicationVersion: version,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

void openLocalReadingInsights(
  BuildContext context,
  LocalCollectionServices services,
) => openReadingInsights(context, keptCover: services.catalog.keptCover);

/// Reading Insights for either collection. [keptCover] finds covers kept for
/// Local titles; Server titles carry their cover path.
void openReadingInsights(
  BuildContext context, {
  File? Function(String seriesId)? keptCover,
}) => _push(context, _ReadingInsights(keptCover: keptCover));

/// Reading time in total and per title, as in Tachimanga's Reading Insights.
class _ReadingInsights extends StatelessWidget {
  const _ReadingInsights({this.keptCover});

  final File? Function(String seriesId)? keptCover;

  @override
  Widget build(BuildContext context) {
    final stats = LocalReadingStats.instance;
    // iOS: a ring split per title beside the total, then growing bars.
    if (settingsUseIOSGroups(context)) {
      return _ReadingInsightsIOS(keptCover: keptCover);
    }
    return ScrollUnderScaffold(
      appBar: detailNavigationAppBar(
        context,
        title: Text(localText(context, 'Reading Insights', 'Statistik Baca')),
      ),
      body: FutureBuilder<void>(
        future: stats.load(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListenableBuilder(
            listenable: stats,
            builder: (context, _) {
              final ranked = stats.ranked;
              final theme = Theme.of(context);
              final longest = ranked.firstOrNull?.time.inSeconds ?? 1;
              final since = stats.since;
              final date = since == null
                  ? null
                  : MaterialLocalizations.of(context).formatMediumDate(since);
              return ListView.builder(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 8,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: ranked.length + 1,
                itemBuilder: (context, index) {
                  if (index > 0) {
                    final entry = ranked[index - 1];
                    return _ReadingTimeRow(
                      entry: entry,
                      keptCover: keptCover,
                      share: entry.time.inSeconds / longest,
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatReadingTime(stats.total),
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        date == null
                            ? localText(
                                context,
                                'Reading time is counted while the reader is open.',
                                'Waktu baca dihitung selama reader terbuka.',
                              )
                            : localText(
                                context,
                                'Reading time counted since $date.',
                                'Waktu baca dihitung sejak $date.',
                              ),
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 20),
                      if (ranked.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              localText(
                                context,
                                'Read a chapter to see your insights.',
                                'Baca satu chapter untuk melihat statistik.',
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

/// A Local cover saved as a file. iOS moves the app's folder on every
/// install or update, so the path is found again under today's folder.
@visibleForTesting
File? readingCoverFile(String? cover, {String? home}) {
  if (cover == null || !cover.startsWith('file://')) return null;
  final path = Uri.parse(cover).toFilePath();
  final inApp = RegExp(
    r'/Containers/Data/Application/[^/]+/(.+)$',
  ).firstMatch(path);
  // The app's folder: iOS gives Dart no HOME, but tmp sits inside it.
  home ??= Directory.systemTemp.parent.path;
  return File(inApp != null ? '$home/${inApp.group(1)}' : path);
}

/// A title's cover: the Server path, else the cover kept for a Local title.
Widget _readingCover(
  BuildContext context,
  LocalReadingTime entry,
  File? Function(String seriesId)? keptCover,
  double width,
) {
  final placeholder = ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Icon(Icons.book_outlined),
  );
  final kept = keptCover?.call(entry.seriesId);
  final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).round();
  final keptFile = readingCoverFile(entry.cover);
  return switch (entry.cover) {
    _ when keptFile != null => Image.file(
      keptFile,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => placeholder,
    ),
    final path? when path.isNotEmpty => ServerImage(
      imageUrl: path,
      memCacheWidth: cacheWidth,
      fit: BoxFit.cover,
    ),
    _ when kept != null => Image.file(
      kept,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => placeholder,
    ),
    _ => placeholder,
  };
}

/// iOS Reading Insights: the total counts up beside a ring split per title,
/// then each title's bar grows, one after another. Only the data kept so
/// far: per-title time and the date counting began.
class _ReadingInsightsIOS extends StatelessWidget {
  const _ReadingInsightsIOS({this.keptCover});

  final File? Function(String seriesId)? keptCover;

  @override
  Widget build(BuildContext context) {
    final stats = LocalReadingStats.instance;
    return FutureBuilder<void>(
      future: stats.load(),
      builder: (context, snapshot) => ListenableBuilder(
        listenable: stats,
        builder: (context, _) {
          final loaded = snapshot.connectionState == ConnectionState.done;
          final ranked = loaded ? stats.ranked : const <LocalReadingTime>[];
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final shades = [
            colors.primary,
            SettingsTint.orange,
            SettingsTint.teal,
            SettingsTint.pink,
            SettingsTint.green,
          ];
          Color shade(int index) =>
              index < shades.length ? shades[index] : SettingsTint.gray;
          final total = stats.total.inSeconds;
          final longest = ranked.firstOrNull?.time.inSeconds ?? 1;
          final since = stats.since;
          final date = since == null
              ? null
              : MaterialLocalizations.of(context).formatMediumDate(since);
          final grow = context.motionDuration(
            const Duration(milliseconds: 700),
          );
          // The ring: the four most read, then the rest as one part.
          final parts = <(double, Color)>[
            for (final (index, entry) in ranked.take(4).indexed)
              (entry.time.inSeconds / (total == 0 ? 1 : total), shade(index)),
            if (ranked.length > 4)
              (
                ranked
                        .skip(4)
                        .fold<int>(0, (sum, e) => sum + e.time.inSeconds) /
                    (total == 0 ? 1 : total),
                SettingsTint.darkGray,
              ),
          ];
          return SettingsListPage(
            title: localText(context, 'Reading Insights', 'Statistik Baca'),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  0,
                ).onDesktopPageLine(context),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color ?? colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        ExcludeSemantics(
                          child: RepaintBoundary(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: grow,
                              curve: Curves.easeOutCubic,
                              builder: (context, t, _) => CustomPaint(
                                size: const Size.square(112),
                                painter: _InsightsRing(
                                  parts: parts,
                                  track: colors.surfaceContainerHighest,
                                  progress: t,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                localText(
                                  context,
                                  'Reading time',
                                  'Waktu baca',
                                ),
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              // Counts up only with full animations.
                              TweenAnimationBuilder<double>(
                                tween: Tween(
                                  begin: context.motionLoops ? 0 : total * 1.0,
                                  end: total * 1.0,
                                ),
                                duration: grow,
                                curve: Curves.easeOutCubic,
                                builder: (context, seconds, _) => FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    formatReadingTime(
                                      Duration(seconds: seconds.round()),
                                    ),
                                    style: const TextStyle(
                                      fontSize: 40,
                                      fontWeight: FontWeight.w700,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                date == null
                                    ? localText(
                                        context,
                                        'Counted while the reader is open.',
                                        'Dihitung selama reader terbuka.',
                                      )
                                    : localText(
                                        context,
                                        'Counted since $date.',
                                        'Dihitung sejak $date.',
                                      ),
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (ranked.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Text(
                      localText(
                        context,
                        'Read a chapter to see your insights.',
                        'Baca satu chapter untuk melihat statistik.',
                      ),
                    ),
                  ),
                )
              else ...[
                SettingsGroupHeading(
                  label: localText(
                    context,
                    'Most read',
                    'Paling banyak dibaca',
                  ),
                ),
                SettingsGroupCard(
                  children: [
                    for (final (index, entry) in ranked.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: SizedBox(
                                width: 34,
                                height: 48,
                                child: _readingCover(
                                  context,
                                  entry,
                                  keptCover,
                                  34,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          entry.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        formatReadingTime(entry.time),
                                        style: TextStyle(
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 7),
                                  // Grows in a little after the one above.
                                  TweenAnimationBuilder<double>(
                                    tween: Tween(
                                      begin: 0,
                                      end: (entry.time.inSeconds / longest)
                                          .clamp(.03, 1.0),
                                    ),
                                    duration:
                                        grow +
                                        context.motionDuration(
                                          Duration(
                                            milliseconds:
                                                60 * index.clamp(0, 10),
                                          ),
                                        ),
                                    curve: Curves.easeOutCubic,
                                    builder: (context, share, _) => ClipRRect(
                                      borderRadius: BorderRadius.circular(3),
                                      child: SizedBox(
                                        height: 6,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            ColoredBox(
                                              color: colors
                                                  .surfaceContainerHighest,
                                            ),
                                            FractionallySizedBox(
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              widthFactor: share,
                                              child: ColoredBox(
                                                color: shade(index),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                SettingsGroupFooter(
                  localText(
                    context,
                    "Each bar is that title's time next to the most read one.",
                    'Tiap bar adalah waktu judul itu dibanding yang paling banyak dibaca.',
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A ring split into [parts] (share, colour), drawn up to [progress].
class _InsightsRing extends CustomPainter {
  const _InsightsRing({
    required this.parts,
    required this.track,
    required this.progress,
  });

  final List<(double, Color)> parts;
  final Color track;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 6.283185, false, paint..color = track);
    var start = -1.570796;
    var left = progress;
    for (final (share, color) in parts) {
      final sweep = share.clamp(0.0, left);
      if (sweep <= 0) break;
      canvas.drawArc(
        rect,
        start,
        sweep * 6.283185,
        false,
        paint..color = color,
      );
      start += share * 6.283185;
      left -= share;
    }
  }

  @override
  bool shouldRepaint(_InsightsRing old) =>
      old.progress != progress || old.track != track || old.parts != parts;
}

class _ReadingTimeRow extends StatelessWidget {
  const _ReadingTimeRow({
    required this.entry,
    required this.keptCover,
    required this.share,
  });

  final LocalReadingTime entry;
  final File? Function(String seriesId)? keptCover;

  /// This title's time against the longest, from 0 to 1.
  final double share;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = _readingCover(context, entry, keptCover, 40);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SizedBox(
        height: 56,
        child: Stack(
          children: [
            // A bar as long as this title's share of the longest read.
            FractionallySizedBox(
              widthFactor: share.clamp(0.08, 1.0),
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(width: 40, height: 56, child: cover),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        formatReadingTime(entry.time),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void openLocalBackups(
  BuildContext context,
  LocalCollectionServices services, {
  required VoidCallback onRestored,
}) => _push(
  context,
  _LocalBackupsPage(services: services, onRestored: onRestored),
);

/// Tachimanga's Backup & Restore: make or restore a backup, back up on a
/// schedule, and manage the backups kept on this iPhone.
class _LocalBackupsPage extends StatefulWidget {
  const _LocalBackupsPage({required this.services, required this.onRestored});

  final LocalCollectionServices services;
  final VoidCallback onRestored;

  @override
  State<_LocalBackupsPage> createState() => _LocalBackupsPageState();
}

class _LocalBackupsPageState extends State<_LocalBackupsPage> {
  final _backups = LocalBackups.instance;
  late Future<List<LocalBackupFile>> _files = _backups.list();

  @override
  void initState() {
    super.initState();
    unawaited(_backups.load());
    _backups.revision.addListener(_reload);
  }

  @override
  void dispose() {
    _backups.revision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _files = _backups.list();
    });
  }

  LocalCatalog get _catalog => widget.services.catalog;

  Future<void> _create() async {
    try {
      await _backups.create(_catalog);
      _reload();
      if (mounted) {
        _notify(
          context,
          localText(context, 'Backup created', 'Cadangan dibuat'),
        );
      }
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
  }

  Future<void> _restore(File file) async {
    try {
      final result = await _catalog.restoreMetadata(file);
      widget.onRestored();
      if (!mounted) return;
      _notify(
        context,
        localText(
          context,
          '${result.restored} restored, ${result.skipped} chapters skipped',
          '${result.restored} dipulihkan, ${result.skipped} chapter dilewati',
        ),
      );
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
  }

  Future<void> _restoreFromFiles() async {
    final picked = await FilePicker.pickFile();
    if (picked?.path case final path? when mounted) {
      await _restore(File(path));
    }
  }

  Future<void> _save(File file) async {
    try {
      await FilePicker.saveFile(
        fileName: file.uri.pathSegments.last,
        bytes: await file.readAsBytes(),
        mimeType: 'application/json',
      );
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
  }

  LocalMihonSources get _mihonSources =>
      LocalSourcesForMihon(widget.services.sources);

  Future<String?> _createMihon(
    BuildContext context,
    MihonBackupProgress progress,
  ) async {
    final preferences = LocalPreferences.instance;
    await preferences.load();
    var going = true;
    final LocalMihonExport export;
    try {
      export = await exportLocalMihon(
        _catalog,
        _mihonSources,
        onProgress: (done, total) => going = progress(done, total),
        stopped: () => !going,
        categoryOrder: preferences.categoryOrder.value,
      );
    } on LocalMihonStopped {
      return null;
    }
    if (!context.mounted) return null;
    if (export.manga == 0) {
      return localText(
        context,
        'Nothing to back up for Mihon',
        'Tidak ada yang bisa dicadangkan untuk Mihon',
      );
    }
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final saved = await FilePicker.saveFile(
      fileName:
          'kuchie_${now.year}-${two(now.month)}-${two(now.day)}_'
          '${two(now.hour)}-${two(now.minute)}.tachibk',
      bytes: export.bytes,
    );
    if (saved == null || !context.mounted) return null;
    return [
      localText(
        context,
        '${export.manga} series saved',
        '${export.manga} seri disimpan',
      ),
      if (export.skipped > 0)
        localText(
          context,
          '${export.skipped} imported files left out',
          '${export.skipped} file impor tidak ikut',
        ),
      if (export.chaptersWithoutLink > 0)
        localText(
          context,
          '${export.chaptersWithoutLink} read marks left out',
          '${export.chaptersWithoutLink} tanda baca tidak ikut',
        ),
    ].join(' · ');
  }

  Future<String?> _importMihon(
    BuildContext context,
    MihonBackupProgress progress,
  ) async {
    final picked = await FilePicker.pickFile();
    final path = picked?.path;
    if (path == null || !context.mounted) return null;
    final file = File(path);
    if (await file.length() > mihonBackupMaxFileBytes) {
      if (!context.mounted) return null;
      throw StateError(
        localText(
          context,
          'This backup is too large to import.',
          'Cadangan ini terlalu besar untuk diimpor.',
        ),
      );
    }
    final MihonBackup backup;
    try {
      backup = await readMihonBackup(await file.readAsBytes());
    } on FormatException {
      if (!context.mounted) return null;
      throw StateError(
        localText(
          context,
          "This isn't a Mihon backup. Pick a .tachibk file.",
          'Ini bukan cadangan Mihon. Pilih file .tachibk.',
        ),
      );
    }
    if (!context.mounted) return null;
    final library = backup.manga.where((manga) => manga.favorite).length;
    final history = backup.manga.length - library;
    final counts = [
      localText(
        context,
        '$library series for the library',
        '$library seri untuk library',
      ),
      if (history > 0)
        localText(
          context,
          '$history only in history',
          '$history hanya di riwayat',
        ),
    ].join(', ');
    final confirmed = await localConfirm(
      context,
      localText(context, 'Import this backup?', 'Impor cadangan ini?'),
      localText(
        context,
        '$counts. Nothing here is removed.',
        '$counts. Tidak ada yang dihapus.',
      ),
    );
    if (!confirmed || !context.mounted) return null;
    final before = await _catalog.categories();
    final result = await importLocalMihon(_catalog, _mihonSources, backup);
    await _placeImportedCategories(before, result.categories);
    widget.onRestored();
    if (!context.mounted) return null;
    final missing = result.missingSources;
    final sources = [
      ...missing.take(3),
      if (missing.length > 3) '+${missing.length - 3}',
    ].join(', ');
    return [
      if (result.added == 0 && result.waiting == 0)
        localText(context, 'Everything was already here', 'Semua sudah ada')
      else if (result.added > 0)
        localText(
          context,
          '${result.added} series added',
          '${result.added} seri ditambahkan',
        ),
      if (result.waiting > 0)
        localText(
          context,
          '${result.waiting} need an extension: $sources',
          '${result.waiting} butuh ekstensi: $sources',
        ),
      if (result.trackers > 0)
        localText(context, 'trackers not imported', 'tracker tidak diimpor'),
    ].join(' · ');
  }

  /// Categories a Mihon import made follow the ones already here, in the
  /// backup's order, as Mihon places them.
  Future<void> _placeImportedCategories(
    List<String> before,
    List<String> backupOrder,
  ) async {
    final known = before.toSet();
    final added = [
      for (final name in await _catalog.categories())
        if (!known.contains(name)) name,
    ];
    if (added.isEmpty) return;
    final ranks = {
      for (final (index, name) in backupOrder.indexed)
        name.toLowerCase(): index,
    };
    int rank(String name) => ranks[name.toLowerCase()] ?? backupOrder.length;
    added.sort((a, b) => rank(a).compareTo(rank(b)));
    final preferences = LocalPreferences.instance;
    await preferences.load();
    final saved = preferences.categoryOrder.value;
    await preferences.setCategoryOrder([
      for (final name in saved)
        if (known.contains(name)) name,
      for (final name in before)
        if (!saved.contains(name)) name,
      ...added,
    ]);
  }

  Future<void> _backupActions(LocalBackupFile backup) async {
    final choice = await showAppBottomSheet<String>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(
            title: MaterialLocalizations.of(
              sheet,
            ).formatMediumDate(backup.createdAt),
          ),
          ListTile(
            leading: settingsLeading(
              context,
              Icon(FluentIcons.arrow_counterclockwise_24_regular),
            ),
            title: Text(localText(sheet, 'Restore', 'Pulihkan')),
            onTap: () => Navigator.pop(sheet, 'restore'),
          ),
          ListTile(
            leading: settingsLeading(
              context,
              Icon(FluentIcons.save_24_regular),
            ),
            title: Text(localText(sheet, 'Save to Files', 'Simpan ke File')),
            onTap: () => Navigator.pop(sheet, 'save'),
          ),
          ListTile(
            leading: settingsLeading(
              context,
              Icon(FluentIcons.delete_24_regular),
            ),
            title: Text(localText(sheet, 'Delete', 'Hapus')),
            onTap: () => Navigator.pop(sheet, 'delete'),
          ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'restore':
        if (await localConfirm(
              context,
              localText(
                context,
                'Restore this backup?',
                'Pulihkan cadangan ini?',
              ),
              localText(
                context,
                'Library entries, categories and reading progress from the '
                    'backup are added to this iPhone.',
                'Judul, kategori, dan progres baca dari cadangan ditambahkan '
                    'ke iPhone ini.',
              ),
            ) &&
            mounted) {
          await _restore(backup.file);
        }
      case 'save':
        await _save(backup.file);
      case 'delete':
        await _backups.delete(backup.file);
    }
  }

  Future<void> _chooseFrequency() async {
    String label(LocalBackupFrequency value) => _frequencyLabel(context, value);
    final chosen = await showAppBottomSheet<LocalBackupFrequency>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(
            title: localText(sheet, 'Backup frequency', 'Frekuensi cadangan'),
          ),
          for (final value in LocalBackupFrequency.values)
            ListTile(
              title: Text(label(value)),
              trailing: _backups.frequency.value == value
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, value),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen == null) return;
    await _backups.setFrequency(chosen);
    await _backups.runIfDue(_catalog);
  }

  Future<void> _chooseMax() async {
    final chosen = await showAppBottomSheet<int>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(
            title: localText(sheet, 'Maximum backups', 'Cadangan maksimum'),
          ),
          for (final value in LocalBackups.maxChoices)
            ListTile(
              title: Text('$value'),
              trailing: _backups.maxBackups.value == value
                  ? const Icon(FluentIcons.checkmark_24_regular)
                  : null,
              onTap: () => Navigator.pop(sheet, value),
            ),
          SizedBox(height: MediaQuery.paddingOf(sheet).bottom),
        ],
      ),
    );
    if (chosen != null) await _backups.setMaxBackups(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final ios = settingsUseIOSGroups(context);
    final saves = localText(
      context,
      'Saves titles, categories, bookmarks and reading progress. '
          'Chapter files are not included.',
      'Menyimpan judul, kategori, penanda, dan progres baca. File '
          'chapter tidak termasuk.',
    );
    final restore = localText(
      context,
      'Restore the library from a backup file',
      'Pulihkan perpustakaan dari file cadangan',
    );
    return SettingsListPage(
      title: localText(context, 'Backup & Restore', 'Backup & Pulihkan'),
      children: [
        if (ios) ...[
          // iOS Settings: what the page is for, with a drawing, then the two
          // actions as accent rows.
          SettingsHeroCard(
            title: localText(context, 'Backup & Restore', 'Backup & Pulihkan'),
            description: saves,
            art: const BackupArt(),
          ),
          const SizedBox(height: 26),
          SettingsGroupCard(
            children: [
              SettingsActionRow(
                title: localText(context, 'Create backup', 'Buat cadangan'),
                onTap: _create,
              ),
              SettingsActionRow(
                title: localText(
                  context,
                  'Restore backup',
                  'Pulihkan cadangan',
                ),
                onTap: _restoreFromFiles,
              ),
            ],
          ),
          SettingsGroupFooter(restore),
        ] else
          SettingsGroupCard(
            children: [
              SettingsGroupRow(
                icon: FluentIcons.add_24_regular,
                title: localText(context, 'Create backup', 'Buat cadangan'),
                subtitle: saves,
                trailing: _chevron,
                onTap: _create,
              ),
              SettingsGroupRow(
                icon: FluentIcons.history_24_regular,
                title: localText(
                  context,
                  'Restore backup',
                  'Pulihkan cadangan',
                ),
                subtitle: restore,
                trailing: _chevron,
                onTap: _restoreFromFiles,
              ),
            ],
          ),
        const SettingsGroupHeading(label: 'Mihon'),
        MihonBackupSection(onCreate: _createMihon, onImport: _importMihon),
        SettingsGroupHeading(
          label: localText(context, 'Automatic backups', 'Cadangan otomatis'),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([
            _backups.frequency,
            _backups.maxBackups,
            _backups.lastAutomatic,
          ]),
          builder: (context, _) {
            final last = _backups.lastAutomatic.value;
            return SettingsGroupCard(
              children: [
                SettingsGroupRow(
                  icon: FluentIcons.clock_24_regular,
                  title: localText(
                    context,
                    'Backup frequency',
                    'Frekuensi cadangan',
                  ),
                  value: _frequencyLabel(context, _backups.frequency.value),
                  onTap: _chooseFrequency,
                ),
                SettingsGroupRow(
                  icon: FluentIcons.arrow_up_24_regular,
                  title: localText(
                    context,
                    'Maximum backups',
                    'Cadangan maksimum',
                  ),
                  value: '${_backups.maxBackups.value}',
                  onTap: _chooseMax,
                ),
                if (last != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      localText(
                        context,
                        'Last automatically backed up: '
                            '${localizations.formatMediumDate(last)} '
                            '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(last))}',
                        'Cadangan otomatis terakhir: '
                            '${localizations.formatMediumDate(last)} '
                            '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(last))}',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            );
          },
        ),
        SettingsGroupHeading(label: localText(context, 'Backups', 'Cadangan')),
        FutureBuilder<List<LocalBackupFile>>(
          future: _files,
          builder: (context, snapshot) {
            // Not "No backups" while they are still being looked for, nor
            // when the folder could not be read.
            if (snapshot.hasError) {
              return SettingsGroupCard(
                children: [
                  ListTile(
                    title: Text(localErrorMessage(context, snapshot.error!)),
                    trailing: TextButton(
                      onPressed: _reload,
                      child: Text(context.l10n.retry),
                    ),
                  ),
                ],
              );
            }
            final files = snapshot.data;
            if (files == null) {
              return const SettingsGroupCard(
                children: [
                  ListTile(
                    title: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                ],
              );
            }
            if (files.isEmpty) {
              // In the card the list would fill, so it lines up with it.
              return SettingsGroupCard(
                children: [
                  ListTile(
                    enabled: false,
                    title: Text(
                      localText(
                        context,
                        'No backups on this iPhone yet.',
                        'Belum ada cadangan di iPhone ini.',
                      ),
                    ),
                  ),
                ],
              );
            }
            return SettingsGroupCard(
              children: [
                for (final backup in files)
                  SettingsGroupRow(
                    icon: backup.automatic
                        ? FluentIcons.arrow_sync_24_regular
                        : FluentIcons.document_24_regular,
                    title:
                        '${localizations.formatMediumDate(backup.createdAt)} '
                        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(backup.createdAt))}',
                    subtitle:
                        '${backup.automatic ? localText(context, 'Automatic backup', 'Cadangan otomatis') : localText(context, 'Backup', 'Cadangan')} · ${formatStorage(backup.bytes)}',
                    trailing: const Icon(
                      FluentIcons.more_horizontal_24_regular,
                    ),
                    onTap: () => _backupActions(backup),
                  ),
              ],
            );
          },
        ),
        const MihonBackupFaq(),
      ],
    );
  }
}

String _frequencyLabel(BuildContext context, LocalBackupFrequency value) =>
    switch (value) {
      LocalBackupFrequency.off => localText(context, 'Off', 'Mati'),
      LocalBackupFrequency.every6Hours => localText(
        context,
        'Every 6 hours',
        'Setiap 6 jam',
      ),
      LocalBackupFrequency.every12Hours => localText(
        context,
        'Every 12 hours',
        'Setiap 12 jam',
      ),
      LocalBackupFrequency.daily => localText(context, 'Daily', 'Setiap hari'),
      LocalBackupFrequency.every2Days => localText(
        context,
        'Every 2 days',
        'Setiap 2 hari',
      ),
      LocalBackupFrequency.weekly => localText(
        context,
        'Weekly',
        'Setiap minggu',
      ),
    };

/// Sources that offer settings, as Tachimanga's Source Settings lists them.
class _LocalSourceSettingsList extends StatefulWidget {
  const _LocalSourceSettingsList({required this.sources});

  final LocalSources sources;

  @override
  State<_LocalSourceSettingsList> createState() =>
      _LocalSourceSettingsListState();
}

class _LocalSourceSettingsListState extends State<_LocalSourceSettingsList> {
  late Future<List<LocalExtension>> _all = widget.sources.sources();

  @override
  Widget build(BuildContext context) => ScrollUnderScaffold(
    appBar: detailNavigationAppBar(
      context,
      title: Text(localText(context, 'Source settings', 'Pengaturan sumber')),
    ),
    body: FutureBuilder<List<LocalExtension>>(
      future: _all,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Emoticons(
            illustration: KuchieCharacterPhase.fetchFailed,
            title: localErrorMessage(context, snapshot.error!),
            button: TextButton(
              onPressed: () => setState(() {
                _all = widget.sources.sources();
              }),
              child: Text(context.l10n.retry),
            ),
          );
        }
        final all = snapshot.data;
        if (all == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final configurable = [
          for (final source in all)
            if (source.canHaveSettings) source,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        if (configurable.isEmpty) {
          return Emoticons(
            title: localText(
              context,
              'No installed source has settings.',
              'Belum ada sumber terpasang yang punya pengaturan.',
            ),
          );
        }
        // One rounded group, like the settings pages around it.
        return Center(
          child: ConstrainedBox(
            constraints: settingsPageConstraints(context),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                0,
                MediaQuery.paddingOf(context).top + 8,
                0,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                SettingsGroupCard(
                  children: [
                    for (final source in configurable)
                      SettingsImageRow(
                        image: source.icon == null
                            ? const Icon(FluentIcons.puzzle_piece_24_regular)
                            // The same cached loader as Browse uses for icons.
                            : ServerImage(
                                imageUrl: source.icon.toString(),
                                size: const Size.square(
                                  SettingsImageRow.imageSize,
                                ),
                              ),
                        title: source.name,
                        // The language's name, as Browse shows it.
                        subtitle: browseGroupName(
                          context.l10n,
                          source.language.toLowerCase(),
                        ),
                        trailing: _chevron,
                        // The same source settings screen as Server mode.
                        onTap: () => SourcePreferenceRoute(
                          sourceId: source.id,
                        ).push(context),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Delete data: offered while sync is off, as there's no server to keep a
/// copy or to tell.
class LocalDeleteDataRow extends StatelessWidget {
  const LocalDeleteDataRow({
    super.key,
    required this.services,
    required this.onDeleted,
  });

  final LocalCollectionServices services;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    final syncOn = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(syncEngineProvider).enabled;
    final color = Theme.of(context).colorScheme.error;
    if (settingsUseIOSGroups(context)) {
      // iPhone Storage's "Delete App": red text, nothing before it.
      return ListTile(
        enabled: !syncOn,
        title: Text(
          localText(context, 'Delete data', 'Hapus data'),
          style: syncOn ? null : TextStyle(color: color),
        ),
        subtitle: syncOn
            ? Text(
                localText(
                  context,
                  'Turn sync off first',
                  'Matikan sinkronisasi dulu',
                ),
              )
            : null,
        trailing: const SettingsChevron(),
        onTap: () => _open(context),
      );
    }
    return ListTile(
      enabled: !syncOn,
      leading: settingsLeading(
        context,
        Icon(FluentIcons.delete_24_regular, color: syncOn ? null : color),
      ),
      title: Text(
        localText(context, 'Delete data', 'Hapus data'),
        style: syncOn ? null : TextStyle(color: color),
      ),
      subtitle: Text(
        syncOn
            ? localText(
                context,
                'Turn sync off first; the server keeps a copy while it is on.',
                'Matikan sinkronisasi dulu; server menyimpan salinan selama aktif.',
              )
            : localText(
                context,
                'Start fresh: choose what to remove from this iPhone.',
                'Mulai dari awal: pilih apa yang dihapus dari iPhone ini.',
              ),
      ),
      onTap: () => _open(context),
    );
  }

  Future<void> _open(BuildContext context) async {
    final deleted = await Navigator.of(context).push<bool>(
      AppPageRoute(builder: (_) => _DeleteDataPage(services: services)),
    );
    if (deleted ?? false) onDeleted();
  }
}

class _DeleteDataPage extends StatefulWidget {
  const _DeleteDataPage({required this.services});

  final LocalCollectionServices services;

  @override
  State<_DeleteDataPage> createState() => _DeleteDataPageState();
}

class _DeleteDataPageState extends State<_DeleteDataPage> {
  var _library = false;
  var _downloads = false;
  var _extensions = false;
  var _coversAndCache = false;
  var _deleting = false;

  bool get _any => _library || _downloads || _extensions || _coversAndCache;

  List<String> _chosen(BuildContext context) => [
    if (_library)
      localText(context, 'Library and history', 'Library dan riwayat'),
    if (_downloads)
      localText(context, 'Downloaded chapters', 'Chapter terunduh'),
    if (_extensions)
      localText(context, 'Extensions and stores', 'Ekstensi dan store'),
    if (_coversAndCache)
      localText(context, 'Covers and cache', 'Cover dan cache'),
  ];

  Future<void> _delete() async {
    final chosen = _chosen(context);
    if (!await localConfirm(
          context,
          localText(context, 'Delete for good?', 'Hapus permanen?'),
          localText(
            context,
            '${chosen.join(', ')} will be removed from this iPhone. This '
                "can't be undone; make a backup first in Backup & Restore to "
                'keep a copy.',
            '${chosen.join(', ')} akan dihapus dari iPhone ini. Ini tidak '
                'bisa dibatalkan; buat cadangan dulu di Cadangan & Pemulihan '
                'untuk menyimpan salinan.',
          ),
        ) ||
        !mounted) {
      return;
    }
    setState(() => _deleting = true);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await eraseLocalData(
        widget.services,
        container.read(sharedPreferencesProvider),
        (
          library: _library,
          downloads: _downloads,
          extensions: _extensions,
          coversAndCache: _coversAndCache,
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _deleting = false);
        localFailure(context, error);
      }
      return;
    }
    // Every screen reads again what is left.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    container.read(localLibraryActionsProvider).changed?.call();
    container
      ..invalidate(localLibraryIndexProvider)
      ..invalidate(localHistoryIndexProvider)
      ..invalidate(localUpdatesProvider)
      ..invalidate(extensionProvider)
      ..invalidate(sourceListProvider);
    if (!mounted) return;
    _notify(context, localText(context, 'Data deleted.', 'Data dihapus.'));
    Navigator.of(context).pop(true);
  }

  Widget _option({
    required IconData icon,
    required Color tint,
    required String title,
    required String subtitle,
    required String short,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    if (!settingsUseIOSGroups(context)) {
      return CheckboxListTile(
        secondary: settingsLeading(context, Icon(icon)),
        title: Text(title),
        subtitle: Text(subtitle),
        value: value,
        onChanged: _deleting ? null : (value) => onChanged(value ?? false),
      );
    }
    final colors = Theme.of(context).colorScheme;
    // A pick of several, as in Customize tabs: the circle fills when chosen.
    return ListTile(
      leading: SettingsIconTile(icon: icon, color: tint),
      minLeadingWidth: 0,
      horizontalTitleGap: 14,
      title: Text(title),
      subtitle: Text(short),
      trailing: Icon(
        value
            ? FluentIcons.checkmark_circle_24_filled
            : FluentIcons.circle_24_regular,
        color: value ? colors.primary : colors.onSurfaceVariant,
      ),
      enabled: !_deleting,
      onTap: () => onChanged(!value),
    );
  }

  static const _tints = (
    library: SettingsTint.red,
    downloads: SettingsTint.blue,
    extensions: SettingsTint.purple,
    covers: SettingsTint.teal,
  );

  @override
  Widget build(BuildContext context) {
    final ios = settingsUseIOSGroups(context);
    final spinner = const SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    return SettingsListPage(
      title: localText(context, 'Delete data', 'Hapus data'),
      children: [
        SettingsGroupCard(
          children: [
            _option(
              icon: ios
                  ? FluentIcons.library_24_filled
                  : FluentIcons.library_24_regular,
              tint: _tints.library,
              short: localText(
                context,
                'Titles, progress, history and notes',
                'Judul, progres, riwayat dan catatan',
              ),
              title: localText(
                context,
                'Library and history',
                'Library dan riwayat',
              ),
              subtitle: localText(
                context,
                'Titles, categories, reading progress, History, bookmarks, ratings, tags and notes.',
                'Judul, kategori, progres baca, riwayat, bookmark, rating, tag dan catatan.',
              ),
              value: _library,
              onChanged: (value) => setState(() => _library = value),
            ),
            _option(
              icon: ios
                  ? FluentIcons.arrow_download_24_filled
                  : FluentIcons.arrow_download_24_regular,
              tint: _tints.downloads,
              short: localText(
                context,
                'Saved and imported chapters',
                'Chapter tersimpan dan impor',
              ),
              title: localText(
                context,
                'Downloaded chapters',
                'Chapter terunduh',
              ),
              subtitle: localText(
                context,
                'Every saved and imported chapter, and the download queue.',
                'Semua chapter yang disimpan dan diimpor, serta antrean unduhan.',
              ),
              value: _downloads,
              onChanged: (value) => setState(() => _downloads = value),
            ),
            _option(
              icon: ios
                  ? FluentIcons.puzzle_piece_24_filled
                  : FluentIcons.puzzle_piece_24_regular,
              tint: _tints.extensions,
              short: localText(
                context,
                'Extensions, their logins and stores',
                'Ekstensi, login-nya dan store',
              ),
              title: localText(
                context,
                'Extensions and stores',
                'Ekstensi dan store',
              ),
              subtitle: localText(
                context,
                'Installed extensions, their settings and cookies, and the stores added.',
                'Ekstensi terpasang, pengaturan dan cookie-nya, serta store yang ditambahkan.',
              ),
              value: _extensions,
              onChanged: (value) => setState(() => _extensions = value),
            ),
            _option(
              icon: ios
                  ? FluentIcons.image_multiple_24_filled
                  : FluentIcons.image_multiple_24_regular,
              tint: _tints.covers,
              short: localText(
                context,
                'They come back when needed',
                'Akan kembali saat diperlukan',
              ),
              title: localText(context, 'Covers and cache', 'Cover dan cache'),
              subtitle: localText(
                context,
                'Saved covers and extension data; both come back when needed.',
                'Cover tersimpan dan data ekstensi; keduanya kembali saat diperlukan.',
              ),
              value: _coversAndCache,
              onChanged: (value) => setState(() => _coversAndCache = value),
            ),
          ],
        ),
        if (ios) ...[
          SettingsGroupFooter(
            localText(
              context,
              "Gone for good. Make a backup first to keep a copy.",
              'Terhapus permanen. Buat cadangan dulu untuk menyimpan salinan.',
            ),
          ),
          SettingsPillButton(
            label: localText(context, 'Delete', 'Hapus'),
            destructive: true,
            onPressed: _any && !_deleting ? _delete : null,
            child: _deleting ? spinner : null,
          ),
          const SizedBox(height: 24),
          FaqCard(items: _faq(context)),
        ] else
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              0,
            ).onDesktopPageLine(context),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: _any && !_deleting ? _delete : null,
              child: _deleting
                  ? spinner
                  : Text(localText(context, 'Delete', 'Hapus')),
            ),
          ),
      ],
    );
  }

  /// The full list of each choice, kept out of the rows to keep them short.
  List<(String, String)> _faq(BuildContext context) => [
    (
      localText(
        context,
        'What does each one remove?',
        'Apa yang dihapus masing-masing?',
      ),
      localText(
        context,
        'Library and history: titles, categories, reading progress, History, '
            'bookmarks, ratings, tags and notes.\n'
            'Downloaded chapters: every saved and imported chapter, and the '
            'download queue.\n'
            'Extensions and stores: installed extensions, their settings and '
            'cookies, and the stores added.\n'
            'Covers and cache: saved covers and extension data.',
        'Library dan riwayat: judul, kategori, progres baca, riwayat, '
            'bookmark, rating, tag dan catatan.\n'
            'Chapter terunduh: semua chapter yang disimpan dan diimpor, serta '
            'antrean unduhan.\n'
            'Ekstensi dan store: ekstensi terpasang, pengaturan dan cookie-nya, '
            'serta store yang ditambahkan.\n'
            'Cover dan cache: cover tersimpan dan data ekstensi.',
      ),
    ),
    (
      localText(context, 'Can I get it back?', 'Bisakah dikembalikan?'),
      localText(
        context,
        'Only from a backup. Make one in Backup & Restore before deleting.',
        'Hanya dari cadangan. Buat di Cadangan & Pemulihan sebelum menghapus.',
      ),
    ),
  ];
}
