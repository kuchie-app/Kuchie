import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/navigation.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../utils/motion/motion_tier.dart';
import '../../../widgets/desktop/desktop_page_frame.dart';
import '../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../widgets/server_image.dart';
import '../../local_collection/data/local_backups.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_collection_services.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../local_collection/presentation/local_mode_screens.dart';
import '../../local_collection/presentation/local_settings.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../offline/data/offline_download_providers.dart';
import '../../offline/data/offline_repository.dart';
import '../../security/security_settings_screen.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../../sync/controller/sync_engine_provider.dart';
import '../../sync/presentation/move_to_server_sheet.dart';
import '../data/app_storage.dart';
import '../data/stored_titles.dart';
import 'manage_storage_screen.dart';

void openStorageSettings(BuildContext context) => unawaited(
  detailNavigator(
    context,
  ).push(AppPageRoute<void>(builder: (_) => const StorageScreen())),
);

const _chevron = SettingsChevron();

/// What Kuchie keeps on this device and how to free it, in either mode.
class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});

  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen> {
  LocalCollectionServices? _services;
  AppStorageUsage? _usage;
  DeviceStorage? _device;
  List<StoredTitle> _titles = const [];
  var _busy = false;

  /// Whether the saved server chapters belong to the server in use.
  var _serverInUse = false;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  Future<List<StoredTitle>> _loadTitles(
    LocalCollectionServices services,
  ) async {
    final titles = await localStoredTitles(services);
    if (!mounted || !ref.read(offlineActiveProvider)) return titles;
    return [
      ...titles,
      ...await serverStoredTitles(ref.read(offlineDatabaseProvider)),
    ];
  }

  Future<void> _measure() async {
    try {
      final services = await ref.read(localCollectionServicesProvider.future);
      final usage = await measureAppStorage(services);
      final titles = await _loadTitles(services);
      if (!mounted) return;
      final serverInUse = ref.read(offlineActiveProvider);
      final device = await deviceStorage();
      if (!mounted) return;
      setState(() {
        _services = services;
        _usage = usage;
        _titles = titles;
        _serverInUse = serverInUse;
        _device = device;
      });
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
  }

  /// Runs [action], then says how much space it freed.
  Future<void> _free(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final before = _usage?.total ?? 0;
    try {
      await action();
    } catch (error) {
      if (mounted) localFailure(context, error);
    }
    await _measure();
    if (!mounted) return;
    setState(() => _busy = false);
    final freed = before - (_usage?.total ?? before);
    if (freed <= 0) return;
    final size = formatStorage(freed);
    ref
        .read(toastProvider)
        ?.show(localText(context, '$size freed', '$size dilegakan'));
  }

  /// How chapters are removed: to the end, also where these pages are left
  /// meanwhile.
  Future<void> Function(StoredTitle title, Iterable<StoredChapter> chapters)
  _remover() {
    final container = ProviderScope.containerOf(context, listen: false);
    final catalog = _services!.catalog;
    return (title, chapters) async {
      final book = title.book;
      if (book == null) {
        await cascadeServerDeleteToDevice(container.read, [
          for (final chapter in chapters) int.parse(chapter.id),
        ]);
      } else {
        for (final chapter in chapters.toList()) {
          await catalog.removeChapter(book.id, chapter.id);
        }
      }
      container.read(localLibraryActionsProvider).changed?.call();
    };
  }

  Future<void> _open(StoredTitle title) async {
    final manga = title.manga;
    if (manga != null) {
      unawaited(MangaRoute(mangaId: manga.id).push<void>(context));
      return;
    }
    final id = localLibraryId(title.book!.id);
    final index = await ref.read(localLibraryIndexProvider.future);
    if (mounted && index.series.containsKey(id)) {
      unawaited(MangaRoute(mangaId: id).push<void>(context));
    }
  }

  StorageEntry _entry(StoredTitle title, {required bool local}) {
    final book = title.book;
    final remove = _remover();
    return StorageEntry(
      id: title.id,
      title: title.title,
      bytes: title.bytes,
      date: title.savedAt,
      details: [_chapterCount(title.chapters.length), ?title.source],
      cover: book != null
          ? LocalSeriesCover(
              services: _services!,
              seriesId: book.id,
              book: book,
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: LocalSeriesCover.width,
                height: LocalSeriesCover.height,
                child: ServerImage(
                  imageUrl: title.manga?.thumbnailUrl ?? '',
                  size: const Size(
                    LocalSeriesCover.width,
                    LocalSeriesCover.height,
                  ),
                  fit: BoxFit.cover,
                ),
              ),
            ),
      // The other mode's titles have no page here.
      onOpen: local == (book != null) ? () => _open(title) : null,
      remove: () => remove(title, title.chapters),
    );
  }

  String _chapterCount(int chapters) =>
      context.l10n.seriesMigrateChapterCount(chapters);

  String _summary(int titles, int chapters) {
    final count = context.l10n.localTitleCount(titles);
    return '$count · ${_chapterCount(chapters)}';
  }

  Future<void> _manage(Widget screen) async {
    await detailNavigator(
      context,
    ).push(AppPageRoute<void>(builder: (_) => screen));
    await _measure();
  }

  Future<void> _manageTitles({required bool imported, required bool local}) =>
      _manage(
        ManageStorageScreen(
          onLateRemoval: _measure,
          title: imported
              ? localText(context, 'Imported files', 'File impor')
              : context.l10n.downloads,
          warning: imported
              ? localText(
                  context,
                  "Imported files can't be downloaded again.",
                  'File impor tidak bisa diunduh lagi.',
                )
              : localText(
                  context,
                  'Titles stay in your library and can be downloaded again.',
                  'Judul tetap ada di library dan bisa diunduh lagi.',
                ),
          load: () async => [
            for (final title in await _loadTitles(_services!))
              if (title.imported == imported) _entry(title, local: local),
          ],
        ),
      );

  Future<void> _manageBackups() {
    final automatic = localText(
      context,
      'Automatic backup',
      'Cadangan otomatis',
    );
    final manual = localText(context, 'Backup', 'Cadangan');
    return _manage(
      ManageStorageScreen(
        onLateRemoval: _measure,
        title: context.l10n.backup,
        warning: localText(
          context,
          "Removed backups can't be restored.",
          'Cadangan yang dihapus tidak bisa dipulihkan.',
        ),
        load: () async => [
          for (final backup in await LocalBackups.instance.list())
            StorageEntry(
              id: backup.file.path,
              title: backup.automatic ? automatic : manual,
              bytes: backup.bytes,
              date: backup.createdAt,
              remove: () => LocalBackups.instance.delete(backup.file),
            ),
        ],
      ),
    );
  }

  Future<void> _removeFinished(int chapters, int bytes) async {
    final size = formatStorage(bytes);
    if (!await localConfirm(
          context,
          localText(
            context,
            'Remove finished chapters?',
            'Hapus chapter yang sudah dibaca?',
          ),
          localText(
            context,
            '${context.l10n.localReadChapterCount(chapters)} '
                'removed, which frees $size. Bookmarked chapters and reading '
                'progress stay.',
            '$chapters chapter yang sudah dibaca dihapus dan melegakan $size. '
                'Chapter berpenanda dan progres baca tetap ada.',
          ),
        ) ||
        !mounted) {
      return;
    }
    final remove = _remover();
    await _free(() async {
      for (final title in _titles) {
        if (!title.imported) await remove(title, title.finished);
      }
    });
  }

  Future<void> _clearCovers() async {
    if (!await localConfirm(
          context,
          localText(context, 'Clear saved covers?', 'Hapus cover tersimpan?'),
          localText(
            context,
            'Covers come back from their source when you are online. Covers '
                'you picked yourself stay.',
            'Cover diambil lagi dari sumbernya saat online. Cover pilihanmu '
                'sendiri tetap ada.',
          ),
        ) ||
        !mounted) {
      return;
    }
    await _free(() async {
      await _services!.catalog.clearSourceCovers();
      PaintingBinding.instance.imageCache.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final local = ref.watch(localLibraryActiveProvider);
    final usage = _usage;
    final services = _services;
    final imported = _titles.where((title) => title.imported).toList();
    final downloads = _titles.where((title) => !title.imported).toList();
    final importedBytes = imported.fold(0, (sum, t) => sum + t.bytes);
    final finished = [for (final title in downloads) ...title.finished];
    final finishedBytes = finished.fold(0, (sum, c) => sum + c.bytes);
    final chapters = downloads.fold(0, (sum, t) => sum + t.chapters.length);
    // In Local mode, or with another server, these wait for their server.
    final elsewhere = usage == null || _serverInUse ? 0 : usage.serverDownloads;
    final downloadBytes = usage == null
        ? null
        : usage.downloads + usage.serverDownloads - elsewhere - importedBytes;

    final canMove =
        downloads.any((title) => title.book != null) &&
        ref.read(syncEngineProvider).enabled;

    Widget clear(VoidCallback? onPressed) => TextButton(
      onPressed: _busy ? null : onPressed,
      style: TextButton.styleFrom(
        // Ends where the chevrons of the other rows end.
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(start: 16, end: 6),
      ),
      child: Text(localText(context, 'Clear', 'Hapus')),
    );

    return SettingsListPage(
      title: localText(context, 'Storage', 'Penyimpanan'),
      children: [
        if (settingsUseIOSGroups(context) && usage != null)
          _IOSOverview(
            total: usage.total,
            parts: [
              (context.l10n.downloads, downloadBytes ?? 0, _Shade.downloads),
              (
                localText(context, 'Imported files', 'File impor'),
                importedBytes,
                _Shade.imported,
              ),
              (
                localText(context, 'Covers', 'Cover'),
                usage.covers,
                _Shade.covers,
              ),
              (localText(context, 'Cache', 'Cache'), usage.cache, _Shade.cache),
              (context.l10n.backup, usage.backups, _Shade.backups),
              (
                localText(context, 'App data', 'Data aplikasi'),
                usage.other + elsewhere,
                _Shade.app,
              ),
            ],
          )
        else
          _Overview(total: usage?.total, device: _device),
        if (finishedBytes > 0 || (usage?.cache ?? 0) > 0 || canMove) ...[
          SettingsGroupHeading(
            label: localText(context, 'Free up space', 'Legakan ruang'),
          ),
          SettingsGroupCard(
            children: [
              if (finishedBytes > 0)
                _SizeRow(
                  icon: FluentIcons.checkmark_circle_24_regular,
                  title: localText(
                    context,
                    'Finished chapters',
                    'Chapter selesai dibaca',
                  ),
                  bytes: finishedBytes,
                  detail: _chapterCount(finished.length),
                  trailing: clear(
                    () => _removeFinished(finished.length, finishedBytes),
                  ),
                ),
              _SizeRow(
                shade: _Shade.cache,
                icon: FluentIcons.broom_24_regular,
                title: localText(context, 'Cache', 'Cache'),
                detail: localText(context, 'Safe to clear', 'Aman dihapus'),
                bytes: usage?.cache,
                trailing: clear(
                  services == null || (usage?.cache ?? 0) == 0
                      ? null
                      : () => _free(
                          () => clearAppCache(
                            ProviderScope.containerOf(context, listen: false),
                            services,
                          ),
                        ),
                ),
              ),
              if (canMove)
                SettingsGroupRow(
                  icon: FluentIcons.cloud_arrow_up_24_regular,
                  title: localText(
                    context,
                    'Move to server',
                    'Pindahkan ke server',
                  ),
                  subtitle: localText(
                    context,
                    'The server keeps your downloads',
                    'Server yang menyimpan unduhanmu',
                  ),
                  trailing: _chevron,
                  onTap: () async {
                    if (await showMoveToServerSheet(context)) await _measure();
                  },
                ),
            ],
          ),
        ],
        SettingsGroupHeading(
          label: localText(context, 'What is stored', 'Yang tersimpan'),
        ),
        SettingsGroupCard(
          children: [
            _SizeRow(
              shade: _Shade.downloads,
              icon: FluentIcons.arrow_download_24_regular,
              title: context.l10n.downloads,
              detail: downloads.isEmpty
                  ? null
                  : _summary(downloads.length, chapters),
              bytes: downloadBytes,
              trailing: downloads.isEmpty ? null : _chevron,
              onTap: downloads.isEmpty
                  ? null
                  : () => _manageTitles(imported: false, local: local),
            ),
            if (imported.isNotEmpty)
              _SizeRow(
                shade: _Shade.imported,
                icon: FluentIcons.folder_24_regular,
                title: localText(context, 'Imported files', 'File impor'),
                bytes: importedBytes,
                trailing: _chevron,
                onTap: () => _manageTitles(imported: true, local: local),
              ),
            if (elsewhere > 0)
              _SizeRow(
                shade: _Shade.app,
                icon: FluentIcons.server_24_regular,
                title: localText(
                  context,
                  'Saved from a server',
                  'Tersimpan dari server',
                ),
                detail: localText(
                  context,
                  'Connect to it to manage',
                  'Sambungkan untuk kelola',
                ),
                bytes: elsewhere,
              ),
            _SizeRow(
              shade: _Shade.covers,
              icon: FluentIcons.image_multiple_24_regular,
              title: localText(context, 'Covers', 'Cover'),
              bytes: usage?.covers,
              trailing: clear((usage?.covers ?? 0) == 0 ? null : _clearCovers),
            ),
            if ((usage?.backups ?? 0) > 0)
              _SizeRow(
                shade: _Shade.backups,
                icon: FluentIcons.arrow_counterclockwise_24_regular,
                title: context.l10n.backup,
                bytes: usage?.backups,
                trailing: _chevron,
                onTap: _manageBackups,
              ),
            _SizeRow(
              shade: _Shade.app,
              icon: FluentIcons.settings_24_regular,
              title: localText(context, 'App data', 'Data aplikasi'),
              detail: localText(
                context,
                'Library, extensions, settings',
                'Library, ekstensi, setelan',
              ),
              bytes: usage?.other,
            ),
          ],
        ),
        if (local && services != null) ...[
          const SizedBox(height: 16),
          SettingsGroupCard(
            children: [
              LocalDeleteDataRow(services: services, onDeleted: _measure),
            ],
          ),
        ],
      ],
    );
  }
}

/// How much Kuchie uses, and its share of the device.
class _Overview extends StatelessWidget {
  const _Overview({required this.total, required this.device});

  final int? total;
  final DeviceStorage? device;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colorScheme;
    final total = this.total;
    final device = this.device;
    final kuchie = colors.primary;
    final others = colors.onSurfaceVariant.withValues(alpha: 0.7);
    final free = colors.onSurfaceVariant.withValues(alpha: 0.28);
    return Padding(
      padding: EdgeInsets.fromLTRB(28, 8, 28, 8).onDesktopPageLine(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            total == null ? '…' : formatStorage(total),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            localText(
              context,
              'Used by Kuchie on this iPhone',
              'Dipakai Kuchie di iPhone ini',
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (total != null && device != null) ...[
            const SizedBox(height: 16),
            _bar([
              (total, kuchie),
              (device.total - device.free - total, others),
              (device.free, free),
            ], device.total),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _Legend(color: kuchie, label: 'Kuchie'),
                _Legend(
                  color: others,
                  label: localText(
                    context,
                    'Other apps and system',
                    'Aplikasi lain dan sistem',
                  ),
                ),
                _Legend(
                  color: free,
                  label: localText(
                    context,
                    '${formatStorage(device.free)} free',
                    'Sisa ${formatStorage(device.free)}',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _bar(List<(int, Color)> parts, int total) => ClipRRect(
    borderRadius: BorderRadius.circular(5),
    child: SizedBox(
      height: 10,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (bytes, color) in parts)
            if (bytes > 0)
              Expanded(
                // Even a small share stays visible.
                flex: (bytes * 1000 ~/ total).clamp(8, 1000),
                child: ColoredBox(color: color),
              ),
        ],
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox.square(dimension: 8),
      ),
      const SizedBox(width: 6),
      Text(label, style: context.textTheme.bodySmall),
    ],
  );
}

/// A row with its size under the title and one action on the right, so sizes
/// and actions line up down the page.
class _SizeRow extends StatelessWidget {
  const _SizeRow({
    this.shade,
    required this.icon,
    required this.title,
    required this.bytes,
    this.detail,
    this.trailing,
    this.onTap,
  });

  final IconData icon;

  /// Its colour in the iOS bar: a dot instead of the icon there.
  final Color? shade;
  final String title;

  /// Null while it is being measured.
  final int? bytes;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final bytes = this.bytes;
    final shade = this.shade;
    if (shade != null && IOSSettingsGroupScope.of(context)) {
      // iPhone Storage: a dot in the bar's colour, the size at the end.
      return ListTile(
        leading: Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: shade, shape: BoxShape.circle),
        ),
        minLeadingWidth: 0,
        horizontalTitleGap: 14,
        title: Text(title),
        subtitle: detail == null ? null : Text(detail!),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              bytes == null ? '…' : formatStorage(bytes),
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 16),
            ),
            if (trailing case final trailing?) ...[
              const SizedBox(width: 4),
              trailing,
            ],
          ],
        ),
        onTap: onTap,
      );
    }
    return ListTile(
      leading: Icon(icon, color: colors.onSurfaceVariant),
      title: Text(title),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: bytes == null ? '…' : formatStorage(bytes),
              style: TextStyle(color: colors.onSurface),
            ),
            if (detail != null) TextSpan(text: ' · $detail'),
          ],
        ),
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// The bar's colours, iPhone Storage's own, each kept for one kind of file.
abstract final class _Shade {
  static const downloads = SettingsTint.blue;
  static const imported = SettingsTint.orange;
  static const covers = SettingsTint.teal;
  static const cache = SettingsTint.gray;
  static const backups = SettingsTint.indigo;
  static const app = SettingsTint.darkGray;
}

