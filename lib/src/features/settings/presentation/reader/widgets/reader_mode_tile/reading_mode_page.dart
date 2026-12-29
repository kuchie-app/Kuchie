// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../routes/navigation.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../../widgets/settings_hero/settings_hero_card.dart';
import 'reader_mode_tile.dart';

void openReadingModePage(BuildContext context) =>
    // The navigator that shows the page it opens from.
    Navigator.of(
      context,
    ).push(AppPageRoute<void>(builder: (_) => const ReadingModePage()));

/// iOS: the reading mode as a page. A small phone shows how the pages
/// move, beside the mode's name and a line on how to turn the page.
class ReadingModePage extends ConsumerWidget {
  const ReadingModePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref.watch(readerModeKeyProvider) ?? ReaderMode.singleHorizontalRTL;
    // Default moves as Webtoon does, which it is.
    final shownMode = current.appWide;
    final theme = context.theme;
    return SettingsListPage(
      title: context.l10n.readerMode,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0).onDesktopPageLine(context),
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
                      child: _PhonePreview(
                        key: ValueKey(shownMode),
                        mode: shownMode,
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.toLocale(context),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _how(context, current),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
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
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [
            for (final mode in ReaderMode.displayOrder)
              SettingsCheckRow(
                title: mode.toLocale(context),
                selected: mode == current,
                onTap: () =>
                    ref.read(readerModeKeyProvider.notifier).update(mode),
              ),
          ],
        ),
        SettingsGroupFooter(
          localText(
            context,
            'Reader settings can still change it for one series.',
            'Setelan reader tetap bisa mengubahnya untuk satu seri.',
          ),
        ),
      ],
    );
  }
}

String _how(BuildContext context, ReaderMode mode) => switch (mode) {
  ReaderMode.defaultReader => localText(
    context,
    'Webtoon: one long strip, no gaps between pages.',
    'Webtoon: satu strip panjang, tanpa jarak antarhalaman.',
  ),
  ReaderMode.singleHorizontalLTR => localText(
    context,
    'Swipe left for the next page.',
    'Geser ke kiri untuk halaman berikutnya.',
  ),
  ReaderMode.singleHorizontalRTL => localText(
    context,
    'Swipe right for the next page, like a printed manga.',
    'Geser ke kanan untuk halaman berikutnya, seperti manga cetak.',
  ),
  ReaderMode.singleVertical => localText(
    context,
    'Swipe up for the next page.',
    'Geser ke atas untuk halaman berikutnya.',
  ),
  ReaderMode.webtoon => localText(
    context,
    'One long strip, no gaps between pages.',
    'Satu strip panjang, tanpa jarak antarhalaman.',
  ),
  ReaderMode.continuousVertical => localText(
    context,
    'One long strip with a gap between pages.',
    'Satu strip panjang dengan jarak antarhalaman.',
  ),
  ReaderMode.continuousHorizontalLTR => localText(
    context,
    'Pages side by side, scroll left.',
    'Halaman berjajar, gulir ke kiri.',
  ),
  ReaderMode.continuousHorizontalRTL => localText(
    context,
    'Pages side by side, scroll right.',
    'Halaman berjajar, gulir ke kanan.',
  ),
};

/// A phone with numbered pages: paged modes slide page 1 out for page 2,
/// strips scroll up without stopping. Light and off hold page 1.
class _PhonePreview extends HookWidget {
  const _PhonePreview({super.key, required this.mode});

  final ReaderMode mode;

  @override
  Widget build(BuildContext context) {
    final strip =
        mode == ReaderMode.webtoon || mode == ReaderMode.continuousVertical;
    final loop = useSettingsLoop(
      context,
      period: Duration(milliseconds: strip ? 4000 : 2400),
      still: 0,
    );
    final colors = context.theme.colorScheme;
    final shades = [colors.primary, SettingsTint.orange];
    final ink = colors.scrim.withValues(alpha: .55);
    Widget page(int number) => Container(
      decoration: BoxDecoration(
        color: shades[(number - 1) % 2],
        borderRadius: BorderRadius.circular(4),
      ),
      alignment: Alignment.center,
      child: Text(
        '$number',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: ink),
      ),
    );
    final (dx, dy) = switch (mode) {
      ReaderMode.singleHorizontalRTL ||
      ReaderMode.continuousHorizontalRTL => (1.0, 0.0),
      ReaderMode.singleVertical => (0.0, -1.0),
      _ => (-1.0, 0.0),
    };
    return Container(
      width: 120,
      height: 210,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.scrim,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.outlineVariant, width: 3),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: LayoutBuilder(
          builder: (context, box) => AnimatedBuilder(
            animation: loop,
            builder: (context, _) {
              if (strip) {
                // Four pages (1, 2, 1, 2), each half the screen, scrolled
                // up by two pages a period so the loop has no seam.
                final gap = mode == ReaderMode.continuousVertical ? 8.0 : 0.0;
                final height = (box.maxHeight - gap) / 2;
                final offset = loop.value * 2 * (height + gap);
                return Stack(
                  children: [
                    for (var index = 0; index < 4; index++)
                      Positioned(
                        left: 4,
                        right: 4,
                        top: index * (height + gap) - offset,
                        height: height,
                        child: page(index % 2 + 1),
                      ),
                  ],
                );
              }
              // Rests on page 1, then turns to page 2 in .6 of the period.
              final t = Curves.easeInOutCubic.transform(
                ((loop.value - .4) / .6).clamp(0.0, 1.0),
              );
              return Stack(
                children: [
                  for (final index in [0, 1])
                    Positioned(
                      left: (index - t) * dx * -box.maxWidth,
                      top: (index - t) * dy * -box.maxHeight,
                      width: box.maxWidth,
                      height: box.maxHeight,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: page(index + 1),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
