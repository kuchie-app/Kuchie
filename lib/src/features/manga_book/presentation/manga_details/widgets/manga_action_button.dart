// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/shrink_to_fit.dart';

class MangaActionButton extends StatelessWidget {
  const MangaActionButton({
    super.key,
    required this.icon,
    required this.label,
    this.semanticLabel,
    this.onPressed,
    this.active = false,
    this.horizontal = false,
  });

  /// [IconTheme] supplies the icon colour and 20dp size, including for non-Icon widgets.
  final Widget icon;
  final String label;

  /// Says in full what a short [label] does.
  final String? semanticLabel;
  final VoidCallback? onPressed;

  final bool active;

  /// Its name beside the icon, for a [MangaActionLine].
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final cs = context.theme.colorScheme;
    final color = active ? cs.primary : cs.onSurfaceVariant;
    final desktop = context.windowSizeClass >= WindowSizeClass.expanded;
    final themedIcon = IconTheme.merge(
      data: IconThemeData(
        size: 20,
        color: desktop && !active ? cs.onSurface : color,
      ),
      child: icon,
    );
    final text = Text(
      label,
      semanticsLabel: semanticLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: horizontal ? 13 : 12, color: color),
    );
    return TextButton(
      onPressed: onPressed,
      style:
          TextButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            overlayColor: cs.onSurface,
            backgroundColor: Colors.transparent,
            padding: EdgeInsets.symmetric(
              vertical: desktop ? 7 : 8,
              horizontal: MangaActionLine.buttonPadding,
            ),
            minimumSize: horizontal ? const Size(0, 44) : Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).copyWith(
            overlayColor: WidgetStateProperty.resolveWith(
              (states) => cs.onSurface.withValues(
                alpha: states.contains(WidgetState.pressed) ? .10 : .06,
              ),
            ),
          ),
      child: horizontal
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [themedIcon, const SizedBox(width: 6), text],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                themedIcon,
                SizedBox(height: desktop ? 3 : 4),
                ShrinkToFit(child: text),
              ],
            ),
    );
  }
}

/// Horizontal [MangaActionButton]s from one page margin to the other. Names
/// too long for the line together get smaller, never cut.
class MangaActionLine extends StatelessWidget {
  const MangaActionLine({super.key, required this.children});

  /// What a button is pressed on beside its icon and name.
  static const double buttonPadding = 4;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: box.maxWidth),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: children,
        ),
      ),
    ),
  );
}
