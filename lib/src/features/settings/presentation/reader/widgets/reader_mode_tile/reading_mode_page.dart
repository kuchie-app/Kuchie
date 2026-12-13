// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../../widgets/settings_hero/settings_hero_card.dart';
import 'reader_mode_tile.dart';

void openReadingModePage(BuildContext context) =>
    // The navigator that shows the page it opens from.
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ReadingModePage()));

/// iOS: the reading mode as a page, with a small phone whose pages move the
/// way the picked mode turns them.
class ReadingModePage extends ConsumerWidget {
  const ReadingModePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref.watch(readerModeKeyProvider) ?? ReaderMode.singleHorizontalRTL;
    final options = ReaderMode.displayOrder.sublist(1);
    final legacy = options.indexOf(ReaderMode.continuousHorizontalLTR);
    Widget row(ReaderMode mode) => SettingsCheckRow(
      title: mode.toLocale(context),
      selected: mode == current,
      onTap: () => ref.read(readerModeKeyProvider.notifier).update(mode),
    );
    return SettingsListPage(
      title: context.l10n.readerMode,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color:
                  context.theme.cardTheme.color ??
                  context.theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(26),
            ),
            child: SizedBox(
              height: 200,
              child: Center(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: _PhonePreview(key: ValueKey(current), mode: current),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [for (final mode in options.take(legacy)) row(mode)],
        ),
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [for (final mode in options.skip(legacy)) row(mode)],
        ),
      ],
    );
  }
}

/// A phone with pages that slide sideways, up, or scroll as a strip.
class _PhonePreview extends HookWidget {
  const _PhonePreview({super.key, required this.mode});

  final ReaderMode mode;

  @override
  Widget build(BuildContext context) {
    final loop = useSettingsLoop(
      context,
      period: const Duration(milliseconds: 2400),
      still: 0,
    );
    final colors = context.theme.colorScheme;
    final (dx, dy) = switch (mode) {
      ReaderMode.singleHorizontalLTR ||
      ReaderMode.continuousHorizontalLTR => (-1.0, 0.0),
      ReaderMode.singleHorizontalRTL ||
      ReaderMode.continuousHorizontalRTL => (1.0, 0.0),
      _ => (0.0, -1.0),
    };
    final strip =
        mode == ReaderMode.webtoon || mode == ReaderMode.continuousVertical;
    Widget page(Color color) => Container(
      margin: EdgeInsets.symmetric(
        vertical: mode == ReaderMode.continuousVertical ? 3 : 0,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(strip ? 0 : 4),
      ),
    );
    return Container(
      width: 92,
      height: 170,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AnimatedBuilder(
          animation: loop,
          builder: (context, _) {
            // Rests, then turns one page in .6 of the period.
            final t = Curves.easeInOutCubic.transform(
              ((loop.value - .4) / .6).clamp(0.0, 1.0),
            );
            return LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  for (final (index, color) in [
                    colors.primary,
                    colors.tertiary,
                  ].indexed)
                    Positioned(
                      left: (index - t) * dx * -box.maxWidth,
                      top: (index - t) * dy * -box.maxHeight,
                      width: box.maxWidth,
                      height: box.maxHeight,
                      child: page(color),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
