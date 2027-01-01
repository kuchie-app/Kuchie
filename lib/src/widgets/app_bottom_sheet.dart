// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../utils/motion/reduce_motion.dart';
import 'ios/apple_glass_surface.dart';
import 'panel/panel_theme.dart';

Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useRootNavigator = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = true,
  bool toBottomEdge = false,
  Color? backgroundColor,
  BoxConstraints? constraints,
  Color? barrierColor,
  RouteSettings? routeSettings,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: isScrollControlled,
  useRootNavigator: useRootNavigator,
  isDismissible: isDismissible,
  enableDrag: enableDrag,
  showDragHandle: false,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  constraints: constraints,
  barrierColor: barrierColor,
  routeSettings: routeSettings,
  sheetAnimationStyle: context.motionStyle,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: AppSheetSurface(
      backgroundColor: backgroundColor,
      showDragHandle: enableDrag && showDragHandle,
      toBottomEdge: toBottomEdge,
      child: Builder(builder: builder),
    ),
  ),
);

/// A solid panel from one side of the screen to the other, in the same grey
/// over every page: what lies under it never shows through.
class AppSheetSurface extends StatelessWidget {
  const AppSheetSurface({
    super.key,
    required this.child,
    this.showDragHandle = true,
    this.toBottomEdge = false,
    this.rounded = true,
    this.backgroundColor,
  });

  final Widget child;
  final bool showDragHandle;

  /// [child] scrolls on under the home indicator and keeps its own room there
  /// (a PanelScroll does).
  final bool toBottomEdge;

  /// Off for a panel in a drawer, which has straight edges.
  final bool rounded;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = panelTheme(Theme.of(context));
    final colors = theme.colorScheme;
    final ios = theme.platform == TargetPlatform.iOS;
    final panel = Theme(
      data: theme,
      child: Material(
        color: backgroundColor ?? colors.surface,
        // Sets a panel off from a page that isn't dimmed.
        elevation: rounded ? 12 : 0,
        shadowColor: colors.shadow.withValues(alpha: .5),
        borderRadius: !rounded
            ? null
            : BorderRadius.vertical(top: Radius.circular(ios ? 34 : 28)),
        clipBehavior: rounded ? Clip.antiAlias : Clip.none,
        child: SafeArea(
          top: false,
          bottom: !toBottomEdge,
          minimum: EdgeInsets.only(bottom: ios && !toBottomEdge ? 8 : 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDragHandle)
                ExcludeSemantics(
                  child: Center(
                    heightFactor: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.onSurfaceVariant.withValues(alpha: 0.55),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(3),
                        ),
                      ),
                      child: const SizedBox(width: 36, height: 5),
                    ),
                  ),
                )
              else
                const SizedBox(height: 8),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
    return AppleGlassCover(child: panel);
  }
}

class AppSheetHeader extends StatelessWidget {
  const AppSheetHeader({
    super.key,
    required this.title,
    this.trailing,
    this.showClose = true,
    this.onClose,
    this.onBack,
  });

  final String title;
  final Widget? trailing;
  final bool showClose;
  final VoidCallback? onClose;

  /// Set on a page inside the panel, such as the list of sources to filter
  /// by: shows the arrow that leads back.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        onBack == null ? 20 : 8,
        2,
        16,
        8,
      ),
      child: Row(
        children: [
          if (onBack != null)
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const BackButtonIcon(),
              color: theme.colorScheme.onSurface,
              onPressed: onBack,
            ),
          Expanded(
            child: Semantics(
              header: true,
              // As in iOS's own bars, the largest text sizes stop here, or the
              // title alone fills a small iPhone.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (showClose) ...[
            const SizedBox(width: 8),
            AppSheetHeaderButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: Icons.close_rounded,
              onPressed: onClose ?? () => Navigator.of(context).maybePop(),
            ),
          ],
        ],
      ),
    );
  }
}

/// The round close button of a sheet, and any button beside it.
class AppSheetHeaderButton extends StatelessWidget {
  const AppSheetHeaderButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = PanelColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final light = scheme.brightness == Brightness.light;
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(44),
        foregroundColor: scheme.onSurface,
        backgroundColor: light ? colors.card : colors.track,
        side: BorderSide(
          color: colors.hairline.withValues(alpha: light ? .06 : .16),
          width: .5,
        ),
      ),
    );
  }
}
