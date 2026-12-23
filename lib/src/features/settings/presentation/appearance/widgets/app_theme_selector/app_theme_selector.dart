import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/app_theme.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/app_color_scheme.dart';
import '../../../../../../utils/theme/material_you.dart';
import '../../../../../../utils/theme/theme_tokens.dart';
import '../../../../../../widgets/ios/apple_glass_capability.dart';
import '../is_true_black/is_true_black_tile.dart';
import 'app_theme_providers.dart';

/// A row of theme cards the reader swipes through; the last visible card is
/// cut in half to show that the row scrolls. [title] goes above the cards.
class ThemeSelector extends ConsumerWidget {
  const ThemeSelector({super.key, this.title, this.bleed = 0});

  final Widget? title;

  /// How far the row reaches past its column on each side, so a page with
  /// side padding scrolls the cards to the screen edge instead of cutting
  /// them off mid-air; the first card still lines up with the column.
  final double bleed;

  static const _cardsHeight = 132.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(appThemeKeyProvider) ?? AppTheme.indigoNight;
    final cards = SizedBox(
      height: _cardsHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A half-visible card signals that the row scrolls.
          const slot = 104.0;
          final inset = bleed > 0 ? bleed : 10.0;
          final full = constraints.maxWidth + 2 * bleed;
          final width = full - inset;
          final whole = (width / slot - 0.5).floor().clamp(1, 100);
          final cardWidth = width / (whole + 0.5) - 12;
          final row = ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            children: [
              // Enum indices are persisted; keep display order independent.
              for (final theme in [
                if (wallpaperPalettes.value != null) AppTheme.materialYou,
                ...AppTheme.values.where((t) => t.hasTokens),
                AppTheme.custom,
              ])
                _ThemeCard(
                  theme: theme,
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
    required this.width,
    required this.selected,
    required this.onTap,
  });

  final AppTheme theme;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    // Custom has no fixed tokens; preview its swatch on a neutral background.
    final ColorScheme preview = theme == AppTheme.materialYou
        ? wallpaperPalettes.value!.scheme(brightness)
        : theme == AppTheme.custom
        ? (brightness == Brightness.dark
              ? const ColorScheme.dark()
              : const ColorScheme.light())
        : schemeFromTokens(tokensFor(theme, brightness), brightness);
    final (accent, accent2) = theme == AppTheme.custom
        ? theme.swatch
        : (preview.primary, preview.secondary);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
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
              color: selected ? accent : preview.outline,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _dot(accent),
                  const SizedBox(width: 6),
                  _dot(accent2),
                  const Spacer(),
                  if (selected)
                    Icon(
                      FluentIcons.checkmark_circle_24_filled,
                      size: 18,
                      color: accent,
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

  Widget _dot(Color c) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
  );
}

class CustomColorTile extends ConsumerWidget {
  const CustomColorTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorInt = ref.watch(customThemeColorProvider) ?? 0xFF7C7BFF;
    final color = Color(colorInt);
    return ListTile(
      title: Text(context.l10n.customColor),
      trailing: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
      ),
      onTap: () async {
        final picked = await showColorPickerDialog(
          context,
          color,
          title: Text(context.l10n.customColor),
          pickersEnabled: const {ColorPickerType.wheel: true},
          enableShadesSelection: false,
        );
        if (!context.mounted) return;
        ref.read(customThemeColorProvider.notifier).update(picked.toARGB32());
      },
    );
  }
}
