import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/motion_tier.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../../widgets/newest_switcher_layout.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../../widgets/settings_hero/settings_hero_card.dart';
import '../reader_navigation_layout_tile/reader_navigation_layout_tile.dart';
import '../reader_paged_prefs/reader_paged_prefs.dart';
import '../reader_setting_tiles.dart';
import '../reader_tap_invert/reader_tap_invert.dart';
import 'reader_tap_zones_editor.dart';

/// iOS: tap zones as a phone with the zones in colour beside a legend, then
/// the layouts as a list. The zones come from the reader's own code.
class ReaderTapZonesIOS extends ConsumerWidget {
  const ReaderTapZonesIOS({super.key, required this.longStrip});

  final bool longStrip;

  /// The mockup's order, under "Default", which is Disabled.
  static const _layouts = [
    ReaderNavigationLayout.defaultNavigation,
    ReaderNavigationLayout.lShaped,
    ReaderNavigationLayout.kindlish,
    ReaderNavigationLayout.edge,
    ReaderNavigationLayout.rightAndLeft,
    ReaderNavigationLayout.disabled,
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
    final theme = context.theme;

    void setLayout(ReaderNavigationLayout value) => longStrip
        ? ref.read(longStripNavigationLayoutKeyProvider.notifier).update(value)
        : ref.read(pagedNavigationLayoutKeyProvider.notifier).update(value);
    void setInvert(TapInvert value) => longStrip
        ? ref.read(longStripTapInvertKeyProvider.notifier).update(value)
        : ref.read(pagedTapInvertKeyProvider.notifier).update(value);

    Widget legend(Color color, String label) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
          ).onDesktopPageLine(context),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color:
                  theme.cardTheme.color ?? theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: RepaintBoundary(
                      child: _ZonesPhone(
                        layout: layoutNow,
                        invert: invertNow,
                        smaller: smaller,
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          saved.toLocale(context),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        legend(
                          SettingsTint.orange,
                          context.l10n.hotkeyReaderPrevPage,
                        ),
                        legend(
                          SettingsTint.blue,
                          context.l10n.hotkeyReaderNextPage,
                        ),
                        legend(
                          SettingsTint.darkGray,
                          localText(context, 'Menu', 'Menu'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [
            for (final layout in _layouts)
              SettingsCheckRow(
                title: layout.toLocale(context),
                selected: layout == saved,
                onTap: () => setLayout(layout),
              ),
          ],
        ),
        if (layoutNow != ReaderNavigationLayout.disabled) ...[
          const SizedBox(height: 16),
          SettingsGroupCard(
            children: [
              ReaderChoiceChips<TapInvert>(
                label: context.l10n.readerSectionTapInvert,
                values: TapInvert.values,
                selected: invertNow,
                labelOf: (value) => value.toLocale(context),
                onSelected: setInvert,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The phone: menu grey behind, previous and next on top, and three taps
/// (left, right, middle) one after another while animations loop.
class _ZonesPhone extends HookWidget {
  const _ZonesPhone({
    required this.layout,
    required this.invert,
    required this.smaller,
  });

  final ReaderNavigationLayout layout;
  final TapInvert invert;
  final bool smaller;

  @override
  Widget build(BuildContext context) {
    final loop = useSettingsLoop(
      context,
      period: const Duration(seconds: 3),
      still: 0,
    );
    final colors = context.theme.colorScheme;
    final off = layout == ReaderNavigationLayout.disabled;
    return Container(
      width: 150,
      height: 262,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.outlineVariant, width: 3),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AnimatedSwitcher(
          layoutBuilder: newestSwitcherLayout,
          duration: context.motionDuration(const Duration(milliseconds: 300)),
          child: Stack(
            key: ValueKey((layout, invert, smaller)),
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: off
                    ? colors.surfaceContainerHighest
                    : SettingsTint.darkGray,
              ),
              CustomPaint(
                painter: TapZonePainter(
                  layout: layout,
                  invert: invert,
                  smaller: smaller,
                  outline: Colors.transparent,
                  next: SettingsTint.blue,
                  previous: SettingsTint.orange,
                ),
              ),
              if (!off && context.motionLoops)
                AnimatedBuilder(
                  animation: loop,
                  builder: (context, _) {
                    final step = (loop.value * 3).floor().clamp(0, 2);
                    final within = loop.value * 3 - step;
                    // Grows in, then fades out within its third.
                    final opacity = within < .2
                        ? within / .2
                        : (1 - (within - .2) / .5).clamp(0.0, 1.0);
                    return Align(
                      alignment: Alignment(const [-.66, .66, 0.0][step], 0),
                      child: Opacity(
                        opacity: opacity,
                        child: Transform.scale(
                          scale: .6 + .4 * (within / .2).clamp(0.0, 1.0),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.onSurface.withValues(alpha: .55),
                              border: Border.all(
                                color: colors.surface.withValues(alpha: .6),
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
