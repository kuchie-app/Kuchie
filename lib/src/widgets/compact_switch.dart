import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/extensions/custom_extensions.dart';
import '../utils/theme/brand.dart';
import '../utils/theme/oklch_contrast.dart';
import 'ios/ios_settings_group_scope.dart';

const double kDesktopSwitchScale = 0.75;

/// Flutter 3.47.7 switch sizes: 60×48 bare, 60×40 inside SwitchListTile.
const Size kBareSwitchSize = Size(60, 48);
const Size kTileSwitchSize = Size(60, 40);

/// The iOS switch's thumb is white, and gone on a [track] as good as white.
Color? _iosThumbOn(Color track) => contrastRatio(track, OnImage.text) < 1.3
    ? contrastingMonochromeForeground(track)
    : null;

/// Scale desktop paint and layout together; compact layouts use the plain Switch.
class CompactSwitch extends StatelessWidget {
  const CompactSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeThumbColor,
    this.activeTrackColor,
    this.inactiveThumbColor,
    this.inactiveTrackColor,
    this.thumbColor,
    this.trackColor,
    this.trackOutlineColor,
    this.thumbIcon,
    this.materialTapTargetSize,
    this.dragStartBehavior = DragStartBehavior.start,
    this.mouseCursor,
    this.focusColor,
    this.hoverColor,
    this.overlayColor,
    this.splashRadius,
    this.focusNode,
    this.onFocusChange,
    this.autofocus = false,
    this.padding,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeThumbColor;
  final Color? activeTrackColor;
  final Color? inactiveThumbColor;
  final Color? inactiveTrackColor;
  final WidgetStateProperty<Color?>? thumbColor;
  final WidgetStateProperty<Color?>? trackColor;
  final WidgetStateProperty<Color?>? trackOutlineColor;
  final WidgetStateProperty<Icon?>? thumbIcon;
  final MaterialTapTargetSize? materialTapTargetSize;
  final DragStartBehavior dragStartBehavior;
  final MouseCursor? mouseCursor;
  final Color? focusColor;
  final Color? hoverColor;
  final WidgetStateProperty<Color?>? overlayColor;
  final double? splashRadius;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final bool autofocus;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    if (IOSSettingsGroupScope.of(context)) {
      // iOS Settings: the iOS switch in the theme's accent.
      final track = activeTrackColor ?? context.theme.colorScheme.primary;
      return Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeTrackColor: track,
        activeThumbColor: _iosThumbOn(track),
      );
    }
    final control = Switch(
      value: value,
      onChanged: onChanged,
      activeThumbColor: activeThumbColor,
      activeTrackColor: activeTrackColor,
      inactiveThumbColor: inactiveThumbColor,
      inactiveTrackColor: inactiveTrackColor,
      thumbColor: thumbColor,
      trackColor: trackColor,
      trackOutlineColor: trackOutlineColor,
      thumbIcon: thumbIcon,
      materialTapTargetSize: materialTapTargetSize,
      dragStartBehavior: dragStartBehavior,
      mouseCursor: mouseCursor,
      focusColor: focusColor,
      hoverColor: hoverColor,
      overlayColor: overlayColor,
      splashRadius: splashRadius,
      focusNode: focusNode,
      onFocusChange: onFocusChange,
      autofocus: autofocus,
      padding: padding,
    );
    if (!context.usesDesktopShell) return control;
    return _ScaledSwitchBox(baseSize: kBareSwitchSize, child: control);
  }
}

/// Scale the desktop switch while retaining SwitchListTile placement; compact layouts use it unchanged.
class CompactSwitchListTile extends StatelessWidget {
  const CompactSwitchListTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.contentPadding,
    this.secondary,
    this.dense,
    this.controlAffinity,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final EdgeInsetsGeometry? contentPadding;
  final Widget? secondary;
  final bool? dense;
  final ListTileControlAffinity? controlAffinity;

  @override
  Widget build(BuildContext context) {
    if (IOSSettingsGroupScope.of(context)) {
      // iOS Settings: the iOS switch in the theme's accent, no icon.
      return SwitchListTile.adaptive(
        value: value,
        onChanged: onChanged,
        title: title,
        subtitle: subtitle,
        contentPadding: contentPadding,
        dense: dense,
        activeTrackColor: context.theme.colorScheme.primary,
        activeThumbColor: _iosThumbOn(context.theme.colorScheme.primary),
        controlAffinity: ListTileControlAffinity.trailing,
      );
    }
    if (!context.usesDesktopShell) {
      return SwitchListTile(
        value: value,
        onChanged: onChanged,
        title: title,
        subtitle: subtitle,
        contentPadding: contentPadding,
        secondary: secondary,
        dense: dense,
        controlAffinity: controlAffinity,
      );
    }
    final control = _ScaledSwitchBox(
      baseSize: kTileSwitchSize,
      child: Switch(
        value: value,
        onChanged: onChanged,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
    final Widget? leading;
    final Widget? trailing;
    if (controlAffinity == ListTileControlAffinity.leading) {
      leading = control;
      trailing = secondary;
    } else {
      leading = secondary;
      trailing = control;
    }
    return MergeSemantics(
      child: ListTile(
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        dense: dense,
        contentPadding: contentPadding,
        enabled: onChanged != null,
        onTap: onChanged != null ? () => onChanged!(!value) : null,
      ),
    );
  }
}

/// FittedBox scales natural switch layout and hit testing; Transform.scale would squeeze it first.
class _ScaledSwitchBox extends StatelessWidget {
  const _ScaledSwitchBox({required this.baseSize, required this.child});

  final Size baseSize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: Size(
        baseSize.width * kDesktopSwitchScale,
        baseSize.height * kDesktopSwitchScale,
      ),
      child: FittedBox(child: child),
    );
  }
}
