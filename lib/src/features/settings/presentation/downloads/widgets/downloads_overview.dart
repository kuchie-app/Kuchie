import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/motion/motion_tier.dart';
import '../../../../../utils/platform/platform_runtime.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../../widgets/emoticons.dart';
import '../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../../../../../widgets/ios/ios_settings_group_scope.dart';
import '../../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../../widgets/scroll_bottom_inset.dart';
import '../../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../widgets/settings_group_card/settings_group_card.dart';

/// A title in the Recently Downloaded list, from either collection.
typedef DownloadedItem = ({
  Widget cover,
  String title,
  int chapters,

  /// When its newest chapter finished, or null when unknown.
  DateTime? downloadedAt,
  VoidCallback? onTap,

  /// Offers to delete the title's downloads; true when they were removed.
  Future<bool> Function()? onLongPress,
});

String _recentlyDownloaded(BuildContext context) =>
    localText(context, 'Recently Downloaded', 'Baru Diunduh');

/// Downloads in either mode: what stands above the queue, then the [queue].
/// Without room for both (large text, a low screen, the keyboard up) the top
/// scrolls, and the queue keeps a part of the page.
class DownloadsPageBody extends StatelessWidget {
  const DownloadsPageBody({super.key, required this.top, required this.queue});

  final List<Widget> top;
  final Widget queue;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * .75),
          child: SingleChildScrollView(
            primary: false,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: top,
              ),
            ),
          ),
        ),
        Expanded(child: ListTopFade(child: queue)),
      ],
    ),
  );
}

/// The row at the top of Downloads that opens [RecentlyDownloadedPage].
class RecentlyDownloadedRow extends StatelessWidget {
  const RecentlyDownloadedRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => settingsUseIOSGroups(context)
      ? SettingsGroupCard(
          children: [
            ListTile(
              title: Text(_recentlyDownloaded(context)),
              trailing: const SettingsChevron(),
              onTap: onTap,
            ),
          ],
        )
      : Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: settingsLeading(
                context,
                Icon(FluentIcons.arrow_download_24_regular),
              ),
              title: Text(_recentlyDownloaded(context)),
              trailing: Icon(
                FluentIcons.chevron_right_24_regular,
                color: context.theme.colorScheme.onSurfaceVariant,
              ),
              onTap: onTap,
            ),
            const Divider(height: 1),
          ],
        );
}

/// Resume or pause the queue, and how many chapters download at once.
class DownloadsQueueActions extends StatelessWidget {
  const DownloadsQueueActions({
    super.key,
    required this.running,
    required this.onToggle,
    required this.concurrency,
    required this.onConcurrency,
    this.left = 0,
    this.progress,
    this.current,
  });

  final bool running;

  /// Chapters still in the queue.
  final int left;

  /// How far the chapter now downloading is, 0 to 1.
  final double? progress;

  /// That chapter, as "Series, Chapter".
  final String? current;

  /// Null disables the button, such as with an empty queue.
  final VoidCallback? onToggle;
  final int concurrency;
  final VoidCallback? onConcurrency;

