// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../constants/navigation_bar_data.dart';
import '../../features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import '../../features/offline/data/offline_nav_status.dart';
import '../../utils/platform/platform_runtime.dart';
import '../../utils/theme/android_theme.dart';
import 'apple_liquid_glass_tab_bar.dart';
import 'nav_badges.dart';
import 'nav_motion_icon.dart';

class SmallScreenNavigationBar extends ConsumerWidget {
  const SmallScreenNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.glassLayout = false,
    this.tabs,
    this.small,
  });

  /// Draws the glass bar small while it holds true.
  final ValueListenable<bool>? small;

  /// The tabs to show, in order; defaults to the built-in list.
  final List<NavigationBarData>? tabs;

  final int selectedIndex;
  final bool glassLayout;
  final void Function(int) onDestinationSelected;

  NavigationDestination getNavigationDestination(
    BuildContext context,
    NavigationBarData data,
    bool selected,
    bool downloadsPaused,
    int extensionUpdates,
  ) {
    final icon = NavMotionIcon(data, selected: selected);
    return NavigationDestination(
      icon: badgedNavIcon(icon, data, downloadsPaused, extensionUpdates),
      label: data.label(context),
      tooltip: data.label(context),
    );
  }

  /// The theme's label style, small enough for the widest label to fit its
  /// tab: a phone 360 dp wide cuts "Perpustakaan" to "Perpustak…" otherwise.
  /// All labels share one size, never drawn below 9 dp.
  WidgetStateProperty<TextStyle?>? _fittingLabelStyle(
    BuildContext context,
    List<String> labels,
  ) {
    final theme = Theme.of(context);
    final style = theme.navigationBarTheme.labelTextStyle;
    final selected = style?.resolve({WidgetState.selected});
    final size = selected?.fontSize;
    if (selected == null || size == null || labels.isEmpty) return style;
    // The bar itself stops enlarging its labels at 1.3.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final measured = (theme.textTheme.bodyMedium ?? const TextStyle())
        .merge(selected)
        .copyWith(
          fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
        );
    final widest = labels
        .map(
          (label) => TextPainter.computeMaxIntrinsicWidth(
            text: TextSpan(text: label, style: measured),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          ),
        )
        .reduce(max);
    final room =
        (MediaQuery.sizeOf(context).width -
                MediaQuery.paddingOf(context).horizontal) /
            labels.length -
        2;
    if (widest <= room) return style;
    final factor = max(room / widest, 9 / scaler.scale(size));
    if (factor >= 1) return style;
    return WidgetStateProperty.resolveWith((states) {
      final base = style!.resolve(states);
      return base?.copyWith(
        fontSize: (base.fontSize ?? size) * factor,
        letterSpacing:
            (base.letterSpacing ?? measured.letterSpacing ?? 0) * factor,
      );
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadsPaused = ref.watch(downloadsPausedBadgeProvider);
    final extensionUpdates =
        ref.watch(extensionUpdateBadgeCountProvider).value ?? 0;
    final navList =
        tabs ??
        (glassLayout
            ? NavigationBarData.glassPhoneNavList
            : NavigationBarData.getNavList(context));
    Widget standardBar(BuildContext context) => NavigationBar(
      selectedIndex: selectedIndex,
      labelBehavior: navList.every((tab) => tab.label(context).isEmpty)
          ? NavigationDestinationLabelBehavior.alwaysHide
          : null,
      labelTextStyle: _fittingLabelStyle(context, [
        for (final tab in navList) tab.label(context),
      ]),
      onDestinationSelected: onDestinationSelected,
      destinations: [
        for (var i = 0; i < navList.length; i++)
          getNavigationDestination(
            context,
            navList[i],
            i == selectedIndex,
            downloadsPaused,
            extensionUpdates,
          ),
      ],
    );
    if (!glassLayout) {
      if (!isAndroidRuntime) return standardBar(context);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: androidSystemBars(Theme.of(context).brightness, onTabBar: true),
        child: standardBar(context),
      );
    }
    return AppleLiquidGlassTabBar(
      tabs: navList,
      selectedIndex: selectedIndex,
      downloadsPaused: downloadsPaused,
      extensionUpdates: extensionUpdates,
      onDestinationSelected: onDestinationSelected,
      small: small,
    );
  }
}
