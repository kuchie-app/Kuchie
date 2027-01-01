// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../routes/navigation.dart';
import '../../../../../../routes/router_config.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/motion/motion_tier.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../../widgets/newest_switcher_layout.dart';
import '../../../../../library/presentation/library/controller/library_controller.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

void openDisplayModePage(BuildContext context) => detailNavigator(
  context,
).push(AppPageRoute<void>(builder: (_) => const DisplayModePage()));

/// iOS: the library's display mode as a page, with a small library that
/// takes each shape as it is picked.
class DisplayModePage extends ConsumerWidget {
  const DisplayModePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode =
        ref.watch(libraryDisplayModeProvider) ??
        DBKeys.libraryDisplayMode.initial;
    final duration = context.motionDuration(const Duration(milliseconds: 320));
    return SettingsListPage(
      title: context.l10n.displayMode,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0).onDesktopPageLine(context),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color:
                  context.theme.cardTheme.color ??
                  context.theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(26),
            ),
            child: SizedBox(
              height: 200,
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: AnimatedSwitcher(
                    layoutBuilder: newestSwitcherLayout,
                    duration: duration,
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween(begin: .96, end: 1.0).animate(animation),
                        child: child,
                      ),
                    ),
                    child: _LibraryPreview(key: ValueKey(mode), mode: mode),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [
            for (final option in DisplayMode.libraryDisplayList)
              SettingsCheckRow(
                title: option.toLibraryLocale(context),
                selected: option == mode,
                onTap: () => ref
                    .read(libraryDisplayModeProvider.notifier)
                    .update(option),
              ),
          ],
        ),
        SettingsGroupFooter(
          localText(
            context,
            'The library shows titles this way. Items per row stays on the '
                'Library page.',
            'Perpustakaan menampilkan judul seperti ini. Jumlah per baris tetap '
                'di halaman Library.',
          ),
        ),
      ],
    );
  }
}

/// Covers as coloured blocks and titles as bars, in the picked shape.
class _LibraryPreview extends StatelessWidget {
  const _LibraryPreview({super.key, required this.mode});

  final DisplayMode mode;

  static const _covers = [
    SettingsTint.indigo,
    SettingsTint.orange,
    SettingsTint.teal,
    SettingsTint.pink,
    SettingsTint.green,
    SettingsTint.gray,
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    Widget bar(double width, {double alpha = .8}) => Container(
      width: width,
      height: 7,
      decoration: BoxDecoration(
        color: colors.onSurface.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(4),
      ),
    );
    Widget cover(Color color, {double? width, double? height}) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(18),
      child: switch (mode) {
        DisplayMode.list || DisplayMode.descriptiveList => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, color) in _covers.take(3).indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    cover(
                      color,
                      width: mode == DisplayMode.list ? 28 : 32,
                      height: mode == DisplayMode.list ? 38 : 44,
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(110.0 + index * 20),
                        if (mode == DisplayMode.descriptiveList) ...[
                          const SizedBox(height: 6),
                          bar(160, alpha: .3),
                          const SizedBox(height: 4),
                          bar(120, alpha: .3),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
        _ => LayoutBuilder(
          builder: (context, constraints) {
            const columns = 5;
            const gap = 8.0;
            final comfortable = mode == DisplayMode.comfortableGrid;
            final rowGap = comfortable ? 6.0 : 8.0;
            final aspect = comfortable ? .62 : .72;
            // Two whole rows: as wide as five covers fit, or as the height
            // allows, so no row is cut off.
            final width = math.max(
              0.0,
              math.min(
                (constraints.maxWidth - gap * (columns - 1)) / columns,
                (constraints.maxHeight - rowGap) / 2 * aspect,
              ),
            );
            final covers = [..._covers, ..._covers.reversed];
            Widget tile(Color color) => switch (mode) {
              DisplayMode.comfortableGrid => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cover(color)),
                  const SizedBox(height: 5),
                  bar(34),
                ],
              ),
              DisplayMode.grid => Stack(
                fit: StackFit.expand,
                children: [
                  cover(color),
                  Positioned(left: 5, bottom: 5, child: bar(26, alpha: .95)),
                ],
              ),
              _ => cover(color),
            };
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: rowGap,
                children: [
                  for (var row = 0; row < 2; row++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: gap,
                      children: [
                        for (var column = 0; column < columns; column++)
                          SizedBox(
                            width: width,
                            height: width / aspect,
                            child: tile(covers[row * columns + column]),
                          ),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      },
    );
  }
}
