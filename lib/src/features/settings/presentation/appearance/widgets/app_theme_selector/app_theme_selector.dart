import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/app_theme.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/app_theme_builder.dart';
import '../../../../../../utils/theme/custom_color.dart';
import '../../../../../../utils/theme/material_you.dart';
import '../../../../../../utils/theme/oklch_contrast.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../is_true_black/is_true_black_tile.dart';
import 'app_theme_providers.dart';
import 'custom_color_picker.dart';

Color _customColor(WidgetRef ref) =>
    Color(ref.watch(customThemeColorProvider) ?? 0xFF7C7BFF);

/// A row of theme cards the reader swipes through; the last visible card is
/// cut in half to show that the row scrolls. [title] goes above the cards.
class ThemeSelector extends HookConsumerWidget {
  const ThemeSelector({super.key, this.title, this.bleed = 0});

  final Widget? title;

  /// How far the row reaches past its column on each side, so a page with
  /// side padding scrolls the cards to the screen edge instead of cutting
  /// them off mid-air; the first card still lines up with the column.
  final double bleed;

  static const _cardsHeight = 132.0;

  /// Between two cards, half of it on each side of a card.
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(appThemeKeyProvider) ?? AppTheme.indigoNight;
    final customColor = _customColor(ref);
    // Enum indices are persisted; keep display order independent.
    final themes = [
      if (wallpaperPalettes.value != null) AppTheme.materialYou,
      ...AppTheme.values.where((t) => t.hasTokens),
      AppTheme.custom,
    ];
    final scroll = useRef<ScrollController?>(null);
    useEffect(
      () =>
          () => scroll.value?.dispose(),
      const [],
    );
    final cards = SizedBox(
      height: _cardsHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A half-visible card signals that the row scrolls.
          const slot = 104.0;
          final inset = bleed > 0 ? bleed - _gap / 2 : 10.0;
          final full = constraints.maxWidth + 2 * bleed;
          final width = full - inset;
          final whole = (width / slot - 0.5).floor().clamp(1, 100);
          final cardWidth = width / (whole + 0.5) - _gap;
          // The row opens with the theme in use in sight, in the middle when
          // there is room on both sides.
          final step = cardWidth + _gap;
          final end = math.max(0.0, step * themes.length + 2 * inset - full);
          final row = ListView(
            controller: scroll.value ??= ScrollController(
              initialScrollOffset:
                  (inset + step * (themes.indexOf(selected) + .5) - full / 2)
                      .clamp(0.0, end),
            ),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            children: [
              for (final theme in themes)
                _ThemeCard(
                  theme: theme,
                  customColor: customColor,
                  width: cardWidth,
                  selected: theme == selected,
                  onTap: () {
                    // Pure black stands on its own: an untouched switch keeps
                    // what it shows now instead of following the theme.
                    if (ref.read(isTrueBlackProvider) == null) {
                      ref
                          .read(isTrueBlackProvider.notifier)
                          .update(
                            effectiveTrueBlack(
                              saved: null,
                              theme: selected,
                              appleGlass: appleGlassEnabled(context),
                            ),
                          );
                    }
                    ref.read(appThemeKeyProvider.notifier).update(theme);
                  },
                ),
            ],
          );
          if (bleed == 0) return row;
          return OverflowBox(minWidth: full, maxWidth: full, child: row);
        },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 0, 16, 12),
            child: title,
          ),
        Padding(
          padding: EdgeInsets.only(top: title == null ? 12 : 0, bottom: 16),
          child: cards,
        ),
      ],
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.theme,
    required this.customColor,
    required this.width,
    required this.selected,
    required this.onTap,
  });

  final AppTheme theme;
  final Color customColor;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = schemeFor(theme, Theme.of(context).brightness, customColor);
    final (accent, accent2) = theme == AppTheme.custom
        ? (customColor, preview.secondary)
        : (preview.primary, preview.secondary);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ThemeSelector._gap / 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: width,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: preview.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? preview.primary : preview.outline,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _dot(accent, preview),
                  const SizedBox(width: 6),
                  _dot(accent2, preview),
                  const Spacer(),
                  if (selected)
                    Icon(
                      FluentIcons.checkmark_circle_24_filled,
                      size: 18,
                      color: preview.primary,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(height: 8, width: 64, color: preview.onSurface),
              const SizedBox(height: 6),
              Container(height: 8, width: 44, color: preview.onSurfaceVariant),
              const Spacer(),
              Text(
                theme.label(context),
                style: TextStyle(color: preview.onSurface, fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color, ColorScheme preview) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      // White would be gone on a white card.
      border: contrastRatio(color, preview.surface) < 1.5
          ? Border.all(color: preview.outline)
          : null,
    ),
  );
}

class CustomColorTile extends ConsumerWidget {
  const CustomColorTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = _customColor(ref);
    final colors = context.theme.colorScheme;
    final code = '#${hexOf(color)}';
    return SettingsGroupRow(
      title: context.l10n.customColor,
      subtitle: settingsUseAndroidGroups ? code : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!settingsUseAndroidGroups)
            Text(
              code,
              style: TextStyle(fontSize: 16, color: colors.onSurfaceVariant),
            ),
          const SizedBox(width: 10),
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: colors.outline),
            ),
          ),
          const SizedBox(width: 4),
          const SettingsChevron(),
        ],
      ),
      onTap: () async {
        final picked = await showCustomColorPicker(context, color);
        if (picked == null || !context.mounted) return;
        ref.read(customThemeColorProvider.notifier).update(picked.toARGB32());
      },
    );
  }
}
