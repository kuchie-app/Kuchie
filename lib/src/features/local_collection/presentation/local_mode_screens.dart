import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../constants/urls.dart';
import '../../../routes/navigation.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/launch_url_in_web.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../widgets/compact_switch.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/emoticons.dart';
import '../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../widgets/ios/apple_page_title.dart';
import '../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../widgets/ios/side_bar.dart';
import '../../../widgets/scroll_bottom_inset.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../security/security_settings_screen.dart';
import '../../settings/presentation/appearance/appearance_screen.dart';
import '../../settings/presentation/downloads/widgets/downloads_overview.dart';
import '../../settings/presentation/general/general_screen.dart';
import '../../settings/presentation/incognito/incognito_mode.dart';
import '../../settings/presentation/more/more_split_view.dart';
import '../../settings/presentation/reader/reader_settings_screen.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../sync/controller/sync_controller.dart';
import '../../sync/presentation/server_downloads_section.dart';
import '../../sync/presentation/sync_settings_screen.dart';
import '../../sync/presentation/sync_status_icon.dart';
import '../../tracking/presentation/settings/tracking_settings_screen.dart';
import '../data/local_catalog.dart';
import '../data/local_collection_providers.dart';
import '../data/local_collection_services.dart';
import '../data/local_download_queue.dart';
import '../data/local_library_bridge.dart';
import '../data/local_preferences.dart';
import 'local_settings.dart';
import 'local_source_actions.dart';
import 'local_ui.dart';

/// The More tab in Local mode: this iPhone's settings, in Tachimanga's flat
/// list.
/// A tab's title in the bar of a wide screen, where the other tabs have
/// their search field.
Widget _barTitle(String title) => Padding(
  padding: const EdgeInsetsDirectional.only(start: kDesktopToolbarSlotHPadding),
  child: Text(title),
);

class LocalMoreScreen extends ConsumerStatefulWidget {
  const LocalMoreScreen({super.key});

  @override
  ConsumerState<LocalMoreScreen> createState() => _LocalMoreScreenState();
}

class _LocalMoreScreenState extends ConsumerState<LocalMoreScreen> {
  void _refresh() => ref.read(localLibraryActionsProvider).changed?.call();

