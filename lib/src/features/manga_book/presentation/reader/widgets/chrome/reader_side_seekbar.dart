// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/theme/brand.dart';
import '../../../../../../utils/theme/reader_overlay_colors.dart';
import '../../../../../../widgets/ios/apple_glass_toolbar.dart';
import '../brand_page_seekbar.dart';
import 'apple_glass_reader_slider.dart';

/// The caller positions this bar using measured ChromeExtents to clear the top and bottom chrome.
class ReaderSideSeekBar extends StatelessWidget {
  const ReaderSideSeekBar({
    super.key,
    required this.currentIndex,
    required this.pageCount,
    required this.onChanged,
    required this.onPreviousChapter,
    required this.onNextChapter,
    this.short = false,
    this.atLeft = false,
    this.marks = const [],
    this.onMark,
  });

  /// The bookmarked pages, drawn on the bar. A tap on one calls [onMark]
  /// instead of [onChanged].
  final List<int> marks;
  final ValueChanged<int>? onMark;

  static const double width = 56;

  /// Room for the two chapter buttons of a [short] bar.
  static const double shortWidth = 110;

  /// Room between the bar and the edge of the screen. It centres the bar on the
  /// top bar's outer button.
  static const double inset = 10;

  /// How much further in the corner buttons and the bar sit on a phone on its
  /// side, whose camera cutout reaches into the middle of an edge.
  static double cornerInsetOf(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    return math.max(0, math.max(safe.left, safe.right) - inset);
  }

  final int currentIndex;

  final int pageCount;

  final ValueChanged<int> onChanged;

  /// Null when there is no chapter that way; the button renders disabled.
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;

  /// With little height, the chapter buttons share one line under the bar.
  final bool short;

  /// Which side the bar is on; only matters when [short].
  final bool atLeft;

  @override
  Widget build(BuildContext context) {
    final navSurface = readerNavSurface(context.theme.colorScheme);

    Widget chapterButton({required bool next}) {
      final onPressed = next ? onNextChapter : onPreviousChapter;
      return AppleGlassToolbarButton(
        id: next ? 'reader-next-chapter' : 'reader-previous-chapter',
        symbol: switch ((short, next)) {
          (true, true) => 'chevron.right',
          (true, false) => 'chevron.left',
          (false, true) => 'chevron.down',
          (false, false) => 'chevron.up',
        },
        label: next
            ? context.l10n.hotkeyReaderNextChapter
            : context.l10n.hotkeyReaderPrevChapter,
        dark: true,
        shade: ReaderOverlayColors.glassShade,
        onPressed: onPressed,
        fallback: BrandFilledCircleButton(
          icon: next
              ? FluentIcons.next_24_filled
              : FluentIcons.previous_24_filled,
          quarterTurns: short ? 0 : 1,
          color: navSurface,
          onPressed: onPressed,
        ),
      );
    }

    // Liquid Glass like the chapter buttons around it, when glass is on.
    final slider = AppleGlassReaderSlider(
      vertical: true,
      currentIndex: currentIndex,
      pageCount: pageCount,
      reversed: false,
      shade: ReaderOverlayColors.glassShade,
      onChanged: onChanged,
      marks: marks,
      onMark: onMark,
      fallback: BrandPageSeekBar(
        currentValue: currentIndex,
        maxValue: pageCount,
        onChanged: onChanged,
        marks: marks,
        onMark: onMark,
        axis: Axis.vertical,
        capsuleColor: navSurface,
      ),
    );

    if (short) {
      return Column(
        crossAxisAlignment: atLeft
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: SizedBox(width: width - 10, child: slider),
            ),
          ),
          const Gap(8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              textDirection: TextDirection.ltr,
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [chapterButton(next: false), chapterButton(next: true)],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        chapterButton(next: false),
        const Gap(8),
        Expanded(child: slider),
        const Gap(8),
        chapterButton(next: true),
      ],
    );
  }
}

/// Tells the corner buttons how far in to sit: in line with the side seek bar,
/// and clear of what the phone keeps at the side of the screen.
class ReaderCornerInset extends InheritedWidget {
  const ReaderCornerInset({
    super.key,
    required this.insets,
    required super.child,
  });

  /// Only left and right.
  final EdgeInsets insets;

  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReaderCornerInset>()?.insets ??
      EdgeInsets.zero;

  @override
  bool updateShouldNotify(ReaderCornerInset oldWidget) =>
      insets != oldWidget.insets;
}
