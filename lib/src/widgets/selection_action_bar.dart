// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/extensions/custom_extensions.dart';
import '../utils/motion/rise_in.dart';
import '../utils/platform/platform_runtime.dart';
import 'ios/apple_glass_capability.dart';
import 'ios/apple_glass_toolbar.dart';

void usePruneSelection(
  ValueNotifier<Set<int>> selection,
  Set<int> liveIds,
  BuildContext context,
) {
  useEffect(() {
    if (selection.value.any((id) => !liveIds.contains(id))) {
      final previous = selection.value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && identical(selection.value, previous)) {
          selection.value = previous.intersection(liveIds);
        }
      });
    }
    return null;
  });
}

/// How many [SelectionActionBar]s are on screen. The phone's tab bar hides
/// while one is (the owner's choice: selecting needs the room) and comes back
/// with the last one gone, whichever way the selection ended.
final selectionBarsShown = ValueNotifier<int>(0);

/// The bar under every selection: close and how many, select all, then what
/// to do with them, all in one capsule where the tab bar was. As wide as its
/// buttons, which keep the size they have in every other bar.
class SelectionActionBar extends StatefulWidget {
  const SelectionActionBar({
    super.key,
    required this.count,
    required this.onClear,
    this.onSelectAll,
    this.actions = const [],
  });

  final int count;
  final VoidCallback onClear;
  final VoidCallback? onSelectAll;
  final List<AppleGlassToolbarAction> actions;

  static EdgeInsets _insetsOf(BuildContext context) {
    if (!appleGlassEnabled(context)) {
      return EdgeInsets.fromLTRB(
        16,
        8,
        16,
        12 + MediaQuery.paddingOf(context).bottom,
      );
    }
    final view = View.of(context);
    return EdgeInsets.fromLTRB(
      kAppleGlassBarInset,
      6,
      kAppleGlassBarInset,
      // As high as the middle of the tab bar it stands in for.
      math.max(12, view.viewPadding.bottom / view.devicePixelRatio - 6),
    );
  }

  /// What the bar takes of the end of a page.
  static double roomOf(BuildContext context) =>
      _insetsOf(context).vertical + (appleGlassEnabled(context) ? 48 : 56);

  @override
  State<SelectionActionBar> createState() => _SelectionActionBarState();
}

class _SelectionActionBarState extends State<SelectionActionBar> {
  @override
  void initState() {
    super.initState();
    // After the frame: the shell rebuilds on the change, which must not
    // happen while this frame is still being built.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => selectionBarsShown.value++,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => selectionBarsShown.value--,
    );
    super.dispose();
  }

  List<AppleGlassToolbarAction> _actions(BuildContext context) => [
    AppleGlassToolbarAction(
      id: 'selection-clear',
      symbol: 'xmark',
      label: context.l10n.clearSelection,
      accessibilityValue: context.l10n.numSelected(widget.count),
      title: '${widget.count}',
      symbolLeading: true,
      alignTitleLeading: true,
      width: 52 + 10.0 * '${widget.count}'.length,
      onPressed: widget.onClear,
      fallback: _CloseAndCount(count: widget.count, onClear: widget.onClear),
    ),
    if (widget.onSelectAll case final onSelectAll?)
      AppleGlassToolbarAction(
        id: 'selection-all',
        symbol: 'checklist',
        label: context.l10n.selectAll,
        fallbackIcon: FluentIcons.select_all_on_24_regular,
        onPressed: onSelectAll,
      ),
    ...widget.actions,
  ];

  /// Room between the buttons, as much of [_gap] as [room] leaves them.
  static double _gapIn(double room, List<AppleGlassToolbarAction> actions) {
    final buttons = actions.fold<double>(0, (sum, it) => sum + it.width);
    // The first button takes half a gap.
    return ((room - buttons) / (actions.length - 0.5)).clamp(0, _gap);
  }

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => RiseIn(child: _bar(context));

  Widget _bar(BuildContext context) {
    final insets = SelectionActionBar._insetsOf(context);
    final actions = _actions(context);
    if (appleGlassEnabled(context)) {
      return Padding(
        padding: insets,
        child: LayoutBuilder(
          builder: (context, constraints) => AppleGlassToolbar(
            joined: true,
            wide: true,
            quiet: true,
            gap: _gapIn(constraints.maxWidth, actions),
            maxWidth: constraints.maxWidth,
            actions: actions,
          ),
        ),
      );
    }
    // Material's floating toolbar.
    final colors = context.theme.colorScheme;
    return Padding(
      padding: insets,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Less the ends, the line and a count wider than on glass.
          final gap = _gapIn(constraints.maxWidth - 16 - 9 - 8, actions);
          return Center(
            heightFactor: 1,
            child: Material(
              color: isAndroidRuntime
                  ? colors.surfaceContainerHigh
                  : context.theme.cardColor,
              elevation: 3,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: IconButtonTheme(
                  data: IconButtonThemeData(
                    style: IconButton.styleFrom(iconSize: 22),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (index, action) in actions.indexed) ...[
                        if (index == 1)
                          SizedBox(
                            height: 20,
                            child: VerticalDivider(
                              width: 9 + gap,
                              color: colors.outlineVariant,
                            ),
                          )
                        else if (index > 1)
                          SizedBox(width: gap),
                        action.fallbackButton(context),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CloseAndCount extends StatelessWidget {
  const _CloseAndCount({required this.count, required this.onClear});

  final int count;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: context.l10n.clearSelection,
        icon: const Icon(FluentIcons.dismiss_24_regular),
        onPressed: onClear,
      ),
      Text(
        '$count',
        style: context.textTheme.titleMedium,
        semanticsLabel: context.l10n.numSelected(count),
      ),
      const SizedBox(width: 8),
    ],
  );
}

/// A page whose rows can be picked. While [selecting], [bar] lies over its
/// end, the lists in [child] keep that room under their last row, and Back
/// ends the selection before it leaves the page.
class SelectionBarHost extends StatelessWidget {
  const SelectionBarHost({
    super.key,
    required this.selecting,
    required this.onClear,
    required this.bar,
    required this.child,
  });

  final bool selecting;
  final VoidCallback onClear;

  /// Null while nothing is selected, and where the page has its own bar.
  final Widget? bar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onClear();
      },
      child: Stack(
        children: [
          MediaQuery(
            data: bar == null
                ? media
                : media.copyWith(
                    padding: media.padding.copyWith(
                      bottom: math.max(
                        media.padding.bottom,
                        SelectionActionBar.roomOf(context),
                      ),
                    ),
                  ),
            child: child,
          ),
          if (bar case final bar?)
            Positioned(left: 0, right: 0, bottom: 0, child: bar),
        ],
      ),
    );
  }
}