/// iPhone Storage's card: what Kuchie uses, as one bar split by kind. The bar
/// grows in when the page opens and shrinks a part when it is cleared.
class _IOSOverview extends StatelessWidget {
  const _IOSOverview({required this.total, required this.parts});

  final int total;
  final List<(String, int, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final shown = [
      for (final part in parts)
        if (part.$2 > 0) part,
    ];
    final sum = shown.fold(0, (sum, part) => sum + part.$2);
    final duration = context.motionDuration(const Duration(milliseconds: 700));
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 0).onDesktopPageLine(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.theme.cardTheme.color ?? colors.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localText(context, 'Kuchie uses', 'Dipakai Kuchie'),
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 15),
              ),
              // Counts to the new size when a part is cleared.
              TweenAnimationBuilder<double>(
                tween: Tween(end: total.toDouble()),
                duration: duration,
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => Text(
                  formatStorage(value.round()),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              RepaintBoundary(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(
                    height: 12,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      builder: (context, grow, _) => LayoutBuilder(
                        builder: (context, box) {
                          // Even a small share stays visible; the rest share
                          // what is left, so the parts always fit.
                          final room = box.maxWidth - 1.5 * shown.length;
                          final raw = [
                            for (final part in shown)
                              sum == 0
                                  ? 0.0
                                  : (room * part.$2 / sum).clamp(3.0, room),
                          ];
                          final total = raw.fold(0.0, (a, b) => a + b);
                          final scale = total > room ? room / total : 1.0;
                          return Row(
                            children: [
                              for (final (index, (_, _, color))
                                  in shown.indexed)
                                AnimatedContainer(
                                  duration: duration,
                                  curve: Curves.easeOutCubic,
                                  width: raw[index] * scale * grow,
                                  margin: const EdgeInsetsDirectional.only(
                                    end: 1.5,
                                  ),
                                  color: color,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (final (label, _, color) in shown)
                    _Legend(color: color, label: label),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