  @override
  Widget build(BuildContext context) {
    final topBar = showsMergedTopBar(context);
    return titleTopBarSlot(
      topBar: topBar,
      title: _barTitle(context.l10n.more),
      child: ScrollUnderScaffold(
        // A large title on the left, like the other tabs.
        appBar: topBar
            ? null
            : AppBar(
                centerTitle: ApplePageTitle.centered(context),
                title: ApplePageTitle(context.l10n.more),
              ),
        body: switch (ref.watch(localCollectionServicesProvider)) {
          // Inside the scaffold, whose padding includes the bar.
          AsyncData(value: final services) => Builder(
            builder: (context) => _more(context, services),
          ),
          AsyncError() => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(localCollectionServicesProvider),
              child: Text(context.l10n.retry),
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  Widget _more(BuildContext context, LocalCollectionServices services) {
    // iOS Settings' rounded groups and coloured icons, in the same order as
    // before.
    final ios = settingsUseIOSGroups(context);
    Widget row(
      IconData icon,
      String title,
      VoidCallback onTap, {
      required IconData filled,
      required Color tint,
      String? subtitle,
      Widget? page,
    }) => SettingsGroupRow(
      icon: ios ? filled : icon,
      tint: ios ? tint : null,
      title: title,
      // iOS: the state sits at the row's end, grey, before the chevron.
      subtitle: ios ? null : subtitle,
      value: ios ? subtitle : null,
      trailing: ios && subtitle != null ? null : const SettingsChevron(),
      // On a wide screen the row whose page is open beside the list.
      selected: MoreSplitScope.selected(context, title),
      onTap: page == null
          ? () {
              markMoreRow(context, title);
              onTap();
            }
          : () => openMorePage(context, title, page: page, otherwise: onTap),
    );
    return ListView(
      // From under the bar, which the list scrolls on behind.
      padding: EdgeInsets.fromLTRB(
        0,
        MediaQuery.paddingOf(context).top + 8,
        0,
        scrollBottomInset(context),
      ),
      children: [
        SettingsGroupCard(
          children: [
            Consumer(
              builder: (context, ref, _) {
                final incognito = ref.watch(incognitoModeProvider);
                return SettingsGroupRow(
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
                  onTap: () =>
                      ref.read(incognitoModeProvider.notifier).set(!incognito),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          children: [
            row(
              FluentIcons.options_24_regular,
              context.l10n.general,
              () => openGeneralSettings(context),
              filled: FluentIcons.options_24_filled,
              tint: SettingsTint.gray,
            ),
            row(
              FluentIcons.color_24_regular,
              context.l10n.appearance,
              () => context.push<void>(localAppearanceLocation),
              filled: FluentIcons.color_24_filled,
              tint: SettingsTint.blue,
              page: const AppearanceScreen(),
            ),
            row(
              FluentIcons.library_24_regular,
              context.l10n.library,
              () => openLocalLibrarySettings(
                context,
                // The category list, where categories are added, renamed and
                // deleted, as in Server mode.
                onEditCategories: () => const EditCategoriesRoute().push(
                  MoreSplitScope.paneContext(context) ?? context,
                ),
              ),
              filled: FluentIcons.library_24_filled,
              tint: SettingsTint.red,
            ),
            row(
              FluentIcons.book_open_24_regular,
              context.l10n.reader,
              () => context.push<void>(localReaderSettingsLocation),
              filled: FluentIcons.book_open_24_filled,
              tint: SettingsTint.green,
              page: const ReaderSettingsScreen(),
            ),
            if (translationOnThisPlatform) TranslationSettingsRow(tinted: ios),
            row(
              FluentIcons.puzzle_piece_24_regular,
              context.l10n.extensions,
              () => openLocalBrowseSettings(context, services),
              filled: FluentIcons.puzzle_piece_24_filled,
              tint: SettingsTint.purple,
            ),
            row(
              FluentIcons.arrow_counterclockwise_24_regular,
              localText(context, 'Backup & Restore', 'Backup & Pulihkan'),
              () => openLocalBackups(context, services, onRestored: _refresh),
              filled: FluentIcons.arrow_counterclockwise_24_filled,
              tint: SettingsTint.indigo,
            ),
            _TintedConsumer(
              tint: SettingsTint.cyan,
              builder: (context, ref) => row(
                // Cloud, as in Server mode: the arrows belong to Tracking.
                FluentIcons.cloud_sync_24_regular,
                localText(context, 'Sync', 'Sinkronisasi'),
                () => openSyncSettings(context),
                subtitle: syncMethodStatus(
                  context,
                  ref.watch(syncControllerProvider),
                ),
                filled: FluentIcons.cloud_sync_24_filled,
                tint: SettingsTint.cyan,
              ),
            ),
            // Same page as Server mode; Local signs in to the trackers itself.
            row(
              FluentIcons.arrow_sync_24_regular,
              context.l10n.tracking,
              () => const TrackingSettingsRoute().push<void>(context),
              filled: FluentIcons.arrow_sync_24_filled,
              tint: SettingsTint.orange,
              page: const TrackingSettingsScreen(),
            ),
            row(
              FluentIcons.shield_lock_24_regular,
              context.l10n.securityAndPrivacy,
              () => openSecuritySettings(context),
              filled: FluentIcons.shield_lock_24_filled,
              tint: SettingsTint.blue,
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          children: [
            row(
              FluentIcons.data_trending_24_regular,
              context.l10n.readingInsights,
              () => openLocalReadingInsights(context, services),
              filled: FluentIcons.data_trending_24_filled,
              tint: SettingsTint.pink,
            ),
            row(
              FluentIcons.arrow_download_24_regular,
              context.l10n.downloads,
              () => const MoreDownloadsRoute().push<void>(context),
              filled: FluentIcons.arrow_download_24_filled,
              tint: SettingsTint.teal,
              page: const LocalDownloadsScreen(standalone: true),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          children: [
            row(
              FluentIcons.share_ios_24_regular,
              localText(context, 'Share', 'Bagikan'),
              () => SharePlus.instance.share(
                ShareParams(
                  uri: Uri.parse(KuchieLinks.website),
                  title: 'Kuchie',
                ),
              ),
              filled: FluentIcons.share_ios_24_filled,
              tint: SettingsTint.blue,
            ),
            row(
              FluentIcons.question_circle_24_regular,
              context.l10n.help,
              // Questions are answered on Kuchie's Discord.
              () => launchUrlInWeb(context, KuchieLinks.community),
              filled: FluentIcons.question_circle_24_filled,
              tint: SettingsTint.orange,
            ),
            row(
              FluentIcons.chat_multiple_24_regular,
              localText(context, 'Feedback & forum', 'Masukan & forum'),
              () => launchUrlInWeb(context, KuchieLinks.community),
              filled: FluentIcons.chat_multiple_24_filled,
              tint: SettingsTint.indigo,
            ),
            row(
              FluentIcons.info_24_regular,
              context.l10n.about,
              () => openLocalAbout(context),
              filled: FluentIcons.info_24_filled,
              tint: SettingsTint.gray,
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// Downloads in Local mode: the chapters being saved on this iPhone.
class LocalDownloadsScreen extends ConsumerStatefulWidget {
  const LocalDownloadsScreen({super.key, this.standalone = false});

  /// Opened from More, with a back button; otherwise the Downloads tab.
  final bool standalone;

  @override
  ConsumerState<LocalDownloadsScreen> createState() =>
      _LocalDownloadsScreenState();
}

class _LocalDownloadsScreenState extends ConsumerState<LocalDownloadsScreen> {
  Future<List<LocalSeries>>? _library;
  LocalCollectionServices? _bound;
  bool _openingManga = false;

  void _refresh() {
    ref.read(localLibraryActionsProvider).changed?.call();
    final services = _bound;
    if (services != null && mounted) {
      setState(() {
        _library = services.catalog.list();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = ref.watch(localCollectionServicesProvider).value;
    if (services != null && !identical(services, _bound)) {
      _bound = services;
      _library = services.catalog.list();
    }
    final queue = services?.downloads;
    final leading = widget.standalone
        ? detailBackButton(() => Navigator.of(context).maybePop())
        : null;
    final topBar = showsMergedTopBar(context);
    return titleTopBarSlot(
      topBar: topBar,
      leading: leading,
      title: leading == null
          ? _barTitle(context.l10n.downloads)
          : Text(context.l10n.downloads),
      actions: [
        if (queue != null) ...[
          ListenableBuilder(
            listenable: queue,
            builder: (_, _) => queue.value.isEmpty
                ? const SizedBox.shrink()
                : _clearButton(queue),
          ),
          _settingsButton(),
          const SizedBox(width: kDesktopToolbarSlotHPadding),
        ],
      ],
      child: Scaffold(
        appBar: topBar
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(kToolbarHeight),
                child: queue == null
                    ? SideAppBar(AppBar(title: Text(context.l10n.downloads)))
                    : ListenableBuilder(
                        listenable: queue,
                        builder: (context, _) => detailNavigationBar(
                          context,
                          (leading) => _downloadsBar(leading, queue),
                          back: leading,
                        ),
                      ),
              ),
        body: services == null
            ? const Center(child: CircularProgressIndicator())
            : _downloadsPage(services),
      ),
    );
  }

  Future<void> _openManga(
    LocalCollectionServices services,
    LocalSeries book,
  ) async {
    if (_openingManga) return;
    _openingManga = true;
    try {
      await _openMangaDetail(services, book);
    } catch (error) {
      if (mounted) localFailure(context, error);
    } finally {
      _openingManga = false;
    }
  }

  Future<void> _runQueue(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
    if (mounted) setState(() {});
  }

  Future<void> _openMangaDetail(
    LocalCollectionServices services,
    LocalSeries book,
  ) async {
    final page = await _pushMangaDetail(services, book);
    if (page != null) await page.closed;
    _refresh();
  }

  /// Pushes the manga page for [book] and returns at once, with a future
  /// that completes when the page closes; null when it cannot open.
  Future<({Future<void> closed})?> _pushMangaDetail(
    LocalCollectionServices services,
    LocalSeries book,
  ) async {
    // No extension here reads it: its page comes from the sync server.
    // The same series page as Server mode, for anything in the catalog.
    final index = await ref.read(localLibraryIndexProvider.future);
    final mangaId = localLibraryId(book.id);
    if (!mounted) return null;
    if (index.series.containsKey(mangaId)) {
      return (closed: MangaRoute(mangaId: mangaId).push<void>(context));
    }
    // Read online only: open it from its source.
    final reference = localSeriesReference(book);
    if (reference != null) {
      try {
        final found = await services.sources.resolveSeries(
          reference,
          book.title,
        );
        if (!mounted) return null;
        return (
          closed: openLocalSourceManga(
            context,
            services,
            found.extension,
            found.manga,
          ),
        );
      } on Exception {
        // Falls through to the hint below.
      }
    }
    if (!mounted) return null;
    showAppNotice(
      localText(
        context,
        'Install or enable this extension in Browse to view the manga.',
        'Pasang atau aktifkan ekstensi ini di Jelajahi untuk membuka manga.',
      ),
    );
    return null;
  }

  /// The Downloads bar: title centred, clear queue and settings on the right.
  AppBar _downloadsBar(Widget? leading, LocalDownloadQueue queue) => AppBar(
    leading: leading,
    centerTitle: true,
    title: Text(context.l10n.downloads),
    actions: [
      if (queue.value.isNotEmpty) _clearButton(queue),
      _settingsButton(),
    ],
  );

  Widget _clearButton(LocalDownloadQueue queue) {
    final l10n = context.l10n;
    return AppleGlassToolbarButton(
      id: 'clear-downloads',
      symbol: 'trash',
      label: l10n.confirmClearQueueTitle,
      fallbackIcon: FluentIcons.delete_24_regular,
      onPressed: () async {
        if (await localConfirm(
          context,
          l10n.confirmClearQueueTitle,
          l10n.confirmClearQueueMessage,
        )) {
          await _runQueue(queue.clear);
        }
      },
    );
  }

  Widget _settingsButton() => AppleGlassToolbarButton(
    id: 'download-settings',
    symbol: 'gearshape',
    label: localText(context, 'Download settings', 'Setelan unduhan'),
    fallbackIcon: FluentIcons.settings_24_regular,
    onPressed: () => openLocalDownloadSettings(context),
  );

  /// Opens the titles saved on this iPhone, newest download first.
  Future<void> _openRecentlyDownloaded(LocalCollectionServices services) async {
    await Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => RecentlyDownloadedPage(
          load: () async => [
            for (final entry in await localSavedTitlesNewestFirst(
              services.catalog,
            ))
              (
                cover: LocalSeriesCover(
                  services: services,
                  seriesId: entry.book.id,
                  book: entry.book,
                ),
                title: entry.book.title,
                chapters: entry.book.chapters.length,
                downloadedAt: entry.savedAt,
                onTap: () => unawaited(_openManga(services, entry.book)),
                onLongPress: () => _deleteDownloads(services, entry.book),
              ),
          ],
        ),
      ),
    );
    _refresh();
  }

  Future<void> _chooseConcurrency() async {
    final preferences = LocalPreferences.instance;
    await preferences.load();
    if (!mounted) return;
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

  Widget _downloadsPage(LocalCollectionServices services) {
    final queue = services.downloads;
    final queueActions = ListenableBuilder(
      listenable: Listenable.merge([
        queue,
        LocalPreferences.instance.downloadConcurrency,
      ]),
      builder: (context, _) {
        final jobs = queue.value;
        // The chapter downloading now, else the next one.
        final now =
            jobs
                .where((job) => job.state == LocalDownloadState.downloading)
                .firstOrNull ??
            jobs.firstOrNull;
        return DownloadsQueueActions(
          running: queue.running,
          onToggle: jobs.isEmpty
              ? null
              : () =>
                    _runQueue(queue.running ? queue.pauseAll : queue.resumeAll),
          concurrency: LocalPreferences.instance.downloadConcurrency.value,
          onConcurrency: _chooseConcurrency,
          left: jobs.length,
          progress: now == null || now.pageCount == 0
              ? null
              : now.done / now.pageCount,
          current: now == null
              ? null
              : '${now.request.title}, ${now.request.chapterTitle}',
        );
      },
    );
    final iosHeader = settingsUseIOSGroups(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (iosHeader) queueActions,
        RecentlyDownloadedRow(onTap: () => _openRecentlyDownloaded(services)),
        const ServerDownloadsSection(),
        if (!iosHeader) queueActions,
        Expanded(
          child: ListTopFade(
            child: ValueListenableBuilder(
              valueListenable: queue,
              builder: (context, jobs, _) => FutureBuilder<List<LocalSeries>>(
                future: _library,
                builder: (context, snapshot) {
                  if (jobs.isEmpty) {
                    return Emoticons(title: context.l10n.noDownloads);
                  }
                  final byId = {
                    for (final book in snapshot.data ?? const <LocalSeries>[])
                      book.id: book,
                  };
                  return ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      8,
                      12,
                      scrollBottomInset(context),
                    ),
                    itemCount: jobs.length,
                    itemBuilder: (context, index) {
                      final job = jobs[index];
                      return _QueueRow(
                        services: services,
                        queue: queue,
                        job: job,
                        book: byId[job.request.seriesId],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Deletes every saved chapter of [book] from this iPhone.
  Future<bool> _deleteDownloads(
    LocalCollectionServices services,
    LocalSeries book,
  ) async {
    unawaited(HapticFeedback.mediumImpact());
    if (!await localConfirm(
          context,
          localText(context, 'Delete all downloads?', 'Hapus semua unduhan?'),
          localText(
            context,
            '${book.chapters.length} chapters of ${book.title} will be '
                'removed from this iPhone.',
            '${book.chapters.length} chapter ${book.title} akan dihapus dari '
                'iPhone ini.',
          ),
        ) ||
        !mounted) {
      return false;
    }
    try {
      for (final chapter in book.chapters) {
        await services.catalog.removeChapter(book.id, chapter.id);
      }
    } catch (error) {
      if (mounted) localFailure(context, error);
      return false;
    } finally {
      _refresh();
    }
    return true;
  }
}

/// A title's cover: the reader's own, the saved source cover, the first
/// saved page, then the source's link.
class LocalSeriesCover extends StatelessWidget {
  const LocalSeriesCover({
    super.key,
    required this.services,
    required this.seriesId,
    this.book,
    this.remote,
  });

  final LocalCollectionServices services;
  final String seriesId;
  final LocalSeries? book;
  final Uri? remote;

  static const width = 44.0;
  static const height = 62.0;

  @override
  Widget build(BuildContext context) {
    final file =
        book?.customCover ??
        services.catalog.keptCover(seriesId) ??
        book?.chapters.firstOrNull?.pages.firstOrNull;
    final link = remote ?? book?.source?.cover;
    final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).round();
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.book_outlined),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        height: height,
        child: file != null
            ? Image.file(
                file,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => placeholder,
              )
            : link != null
            ? Image.network(
                link.toString(),
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.services,
    required this.queue,
    required this.job,
    this.book,
  });

  final LocalCollectionServices services;
  final LocalDownloadQueue queue;
  final LocalDownload job;

  /// The title in this iPhone's catalog, for its custom cover.
  final LocalSeries? book;

  @override
  Widget build(BuildContext context) {
    final request = job.request;
    final active =
        job.state == LocalDownloadState.queued ||
        job.state == LocalDownloadState.downloading;
    final status = switch (job.state) {
      LocalDownloadState.queued => localText(
        context,
        'Queued',
        'Dalam antrean',
      ),
      LocalDownloadState.downloading => localText(
        context,
        'Downloading',
        'Mengunduh',
      ),
      LocalDownloadState.paused => localText(context, 'Paused', 'Dijeda'),
      LocalDownloadState.failed => localText(context, 'Failed', 'Gagal'),
    };
    Future<void> action(Future<void> Function() operation) async {
      try {
        await operation();
      } catch (error) {
        if (context.mounted) localFailure(context, error);
      }
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: LocalSeriesCover(
        services: services,
        seriesId: request.seriesId,
        book: book,
        remote: request.source?.cover,
      ),
      title: Text(request.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            job.pageCount == 0
                ? '${request.chapterTitle} · $status'
                : '${request.chapterTitle} · $status · ${job.done}/${job.pageCount}',
          ),
          if (active)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(
                value: job.pageCount == 0 ? null : job.done / job.pageCount,
              ),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: active
                ? localText(context, 'Pause', 'Jeda')
                : localText(context, 'Resume', 'Lanjutkan'),
            icon: Icon(active ? Icons.pause : Icons.play_arrow),
            onPressed: () => action(
              () => active
                  ? queue.pause(request.seriesId, request.chapterId)
                  : queue.resume(request.seriesId, request.chapterId),
            ),
          ),
          IconButton(
            tooltip: localText(context, 'Remove download', 'Hapus unduhan'),
            icon: const Icon(Icons.close),
            onPressed: () async {
              if (await localConfirm(
                    context,
                    localText(
                      context,
                      'Remove from queue?',
                      'Hapus dari antrean?',
                    ),
                    request.chapterTitle,
                  ) &&
                  context.mounted) {
                await action(
                  () => queue.remove(request.seriesId, request.chapterId),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

/// A row that watches a provider, telling its group where the text starts so
/// the line above it lines up with the other rows.
class _TintedConsumer extends ConsumerWidget implements SettingsTintedRow {
  const _TintedConsumer({required this.tint, required this.builder});

  @override
  final Color? tint;
  final Widget Function(BuildContext context, WidgetRef ref) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => builder(context, ref);
}