  @override
  Widget build(BuildContext context) {
    if (settingsUseIOSGroups(context)) {
      return _DownloadsHero(
        running: running,
        onToggle: onToggle,
        concurrency: concurrency,
        onConcurrency: onConcurrency,
        left: left,
        progress: progress,
        current: current,
      );
    }
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 4).onDesktopPageLine(context),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: FilledButton.icon(
              style: style,
              onPressed: onToggle,
              icon: Icon(
                running
                    ? FluentIcons.pause_24_filled
                    : FluentIcons.play_24_filled,
                size: 18,
              ),
              label: Text(running ? context.l10n.pause : context.l10n.resume),
            ),
          ),
          Expanded(
            child: FilledButton.icon(
              style: style,
              onPressed: onConcurrency,
              icon: const Icon(FluentIcons.flash_24_filled, size: 18),
              label: Text(
                localText(
                  context,
                  'Concurrent: $concurrency',
                  'Bersamaan: $concurrency',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The queue at a glance on iOS: a ring with the chapter's progress, an
/// arrow that keeps dropping while it downloads, and the same two buttons.
class _DownloadsHero extends HookWidget {
  const _DownloadsHero({
    required this.running,
    required this.onToggle,
    required this.concurrency,
    required this.onConcurrency,
    required this.left,
    required this.progress,
    required this.current,
  });

  final bool running;
  final VoidCallback? onToggle;
  final int concurrency;
  final VoidCallback? onConcurrency;
  final int left;
  final double? progress;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final text = context.theme.textTheme;
    final busy = left > 0;
    final moving = busy && running && context.motionLoops;
    final drop = useAnimationController(
      duration: const Duration(milliseconds: 1600),
    );
    useEffect(() {
      if (moving) {
        drop.repeat();
      } else {
        drop.value = .45;
      }
      return null;
    }, [moving]);
    final accent = busy && !running ? colors.outline : colors.primary;
    final title = !busy
        ? localText(context, 'All done', 'Semua selesai')
        : running
        ? localText(context, 'Downloading', 'Mengunduh')
        : localText(context, 'Paused', 'Dijeda');
    final count = context.l10n.localChaptersLeft(left);
    final line = !busy
        ? localText(context, 'No downloads waiting.', 'Tidak ada antrean.')
        : current == null
        ? count
        : '$count · $current';

    Widget pill(String label, VoidCallback? onTap, {Color? color}) =>
        TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            backgroundColor: colors.surfaceContainerHighest,
            foregroundColor: color ?? colors.onSurface,
            shape: const StadiumBorder(),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 8).onDesktopPageLine(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.theme.cardTheme.color ?? colors.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 96,
                child: CustomPaint(
                  painter: _RingPainter(
                    value: busy ? (progress ?? 0).clamp(0, 1) : 1,
                    track: colors.surfaceContainerHighest,
                    color: busy ? accent : colors.surfaceContainerHighest,
                  ),
                  child: ClipOval(
                    child: Center(
                      child: busy
                          ? AnimatedBuilder(
                              animation: drop,
                              builder: (context, child) {
                                final t = drop.value;
                                final fade = t < .3
                                    ? t / .3
                                    : t > .7
                                    ? (1 - t) / .3
                                    : 1.0;
                                return Opacity(
                                  opacity: running ? fade : .5,
                                  child: Transform.translate(
                                    offset: Offset(0, -12 + 26 * t),
                                    child: child,
                                  ),
                                );
                              },
                              child: Icon(
                                FluentIcons.arrow_down_24_filled,
                                size: 30,
                                color: accent,
                              ),
                            )
                          : Icon(
                              FluentIcons.checkmark_24_filled,
                              size: 32,
                              color: colors.primary,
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
                      title,
                      style: text.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (busy)
                          pill(
                            running ? context.l10n.pause : context.l10n.resume,
                            onToggle,
                            color: colors.primary,
                          ),
                        pill(
                          localText(
                            context,
                            'Concurrent: $concurrency',
                            'Bersamaan: $concurrency',
                          ),
                          onConcurrency,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.track,
    required this.color,
  });

  final double value;
  final Color track;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint);
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * value,
      false,
      paint
        ..color = color
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.track != track ||
      oldDelegate.color != color;
}

/// Titles with saved chapters, newest download first, grouped by day.
class RecentlyDownloadedPage extends StatefulWidget {
  const RecentlyDownloadedPage({super.key, required this.load});

  /// Reads the list again; called on open and on pull to refresh.
  final Future<List<DownloadedItem>> Function() load;

  @override
  State<RecentlyDownloadedPage> createState() => _RecentlyDownloadedPageState();
}

class _RecentlyDownloadedPageState extends State<RecentlyDownloadedPage> {
  late Future<List<DownloadedItem>> _items = widget.load();

  Future<void> _refresh() {
    final next = widget.load();
    setState(() => _items = next);
    return next.then<void>((_) {}, onError: (Object _) {});
  }

  String _dayLabel(BuildContext context, DateTime? date) {
    if (date == null) return localText(context, 'Earlier', 'Sebelumnya');
    final today = DateTime.now().startOfDay;
    final day = date.startOfDay;
    if (day == today) return context.l10n.today;
    if (day == today.subtract(const Duration(days: 1))) {
      return context.l10n.yesterday;
    }
    return date.toDateString;
  }

  @override
  Widget build(BuildContext context) {
    // Pushed with Navigator, so the back button pops this route rather than
    // following the router.
    final back = detailBackButton(() => Navigator.of(context).maybePop());
    final title = Text(_recentlyDownloaded(context));
    final topBar = showsMergedTopBar(context);
    return titleTopBarSlot(
      topBar: topBar,
      leading: back,
      title: title,
      child: ScrollUnderScaffold(
        appBar: topBar
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(kToolbarHeight),
                child: detailNavigationBar(
                  context,
                  (leading) => AppBar(leading: leading, title: title),
                  back: back,
                ),
              ),
        body: FutureBuilder<List<DownloadedItem>>(
          future: _items,
          builder: (context, snapshot) {
            final underBar = topBar ? 0.0 : MediaQuery.paddingOf(context).top;
            if (snapshot.hasError) {
              return Emoticons(
                title: localText(
                  context,
                  'Couldn\'t load downloads',
                  'Gagal memuat unduhan',
                ),
                button: TextButton(
                  onPressed: _refresh,
                  child: Text(context.l10n.retry),
                ),
              );
            }
            final items = snapshot.data;
            if (items == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (items.isEmpty) {
              return RefreshIndicator(
                edgeOffset: underBar,
                onRefresh: _refresh,
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: constraints.maxHeight,
                      child: Emoticons(title: context.l10n.noDownloads),
                    ),
                  ),
                ),
              );
            }
            final rows = <Widget>[];
            String? group;
            for (final item in items) {
              final label = _dayLabel(context, item.downloadedAt);
              if (label != group) {
                group = label;
                rows.add(_DayHeading(label: label, first: rows.isEmpty));
              }
              rows.add(_DownloadedRow(item: item, onRemoved: _refresh));
            }
            return RefreshIndicator(
              edgeOffset: underBar,
              onRefresh: _refresh,
              child: ListView(
                padding: EdgeInsets.only(
                  top: underBar,
                  bottom: scrollBottomInset(context),
                ),
                children: rows,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.label, required this.first});

  final String label;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, first ? 8 : 20, 20, 4),
    child: Text(
      label,
      style: context.textTheme.labelLarge?.copyWith(
        color: context.theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _DownloadedRow extends StatelessWidget {
  const _DownloadedRow({required this.item, required this.onRemoved});

  final DownloadedItem item;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
    leading: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 44,
        height: 62,
        child: ColoredBox(
          color: context.theme.colorScheme.surfaceContainerHighest,
          child: item.cover,
        ),
      ),
    ),
    title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(context.l10n.seriesMigrateChapterCount(item.chapters)),
    trailing: item.onTap == null
        ? null
        : Icon(
            FluentIcons.chevron_right_24_regular,
            color: context.theme.colorScheme.onSurfaceVariant,
          ),
    onTap: item.onTap,
    onLongPress: item.onLongPress == null
        ? null
        : () async {
            if (await item.onLongPress!()) onRemoved();
          },
  );
}

/// One choice in [pickDownloadOption].
typedef DownloadOption<T> = ({T value, String label, String? description});

/// A sheet listing [options] with the [current] one checked.
Future<T?> pickDownloadOption<T>(
  BuildContext context, {
  required String title,
  required List<DownloadOption<T>> options,
  required T current,
  String? note,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheet) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(title, style: sheet.textTheme.titleMedium),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              note,
              style: sheet.textTheme.bodySmall?.copyWith(
                color: sheet.theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final option in options)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(option.label),
                  subtitle: option.description == null
                      ? null
                      : Text(option.description!),
                  trailing: option.value == current
                      ? Icon(
                          FluentIcons.checkmark_24_regular,
                          color: sheet.theme.colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.pop(sheet, option.value),
                ),
            ],
          ),
        ),
      ],
    ),
  ),
);

/// Picks how many chapters download at once, from 1 to [max].
Future<int?> pickDownloadConcurrency(
  BuildContext context, {
  required int current,
  required int max,
  String? note,
}) => pickDownloadOption<int>(
  context,
  title: localText(context, 'Concurrent downloads', 'Unduhan bersamaan'),
  note: note,
  current: current,
  options: [
    for (var value = 1; value <= max; value++)
      (value: value, label: '$value', description: null),
  ],
);

/// Turns background downloads on or off.
Future<bool?> pickBackgroundDownloads(
  BuildContext context, {
  required bool current,
}) => pickDownloadOption<bool>(
  context,
  title: localText(context, 'Background Download', 'Unduh di Latar Belakang'),
  current: current,
  options: [
    (
      value: true,
      label: localText(context, 'Enable', 'Aktif'),
      description: isAndroidRuntime
          ? localText(
              context,
              'Keep going after you leave Kuchie, with a notification',
              'Lanjut setelah keluar Kuchie, dengan notifikasi',
            )
          : localText(
              context,
              'Keep going for the short time iOS allows after you leave Kuchie',
              'Lanjut selama waktu singkat yang diizinkan iOS setelah keluar Kuchie',
            ),
    ),
    (
      value: false,
      label: localText(context, 'Disable', 'Nonaktif'),
      description: localText(
        context,
        'Pause as soon as you leave Kuchie',
        'Jeda begitu keluar dari Kuchie',
      ),
    ),
  ],
);

/// Explains the three download settings, for the help button.
Future<void> showDownloadSettingsHelp(
  BuildContext context, {
  required bool server,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheet) {
    Widget entry(IconData icon, String title, String body) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      leading: settingsLeading(
        context,
        Icon(icon, color: sheet.theme.colorScheme.primary),
      ),
      title: Text(title),
      subtitle: Text(body),
    );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                localText(sheet, 'Download settings', 'Setelan unduhan'),
                style: sheet.textTheme.titleMedium,
              ),
            ),
            entry(
              FluentIcons.flash_24_regular,
              localText(sheet, 'Concurrent downloads', 'Unduhan bersamaan'),
              server
                  ? localText(
                      sheet,
                      'How many sources the server downloads from at once, '
                          'one chapter each. Higher is faster, but some '
                          'sources block many requests.',
                      'Jumlah sumber yang diunduh server sekaligus, satu '
                          'chapter per sumber. Lebih tinggi lebih cepat, tapi '
                          'beberapa sumber memblokir banyak permintaan.',
                    )
                  : localText(
                      sheet,
                      'How many chapters download at the same time. Higher '
                          'is faster, but some sources block many requests.',
                      'Jumlah chapter yang diunduh bersamaan. Lebih tinggi '
                          'lebih cepat, tapi beberapa sumber memblokir banyak '
                          'permintaan.',
                    ),
            ),
            entry(
              FluentIcons.arrow_sync_24_regular,
              localText(
                sheet,
                'Background Download',
                'Unduh di Latar Belakang',
              ),
              server
                  ? localText(
                      sheet,
                      'The server keeps downloading when Kuchie is closed, so '
                          'this is always on.',
                      'Server tetap mengunduh saat Kuchie ditutup, jadi '
                          'setelan ini selalu aktif.',
                    )
                  : isAndroidRuntime
                  ? localText(
                      sheet,
                      'Downloads go on after you leave, with their progress '
                          'in a notification. When this is off, they pause '
                          'and resume when you come back.',
                      'Unduhan tetap berjalan setelah keluar, dengan progres '
                          'di notifikasi. Jika nonaktif, unduhan dijeda lalu '
                          'lanjut saat kembali.',
                    )
                  : localText(
                      sheet,
                      'iOS lets Kuchie keep downloading for a short time after '
                          'you leave. When that ends, or when this is off, '
                          'downloads pause and resume when you come back.',
                      'iOS mengizinkan Kuchie mengunduh sebentar setelah '
                          'keluar. Setelah itu, atau jika nonaktif, unduhan '
                          'dijeda lalu lanjut saat kembali.',
                    ),
            ),
            entry(
              FluentIcons.delete_24_regular,
              localText(
                sheet,
                'Delete download after reading',
                'Hapus unduhan setelah dibaca',
              ),
              server
                  ? localText(
                      sheet,
                      'Removes the chapter you just finished from the server '
                          'once you move on. Pick an older chapter below under '
                          'Server.',
                      'Menghapus chapter yang baru selesai dibaca dari server '
                          'saat lanjut. Pilih chapter yang lebih lama di '
                          'bagian Server di bawah.',
                    )
                  : localText(
                      sheet,
                      'Removes a saved chapter from this iPhone once you '
                          'finish it and close the reader.',
                      'Menghapus chapter tersimpan dari iPhone ini setelah '
                          'selesai dibaca dan reader ditutup.',
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  },
);

/// The help button for the download settings app bar.
Widget downloadSettingsHelpButton(
  BuildContext context, {
  required bool server,
}) => AppleGlassToolbarButton(
  id: 'download-settings-help',
  symbol: 'questionmark.circle',
  label: context.l10n.help,
  fallbackIcon: FluentIcons.question_circle_24_regular,
  onPressed: () => showDownloadSettingsHelp(context, server: server),
);
