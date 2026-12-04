// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

part of '../custom_extensions.dart';

/// Width classes from Material's window size classes: compact < 600,
/// medium 600-839, expanded 840-1199, large 1200-1599, extra-large >= 1600.
enum WindowSizeClass { compact, medium, expanded, large, extraLarge }

extension WindowSizeClassOrder on WindowSizeClass {
  bool operator >=(WindowSizeClass other) => index >= other.index;
  bool operator >(WindowSizeClass other) => index > other.index;
  bool operator <=(WindowSizeClass other) => index <= other.index;
  bool operator <(WindowSizeClass other) => index < other.index;
}

extension ContextExtensions on BuildContext {
  String get location {
    GoRouter router = GoRouter.of(this);
    final RouteMatch lastMatch =
        router.routerDelegate.currentConfiguration.last;
    final RouteMatchList matchList = lastMatch is ImperativeRouteMatch
        ? lastMatch.matches
        : router.routerDelegate.currentConfiguration;
    return matchList.uri.path;
  }

  void get hideKeyboard => FocusScope.of(this).unfocus();

  // Size-only lookups rebuild on resize, not on keyboard or inset changes.
  double get horizontal => MediaQuery.sizeOf(this).shortestSide;

  double get vertical => MediaQuery.sizeOf(this).longestSide;

  Size get mediaQuerySize => MediaQuery.sizeOf(this);

  double get height => mediaQuerySize.height;

  double get width => mediaQuerySize.width;

  double widthScale({double scale = 1}) => scale * width;

  double heightScale({double scale = 1}) => scale * height;

  /// Subtract reducedBy percent, then divide by dividedBy.
  double heightTransformer({double dividedBy = 1, double reducedBy = 0.0}) =>
      (mediaQuerySize.height - ((mediaQuerySize.height / 100) * reducedBy)) /
      dividedBy;

  /// Subtract reducedBy percent, then divide by dividedBy.
  double widthTransformer({double dividedBy = 1, double reducedBy = 0.0}) =>
      (mediaQuerySize.width - ((mediaQuerySize.width / 100) * reducedBy)) /
      dividedBy;

  double ratio({
    double dividedBy = 1,
    double reducedByW = 0.0,
    double reducedByH = 0.0,
  }) =>
      heightTransformer(dividedBy: dividedBy, reducedBy: reducedByH) /
      widthTransformer(dividedBy: dividedBy, reducedBy: reducedByW);

  ThemeData get theme => Theme.of(this);

  Color? get iconColor => theme.iconTheme.color;

  TextTheme get textTheme => Theme.of(this).textTheme;

  MediaQueryData get mediaQuery => MediaQuery.of(this);

  Orientation get orientation => MediaQuery.orientationOf(this);

  bool get isLandscape => orientation == Orientation.landscape;

  double get devicePixelRatio => MediaQuery.devicePixelRatioOf(this);

  double get mediaQueryShortestSide => mediaQuerySize.shortestSide;

  /// A phone on its side: wide, but with no height to spare.
  bool get isLandscapePhone => width >= 600 && height < 500;

  /// Material window size class by width. A phone on its side keeps the
  /// phone's screens.
  WindowSizeClass get windowSizeClass {
    if (width < 600 || isLandscapePhone) return WindowSizeClass.compact;
    if (width < 840) return WindowSizeClass.medium;
    if (width < 1200) return WindowSizeClass.expanded;
    if (width < 1600) return WindowSizeClass.large;
    return WindowSizeClass.extraLarge;
  }

  /// Require 600 px on both axes so landscape phones retain their compact shell.
  bool get usesDesktopShell =>
      windowSizeClass >= WindowSizeClass.medium &&
      mediaQueryShortestSide >= 600;

  /// An iPad keeps the shell's tabs at the top, as iPadOS does, rather than in
  /// a sidebar.
  bool get usesTopTabBar =>
      usesDesktopShell &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS;

  AppLocalizations get l10n => AppLocalizations.of(this)!;

  Locale get currentLocale => Localizations.localeOf(this);

  ColorScheme get colorScheme => Theme.of(this).colorScheme;
}
