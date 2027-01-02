// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/enum.dart';
import '../../../../../../routes/navigation.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/platform/platform_runtime.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../../widgets/newest_switcher_layout.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../reading_widget/reading_widget_preferences.dart';
import '../../../../../security/security_settings_screen.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

/// Appearance › Continue reading widget: how the Home Screen widget looks.
/// The sizes themselves are picked when the widget is added.
class ReadingWidgetSettingsTile extends StatelessWidget {
  const ReadingWidgetSettingsTile({super.key});

  static bool get supported => isMobileRuntime;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'kuchie.readingWidget.settings',
    child: SettingsGroupRow(
      icon: Icons.widgets_outlined,
      title: context.l10n.readingWidgetSettings,
      trailing: const SettingsChevron(),
      onTap: () => Navigator.of(context).push(
        AppPageRoute<void>(
          builder: (_) => const ReadingWidgetSettingsPage(),
        ),
      ),
    ),
  );
}

class ReadingWidgetSettingsPage extends ConsumerWidget {
  const ReadingWidgetSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final style =
        ref.watch(readingWidgetStyleKeyProvider) ?? ReadingWidgetStyle.shelf;
    final next = ref.watch(readingWidgetNextChapterProvider) ?? true;
    final nextNotifier = ref.read(readingWidgetNextChapterProvider.notifier);
    final ios = settingsUseIOSGroups(context);
    return SettingsListPage(
      title: l10n.readingWidgetSettings,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0).onDesktopPageLine(context),
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: ReadingWidgetStage(style: style, next: next),
            ),
          ),
        ),
        SettingsGroupHeading(label: localText(context, 'Style', 'Gaya')),
        SettingsGroupCard(
          children: [
            for (final option in ReadingWidgetStyle.values)
              Semantics(
                identifier: 'kuchie.readingWidget.${option.name}',
                selected: style == option,
                child: SettingsCheckRow(
                  title: switch (option) {
                    ReadingWidgetStyle.shelf => l10n.readingWidgetShelf,
                    ReadingWidgetStyle.list => l10n.readingWidgetList,
                  },
                  subtitle: switch (option) {
                    ReadingWidgetStyle.shelf => l10n.readingWidgetShelfInfo,
                    ReadingWidgetStyle.list => l10n.readingWidgetListInfo,
                  },
                  selected: style == option,
                  onTap: () => ref
                      .read(readingWidgetStyleKeyProvider.notifier)
                      .update(option),
                ),
              ),
          ],
        ),
        SettingsGroupFooter(l10n.readingWidgetStyleFooter),
        // As the Security page parts its groups.
        const SizedBox(height: 26),
        SettingsGroupCard(
          children: [
            Semantics(
              identifier: 'kuchie.readingWidget.next',
              child: SettingsGroupRow(
                title: l10n.readingWidgetNextSetting,
                subtitle: ios ? null : l10n.readingWidgetNextSettingInfo,
                trailing: CompactSwitch(
                  value: next,
                  onChanged: nextNotifier.update,
                ),
                onTap: () => nextNotifier.update(!next),
              ),
            ),
          ],
        ),
        if (ios) SettingsGroupFooter(l10n.readingWidgetNextSettingInfo),
      ],
    );
  }
}

/// The medium widget as the Home Screen shows it, drawn with sample covers
/// so both looks and the next chapter button always show. Changes with the
/// settings below it at once.
class ReadingWidgetStage extends StatelessWidget {
  const ReadingWidgetStage({
    super.key,
    required this.style,
    required this.next,
  });

  final ReadingWidgetStyle style;
  final bool next;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
    // A Home Screen's wallpaper, in the app's indigo.
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF3A2F7A), Color(0xFF15122E), Color(0xFF0B0B12)],
      ),
      borderRadius: BorderRadius.circular(26),
    ),
    child: AspectRatio(
      // The medium widget on a 6.3-inch iPhone: 364 by 170 points.
      aspectRatio: 364 / 170,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.theme.brightness == Brightness.dark
              ? const Color(0xFF1C1C1E)
              : const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(22),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            // Sizes as the widget's, in its 364-point width.
            final unit = box.maxWidth / 364;
            return AnimatedSwitcher(
              layoutBuilder: newestSwitcherLayout,
              duration: const Duration(milliseconds: 180),
              child: KeyedSubtree(
                key: ValueKey((style, next)),
                child: Padding(
                  padding: EdgeInsets.all(14 * unit),
                  child: switch (style) {
                    ReadingWidgetStyle.shelf => _StageShelf(
                      unit: unit,
                      next: next,
                    ),
                    ReadingWidgetStyle.list => _StageList(
                      unit: unit,
                      next: next,
                    ),
                  },
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

const _stageAccent = Color(0xFF7C7BFF);

/// Sample covers: the app's colours, each with a manga panel.
const _stageCovers = [
  (Color(0xFF7C7BFF), Color(0xFF3B2F8F)),
  (Color(0xFFE58FB0), Color(0xFF8A3A62)),
  (Color(0xFF5FC3B5), Color(0xFF1F6B63)),
];

class _StageCover extends StatelessWidget {
  const _StageCover({required this.index, required this.unit, this.child});

  final int index;
  final double unit;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final (light, dark) = _stageCovers[index % _stageCovers.length];
    return ClipRRect(
      borderRadius: BorderRadius.circular(8 * unit),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [light, dark],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Opacity(
                opacity: .35,
                child: Image.asset(
                  'assets/kuchie/island/manga-panel.png',
                  width: 34 * unit,
                  height: 34 * unit,
                  cacheWidth: 120,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
            ?child,
          ],
        ),
      ),
    );
  }
}

/// A line of text, drawn as a bar: the preview shows the layout, not titles.
class _StageLine extends StatelessWidget {
  const _StageLine({
    required this.width,
    required this.height,
    required this.color,
  });

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height / 2),
    ),
  );
}

