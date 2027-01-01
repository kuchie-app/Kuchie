// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// The 2024 slider and progress bars are opted into by a deprecated flag.
// ignore_for_file: deprecated_member_use

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/device_channel.dart';
import 'brand.dart';

/// Kuchie on Android: Material 3 Expressive over the shared theme, whose
/// colours stay as they are.
ThemeData androidTheme(ThemeData base) {
  final colors = base.colorScheme;
  final dark = base.brightness == Brightness.dark;
  final disabledFill = colors.onSurface.withValues(alpha: .1);
  final disabledText = colors.onSurface.withValues(alpha: .38);

  // Buttons are pills that square off while pressed; Material animates it.
  const pressed = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  );
  final buttonShape = WidgetStateProperty.resolveWith<OutlinedBorder>(
    (states) =>
        states.contains(WidgetState.pressed) ? pressed : const StadiumBorder(),
  );
  const buttonText = WidgetStatePropertyAll(
    TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: .1),
  );
  WidgetStateProperty<Color> fill(Color color) =>
      WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled) ? disabledFill : color,
      );
  WidgetStateProperty<Color> ink(Color color) =>
      WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled) ? disabledText : color,
      );

  final text = base.textTheme;
  TextStyle? strong(TextStyle? style) =>
      style?.copyWith(fontWeight: FontWeight.w600);

  return base.copyWith(
    textTheme: text.copyWith(
      headlineLarge: strong(text.headlineLarge),
      headlineMedium: strong(text.headlineMedium),
      headlineSmall: strong(text.headlineSmall),
      titleLarge: strong(text.titleLarge),
      titleMedium: strong(text.titleMedium),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.scrolledUnder)
            ? colors.surfaceContainer
            : colors.surface,
      ),
      titleTextStyle: strong(
        text.titleLarge,
      )?.copyWith(color: colors.onSurface, fontSize: 22),
      systemOverlayStyle: androidSystemBars(base.brightness),
    ),
    navigationBarTheme: base.navigationBarTheme.copyWith(
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          height: 1.33,
          overflow: TextOverflow.ellipsis,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? colors.onSurface
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainer,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
    listTileTheme: base.listTileTheme.copyWith(
      iconColor: colors.onSurfaceVariant,
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Icon(Icons.check_rounded)
            : null,
      ),
    ),
    sliderTheme: SliderThemeData(
      year2023: false,
      activeTrackColor: colors.primary,
      inactiveTrackColor: colors.primary.withValues(alpha: .24),
      thumbColor: colors.primary,
      overlayColor: Colors.transparent,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      year2023: false,
      color: colors.primary,
      linearTrackColor: colors.primary.withValues(alpha: .24),
      circularTrackColor: Colors.transparent,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: base.accent,
      foregroundColor: base.onAccent,
      elevation: 3,
      highlightElevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        side: base.accentEdge,
      ),
      extendedTextStyle: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: fill(base.accent),
        foregroundColor: ink(base.onAccent),
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? BorderSide.none
              : base.accentEdge,
        ),
        elevation: const WidgetStatePropertyAll(0),
        shape: buttonShape,
        textStyle: buttonText,
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: fill(colors.surfaceContainerHigh),
        foregroundColor: ink(colors.primary),
        elevation: const WidgetStatePropertyAll(0),
        shape: buttonShape,
        textStyle: buttonText,
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: ink(colors.primary),
        side: WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
        shape: buttonShape,
        textStyle: buttonText,
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: ink(colors.primary),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide.none),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.secondaryContainer
              : colors.surfaceContainerHigh,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: dark ? 0 : 3,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      titleTextStyle: strong(
        text.titleLarge,
      )?.copyWith(color: colors.onSurface, fontSize: 22),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      dragHandleColor: colors.onSurfaceVariant.withValues(alpha: .4),
      dragHandleSize: const Size(32, 4),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        elevation: const WidgetStatePropertyAll(3),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
        ),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}

/// What a phone with little memory draws instead: a slide without a layer
/// to blend each frame, and a plain ripple instead of the sparkling one,
/// which runs a shader.
ThemeData lightAndroidTheme(ThemeData theme) => theme.copyWith(
  splashFactory: InkRipple.splashFactory,
  pageTransitionsTheme: const PageTransitionsTheme(
    builders: {TargetPlatform.android: _SlideTransitionsBuilder()},
  ),
);

/// Clear bars with icons that read on the page behind them. The page passes
/// behind the navigation buttons under a light veil, which Android draws
/// itself from version 10 on and leaves out when gestures replace the
/// buttons. [onTabBar] is for a bar of Kuchie's own under them, all one
/// colour: no veil.
SystemUiOverlayStyle androidSystemBars(
  Brightness brightness, {
  bool onTabBar = false,
}) {
  final dark = brightness == Brightness.dark;
  final icons = dark ? Brightness.light : Brightness.dark;
  // Before Android 8.1 the buttons are always white.
  final whiteOnly = androidApiLevel < 27;
  final veil = switch (androidApiLevel) {
    >= 29 => Colors.transparent,
    _ when onTabBar && (dark || !whiteOnly) => Colors.transparent,
    _ when dark || whiteOnly => const Color(0x80000000),
    _ => const Color(0xB3FFFFFF),
  };
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: icons,
    statusBarBrightness: brightness,
    systemNavigationBarColor: veil,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: whiteOnly ? Brightness.light : icons,
    systemNavigationBarContrastEnforced: !onTabBar,
  );
}

class _SlideTransitionsBuilder extends PageTransitionsBuilder {
  const _SlideTransitionsBuilder();

  static final _slide = Tween(
    begin: const Offset(1, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: animation.drive(_slide),
    textDirection: Directionality.of(context),
    child: child,
  );
}
