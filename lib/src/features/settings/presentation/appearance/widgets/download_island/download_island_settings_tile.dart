import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../routes/navigation.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../../widgets/settings_hero/settings_hero_card.dart';
import 'download_island_preference.dart';

class DownloadIslandSettingsTile extends StatelessWidget {
  const DownloadIslandSettingsTile({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'kuchie.island.settings',
    child: SettingsGroupRow(
      icon: Icons.download_for_offline_outlined,
      title: context.l10n.downloadIslandTitle,
      trailing: const SettingsChevron(),
      // iOS: its own page with the island and the Lock Screen moving.
      onTap: settingsUseIOSGroups(context)
          ? () => Navigator.of(context).push(
              AppPageRoute<void>(
                builder: (_) => const _DownloadIslandSheet(page: true),
              ),
            )
          : () => showAppBottomSheet<void>(
              context: context,
              constraints: const BoxConstraints(maxWidth: 520),
              builder: (_) => const _DownloadIslandSheet(),
            ),
    ),
  );
}

class _DownloadIslandSheet extends StatefulWidget {
  const _DownloadIslandSheet({this.page = false});

  /// iOS: a settings page with a large preview instead of a sheet.
  final bool page;

  @override
  State<_DownloadIslandSheet> createState() => _DownloadIslandSheetState();
}

class _DownloadIslandSheetState extends State<_DownloadIslandSheet> {
  DownloadIslandVariant? _selected;
  bool _busy = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final selected = await DownloadIslandPreference.read();
      if (mounted) setState(() => _selected = selected);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    } on MissingPluginException {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose(DownloadIslandVariant variant) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await DownloadIslandPreference.write(variant);
      if (mounted) setState(() => _selected = variant);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    } on MissingPluginException {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(DownloadIslandVariant option) => switch (option) {
    DownloadIslandVariant.kiriRing => context.l10n.downloadIslandKiriRing,
    DownloadIslandVariant.kiriPercentage =>
      context.l10n.downloadIslandKiriPercentage,
    DownloadIslandVariant.scarf => context.l10n.downloadIslandScarf,
    DownloadIslandVariant.mangaPanel => context.l10n.downloadIslandMangaPanel,
  };

  Widget _page(BuildContext context) {
    final l10n = context.l10n;
    final selected = _selected;
    return SettingsListPage(
      title: l10n.downloadIslandTitle,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0).onDesktopPageLine(context),
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: _IslandStage(
                variant: selected ?? DownloadIslandVariant.kiriRing,
              ),
            ),
          ),
        ),
        SettingsGroupHeading(label: localText(context, 'Style', 'Gaya')),
        if (_busy && selected == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (selected != null)
          SettingsGroupCard(
            children: [
              for (final option in DownloadIslandVariant.values)
                Semantics(
                  identifier: 'kuchie.island.${option.id}',
                  selected: selected == option,
                  child: SettingsCheckRow(
                    title: _label(option),
                    selected: selected == option,
                    onTap: () {
                      if (!_busy && selected != option) _choose(option);
                    },
                  ),
                ),
            ],
          ),
        if (_failed)
          SettingsGroupCard(
            children: [
              Semantics(
                liveRegion: true,
                child: ListTile(
                  title: Text(l10n.downloadIslandUnavailable),
                  trailing: selected == null
                      ? TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  setState(() {
                                    _busy = true;
                                    _failed = false;
                                  });
                                  _read();
                                },
                          child: Text(l10n.retry),
                        )
                      : null,
                ),
              ),
            ],
          ),
        SettingsGroupFooter(
          localText(
            context,
            'Shown while chapters download. Pick a style and the preview above changes at once.',
            'Tampil saat chapter diunduh. Pilih gaya dan pratinjau di atas langsung berubah.',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.page) return _page(context);
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppSheetHeader(title: l10n.downloadIslandTitle),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text(
                    localText(
                      context,
                      'Shown at the top of the screen while chapters download.',
                      'Tampil di atas layar saat chapter diunduh.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_selected != null)
                  for (final option in DownloadIslandVariant.values)
                    Semantics(
                      identifier: 'kuchie.island.${option.id}',
                      selected: _selected == option,
                      child: _IslandOption(
                        variant: option,
                        label: _label(option),
                        selected: _selected == option,
                        onTap: _busy || _selected == option
                            ? null
                            : () => _choose(option),
                      ),
                    ),
                if (_failed)
                  Semantics(
                    liveRegion: true,
                    child: ListTile(
                      title: Text(l10n.downloadIslandUnavailable),
                      trailing: _selected == null
                          ? TextButton(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      setState(() {
                                        _busy = true;
                                        _failed = false;
                                      });
                                      _read();
                                    },
                              child: Text(l10n.retry),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One choice: a small picture of the Dynamic Island with this style, its name
/// and a check when chosen.
class _IslandOption extends StatelessWidget {
  const _IslandOption({
    required this.variant,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final DownloadIslandVariant variant;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: selected ? colors.secondaryContainer : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                ExcludeSemantics(child: DownloadIslandPreview(variant)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 24,
                  child: selected
                      ? Icon(Icons.check_rounded, color: colors.primary)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The top of an iPhone with the compact Dynamic Island the way
/// `DownloadLiveActivityWidget.swift` draws [variant] mid-download.
class DownloadIslandPreview extends StatelessWidget {
  const DownloadIslandPreview(this.variant, {super.key});

  final DownloadIslandVariant variant;

  static const _progress = 0.62;
  static const _ring = Color(0xFFD1B8F7);

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    const textStyle = TextStyle(
      color: white,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
      height: 1,
    );
    final glyph = Image.asset(
      switch (variant) {
        DownloadIslandVariant.kiriRing ||
        DownloadIslandVariant.kiriPercentage =>
          'assets/kuchie/island/kiri-face.png',
        DownloadIslandVariant.scarf =>
          'assets/kuchie/island/bookmark-scarf.png',
        DownloadIslandVariant.mangaPanel =>
          'assets/kuchie/island/manga-panel.png',
      },
      width: 18,
      height: 18,
      cacheWidth: 54,
      filterQuality: FilterQuality.medium,
    );
    final trailing = switch (variant) {
      DownloadIslandVariant.kiriRing ||
      DownloadIslandVariant.scarf => const SizedBox.square(
        dimension: 16,
        child: CustomPaint(painter: _RingPainter(_progress, _ring)),
      ),
      DownloadIslandVariant.kiriPercentage => const Text(
        '62%',
        style: textStyle,
      ),
      DownloadIslandVariant.mangaPanel => const Text('3', style: textStyle),
    };
    return Container(
      width: 116,
      height: 46,
      decoration: BoxDecoration(
        color: const Color(0xFF2C2C30),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 100,
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF000000),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [glyph, const Spacer(), trailing, const SizedBox(width: 2)],
        ),
      ),
    );
  }
}

/// iOS page preview: the Dynamic Island and a Lock Screen card mid-download
/// in [variant]'s style. The ring fills and starts over while animations
/// loop; otherwise it holds at 64%.
class _IslandStage extends HookWidget {
  const _IslandStage({required this.variant});

  final DownloadIslandVariant variant;

  static const _ink = Color(0xFFD1B8F7);

  @override
  Widget build(BuildContext context) {
    final loop = useSettingsLoop(
      context,
      period: const Duration(seconds: 4),
      still: .64,
    );
    const white = Color(0xFFFFFFFF);
    final grey = white.withValues(alpha: .6);
    Widget glyph(double size) => Image.asset(
      switch (variant) {
        DownloadIslandVariant.kiriRing ||
        DownloadIslandVariant.kiriPercentage =>
          'assets/kuchie/island/kiri-face.png',
        DownloadIslandVariant.scarf =>
          'assets/kuchie/island/bookmark-scarf.png',
        DownloadIslandVariant.mangaPanel =>
          'assets/kuchie/island/manga-panel.png',
      },
      width: size,
      height: size,
      cacheWidth: (size * 3).round(),
      filterQuality: FilterQuality.medium,
    );
    final left = localText(context, '3 left', 'sisa 3');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0B12),
        borderRadius: BorderRadius.circular(26),
      ),
      child: AnimatedBuilder(
        animation: loop,
        builder: (context, _) {
          final progress = loop.value;
          const label = TextStyle(
            color: _ink,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          );
          final trailing = switch (variant) {
            DownloadIslandVariant.kiriRing ||
            DownloadIslandVariant.scarf => SizedBox.square(
              dimension: 22,
              child: CustomPaint(painter: _RingPainter(progress, _ink)),
            ),
            DownloadIslandVariant.kiriPercentage => Text(
              '${(progress * 100).round()}%',
              style: label,
            ),
            DownloadIslandVariant.mangaPanel => Text(left, style: label),
          };
          return Column(
            children: [
              Container(
                width: 300,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF000000),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF1F1F27)),
                ),
                child: Row(children: [glyph(24), const Spacer(), trailing]),
              ),
              const SizedBox(height: 26),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xE62C2C30),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 60,
                      decoration: BoxDecoration(
                        color: const Color(0xFF3A3A3C),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            localText(context, 'Downloading', 'Mengunduh'),
                            style: const TextStyle(
                              color: white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            localText(
                              context,
                              'Chapter 12 · 3 left',
                              'Chapter 12 · sisa 3',
                            ),
                            style: TextStyle(color: grey, fontSize: 14),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 5,
                              color: _ink,
                              backgroundColor: const Color(0xFF48484A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    glyph(24),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                localText(
                  context,
                  'Dynamic Island and Lock Screen',
                  'Dynamic Island dan Layar Kunci',
                ),
                style: TextStyle(color: grey, fontSize: 14),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0x47FFFFFF);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color;
    final inner = rect.deflate(1);
    canvas.drawOval(inner, track);
    canvas.drawArc(inner, -math.pi / 2, 2 * math.pi * progress, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}
