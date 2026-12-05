import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import 'download_island_preference.dart';

class DownloadIslandSettingsTile extends StatelessWidget {
  const DownloadIslandSettingsTile({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'kuchie.island.settings',
    child: SettingsGroupRow(
      icon: Icons.download_for_offline_outlined,
      title: context.l10n.downloadIslandTitle,
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => showAppBottomSheet<void>(
        context: context,
        constraints: const BoxConstraints(maxWidth: 520),
        builder: (_) => const _DownloadIslandSheet(),
      ),
    ),
  );
}

class _DownloadIslandSheet extends StatefulWidget {
  const _DownloadIslandSheet();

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

  @override
  Widget build(BuildContext context) {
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
                        label: switch (option) {
                          DownloadIslandVariant.kiriRing =>
                            l10n.downloadIslandKiriRing,
                          DownloadIslandVariant.kiriPercentage =>
                            l10n.downloadIslandKiriPercentage,
                          DownloadIslandVariant.scarf =>
                            l10n.downloadIslandScarf,
                          DownloadIslandVariant.mangaPanel =>
                            l10n.downloadIslandMangaPanel,
                        },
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