class _StageBar extends StatelessWidget {
  const _StageBar({
    required this.value,
    required this.color,
    required this.unit,
  });

  final double value;
  final Color color;
  final double unit;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2 * unit),
    child: SizedBox(
      height: 4 * unit,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: color.withValues(alpha: .25)),
          FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: value,
            child: ColoredBox(color: color),
          ),
        ],
      ),
    ),
  );
}

class _StageNext extends StatelessWidget {
  const _StageNext({required this.unit, this.filled = true});

  final double unit;

  /// Inside a shelf cover: no fill, as the cover's shade is behind it.
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
    padding: filled
        ? EdgeInsets.symmetric(horizontal: 8 * unit, vertical: 3 * unit)
        : EdgeInsets.zero,
    decoration: filled
        ? BoxDecoration(
            color: _stageAccent,
            borderRadius: BorderRadius.circular(20 * unit),
          )
        : null,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.play_arrow_rounded, size: 12 * unit, color: Colors.white),
        SizedBox(width: 3 * unit),
        // Shrinks to fit a cover, as the widget's own text does.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              context.l10n.readingWidgetNext,
              maxLines: 1,
              style: TextStyle(
                color: Colors.white,
                fontSize: 11 * unit,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _StageBadge extends StatelessWidget {
  const _StageBadge({required this.unit});

  final double unit;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: 6 * unit, vertical: 2 * unit),
    decoration: BoxDecoration(
      color: _stageAccent,
      borderRadius: BorderRadius.circular(20 * unit),
    ),
    child: Text(
      context.l10n.readingWidgetNew(3),
      style: TextStyle(
        color: Colors.white,
        fontSize: 11 * unit,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
    ),
  );
}

/// Three covers side by side; the first finished, the second with new
/// chapters.
class _StageShelf extends StatelessWidget {
  const _StageShelf({required this.unit, required this.next});

  final double unit;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final ink = context.theme.colorScheme.onSurface.withValues(alpha: .55);
    const progress = [1.0, .35, .6];
    const numbers = ['213', '12', '48'];
    return Row(
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) SizedBox(width: 10 * unit),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: _StageCover(
                      index: i,
                      unit: unit,
                      child: Stack(
                        children: [
                          if (i == 1)
                            Positioned(
                              top: 4 * unit,
                              right: 4 * unit,
                              child: _StageBadge(unit: unit),
                            ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: EdgeInsets.fromLTRB(
                                6 * unit,
                                14 * unit,
                                6 * unit,
                                6 * unit,
                              ),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0x00000000),
                                    Color(0xBF000000),
                                  ],
                                ),
                              ),
                              child: i == 0 && next
                                  ? Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: _StageNext(
                                        unit: unit,
                                        filled: false,
                                      ),
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          numbers[i],
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11 * unit,
                                            fontWeight: FontWeight.w700,
                                            height: 1.2,
                                          ),
                                        ),
                                        SizedBox(height: 3 * unit),
                                        _StageBar(
                                          value: progress[i],
                                          color: Colors.white,
                                          unit: unit,
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 6 * unit),
                _StageLine(width: 62 * unit, height: 7 * unit, color: ink),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The newest large with its cover, the next two below it.
class _StageList extends StatelessWidget {
  const _StageList({required this.unit, required this.next});

  final double unit;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final ink = context.theme.colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 72 * unit,
          child: _StageCover(index: 0, unit: unit),
        ),
        SizedBox(width: 12 * unit),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.readingWidgetName.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _stageAccent,
                        fontSize: 11 * unit,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  _StageBadge(unit: unit),
                ],
              ),
              SizedBox(height: 6 * unit),
              _StageLine(
                width: 170 * unit,
                height: 11 * unit,
                color: ink.withValues(alpha: .8),
              ),
              SizedBox(height: 6 * unit),
              _StageLine(
                width: 110 * unit,
                height: 8 * unit,
                color: ink.withValues(alpha: .4),
              ),
              SizedBox(height: 7 * unit),
              if (next)
                _StageNext(unit: unit)
              else
                _StageBar(value: .7, color: _stageAccent, unit: unit),
              const Spacer(),
              for (final (index, width) in [(1, 120.0), (2, 96.0)]) ...[
                if (index > 1) SizedBox(height: 6 * unit),
                Row(
                  children: [
                    _StageLine(
                      width: width * unit,
                      height: 8 * unit,
                      color: ink.withValues(alpha: .7),
                    ),
                    const Spacer(),
                    _StageLine(
                      width: 44 * unit,
                      height: 7 * unit,
                      color: ink.withValues(alpha: .35),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
