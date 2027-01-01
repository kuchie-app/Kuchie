import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/panel/panel_rows.dart';
import '../../../../../../widgets/panel/panel_sheet.dart';
import '../../../../../manga_book/presentation/reader/utils/tap_zones.dart';
import '../reader_navigation_layout_tile/reader_navigation_layout_tile.dart';
import '../reader_paged_prefs/reader_paged_prefs.dart';
import '../reader_setting_tiles.dart';
import '../reader_tap_invert/reader_tap_invert.dart';

/// Tap zones for one viewer, as pictures to choose from. Settings and the
/// reader's own sheet both show it.
class ReaderTapZonesEditor extends ConsumerWidget {
  const ReaderTapZonesEditor({
    super.key,
    required this.longStrip,
    this.panel = false,
  });

  final bool longStrip;

  /// On the reader's panel, with its rows.
  final bool panel;

  /// "Default" first, as it is the initial choice; it works as Off.
  static const _layouts = [
    ReaderNavigationLayout.defaultNavigation,
    ReaderNavigationLayout.disabled,
    ReaderNavigationLayout.rightAndLeft,
    ReaderNavigationLayout.lShaped,
    ReaderNavigationLayout.kindlish,
    ReaderNavigationLayout.edge,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved =
        (longStrip
            ? ref.watch(longStripNavigationLayoutKeyProvider)
            : ref.watch(pagedNavigationLayoutKeyProvider)) ??
        ReaderNavigationLayout.defaultNavigation;
    // Default is Disabled in the reader, so it shows as Disabled here.
    final layoutNow = saved == ReaderNavigationLayout.defaultNavigation
        ? ReaderNavigationLayout.disabled
        : saved;
    final invertNow =
        (longStrip
            ? ref.watch(longStripTapInvertKeyProvider)
            : ref.watch(pagedTapInvertKeyProvider)) ??
        TapInvert.none;
    final smaller = ref.watch(smallerTapZonesProvider).ifNull();
    final colors = context.theme.colorScheme;
    final previous = colors.tertiary.withValues(alpha: .7);
    final next = colors.primary.withValues(alpha: .7);

    void setLayout(ReaderNavigationLayout value) => longStrip
        ? ref.read(longStripNavigationLayoutKeyProvider.notifier).update(value)
        : ref.read(pagedNavigationLayoutKeyProvider.notifier).update(value);
    void setInvert(TapInvert value) => longStrip
        ? ref.read(longStripTapInvertKeyProvider.notifier).update(value)
        : ref.read(pagedTapInvertKeyProvider.notifier).update(value);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 204,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final layout in _layouts)
                _TapZoneCard(
                  layout: layout,
                  selected: saved == layout,
                  painter: TapZonePainter(
                    layout: layout,
                    invert: invertNow,
                    smaller: smaller,
                    outline: colors.outline,
                    next: next,
                    previous: previous,
                  ),
                  onTap: () => setLayout(layout),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Legend(
                color: previous,
                label: context.l10n.hotkeyReaderPrevPage,
              ),
              _Legend(color: next, label: context.l10n.hotkeyReaderNextPage),
            ],
          ),
        ),
        if (layoutNow != ReaderNavigationLayout.disabled)
          if (panel)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: PanelCard(
                children: [
                  PanelMenuRow<TapInvert>(
                    title: context.l10n.readerSectionTapInvert,
                    options: [
                      for (final value in TapInvert.values)
                        (value, value.toLocale(context)),
                    ],
                    value: invertNow,
                    onChanged: setInvert,
                  ),
                ],
              ),
            )
          else
            ReaderChoiceChips<TapInvert>(
              label: context.l10n.readerSectionTapInvert,
              values: TapInvert.values,
              selected: invertNow,
              labelOf: (value) => value.toLocale(context),
              onSelected: setInvert,
            ),
      ],
    );
  }
}

class ReaderTapZonesSheet extends StatelessWidget {
  const ReaderTapZonesSheet({super.key, required this.longStrip});

  final bool longStrip;

  @override
  Widget build(BuildContext context) => PanelSheet(
    title: context.l10n.readerSectionTapZones,
    children: [ReaderTapZonesEditor(longStrip: longStrip, panel: true)],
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
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: context.textTheme.bodySmall),
    ],
  );
}

class _TapZoneCard extends StatelessWidget {
  const _TapZoneCard({
    required this.layout,
    required this.selected,
    required this.painter,
    required this.onTap,
  });

  final ReaderNavigationLayout layout;
  final bool selected;
  final CustomPainter painter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? colors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 9 / 16,
                      child: CustomPaint(painter: painter),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    layout.toLocale(context),
                    style: context.textTheme.labelMedium?.copyWith(
                      color: selected ? colors.onPrimaryContainer : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A phone outline with the zones the reader would use, asked from
/// [tapActionForZone] itself.
class TapZonePainter extends CustomPainter {
  const TapZonePainter({
    required this.layout,
    required this.invert,
    required this.smaller,
    required this.outline,
    required this.next,
    required this.previous,
  });

  final ReaderNavigationLayout layout;
  final TapInvert invert;
  final bool smaller;
  final Color outline;
  final Color next;
  final Color previous;

  /// Thirds and quarters, the only places a zone can start, both fall on
  /// this grid.
  static const _cells = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.save();
    canvas.clipRRect(frame);
    final zones = {TapAction.next: Path(), TapAction.previous: Path()};
    final cell = Size(size.width / _cells, size.height / _cells);
    for (var row = 0; row < _cells; row++) {
      for (var column = 0; column < _cells; column++) {
        final origin = Offset(column * cell.width, row * cell.height);
        final action = tapActionForZone(
          position: cell.center(origin),
          size: size,
          layout: layout,
          tapInvert: invert,
          smallerTapZones: smaller,
        );
        zones[action]?.addRect(origin & cell);
      }
    }
    // One path per colour, without seams between the cells.
    void fill(TapAction action, Color color) => canvas.drawPath(
      zones[action]!,
      Paint()
        ..color = color
        ..isAntiAlias = false,
    );
    fill(TapAction.next, next);
    fill(TapAction.previous, previous);
    canvas.restore();
    canvas.drawRRect(
      frame,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(TapZonePainter old) =>
      old.layout != layout ||
      old.invert != invert ||
      old.smaller != smaller ||
      old.outline != outline ||
      old.next != next ||
      old.previous != previous;
}
