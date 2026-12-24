// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_sizes.dart';
import '../utils/extensions/custom_extensions.dart';
import '../utils/platform/platform_runtime.dart';
import 'ios/apple_glass_capability.dart';
import 'ios/apple_glass_surface.dart';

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

/// What a selection is mostly made for, said in words at the bar's end.
class SelectionPrimaryAction {
  const SelectionPrimaryAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
    this.tooltip,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool destructive;

  /// Why it can't be used now.
  final String? tooltip;
}

/// The bar under every selection: close, how many, select all, then what to
/// do with them. Many actions are icons across the bar; a few end in a
/// [primary] one with its name.
///
/// Read insets from FlutterView: shell/bottomSheet MediaQuery insets are zeroed.
class SelectionActionBar extends StatefulWidget {
  const SelectionActionBar({
    super.key,
    this.count,
    this.onClear,
    this.onSelectAll,
    this.actions = const [],
    this.primary,
    this.clearsSystemNav = false,
  });

  /// How many are selected; null where the bar on top counts and closes.
  final int? count;
  final VoidCallback? onClear;
  final VoidCallback? onSelectAll;
  final List<Widget> actions;
  final SelectionPrimaryAction? primary;

  /// Add the system inset only when no app navigation bar already reserves it.
  final bool clearsSystemNav;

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

  bool get clearsSystemNav => widget.clearsSystemNav;

  Widget _content(BuildContext context) {
    final count = widget.count;
    final primary = widget.primary;
    final actions = [
      if (widget.onSelectAll case final onSelectAll?)
        IconButton(
          tooltip: context.l10n.selectAll,
          icon: const Icon(FluentIcons.select_all_on_24_regular),
          onPressed: onSelectAll,
        ),
      ...widget.actions,
    ];
    return Row(
      children: [
        if (count != null) ...[
          IconButton(
            tooltip: context.l10n.clearSelection,
            icon: const Icon(FluentIcons.dismiss_24_regular),
            onPressed: widget.onClear,
          ),
          Text(
            '$count',
            style: context.textTheme.titleMedium,
            semanticsLabel: context.l10n.numSelected(count),
          ),
          const SizedBox(width: 4),
        ],
        if (primary == null)
          Expanded(child: _SpreadActions(actions))
        else ...[
          ...actions,
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _PrimaryButton(primary),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (supportsAppleGlass(context)) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          6,
          12,
          8 + appleGlassBottomInset(context),
        ),
        // Shaded as the reader's glass is, with the icons in full colour:
        // clear glass over bright covers left the actions hard to see.
        child: AppleGlassSurface(
          shade: context.theme.colorScheme.surface.withValues(
            alpha: context.theme.brightness == Brightness.dark ? .45 : .55,
          ),
          child: Material(
            type: MaterialType.transparency,
            textStyle: TextStyle(color: context.theme.colorScheme.onSurface),
            borderRadius: const BorderRadius.all(
              Radius.circular(AppleGlassSurface.radius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: IconTheme.merge(
                data: IconThemeData(color: context.theme.colorScheme.onSurface),
                child: _content(context),
              ),
            ),
          ),
        ),
      );
    }
    final view = View.of(context);
    final bottomInset = clearsSystemNav
        ? view.viewPadding.bottom / view.devicePixelRatio
        : 0.0;
    if (isAndroidRuntime) {
      // Material's floating toolbar.
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + bottomInset),
        child: Material(
          color: context.theme.colorScheme.surfaceContainerHigh,
          elevation: 3,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: _content(context),
          ),
        ),
      );
    }
    return Padding(
      padding: KEdgeInsets.a8.size.add(EdgeInsets.only(bottom: bottomInset)),
      child: Card(
        margin: EdgeInsets.zero,
        color: context.theme.cardColor.withValues(alpha: 0.97),
        shape: RoundedRectangleBorder(borderRadius: KBorderRadius.r12.radius),
        child: Padding(
          padding: KEdgeInsets.h8v4.size,
          child: _content(context),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(this.action);

  final SelectionPrimaryAction action;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final button = FilledButton.icon(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        backgroundColor: action.destructive ? colors.error : null,
        foregroundColor: action.destructive ? colors.onError : null,
      ),
      onPressed: action.onPressed,
      icon: Icon(action.icon, size: 20),
      label: Text(action.label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return switch (action.tooltip) {
      final message? => Tooltip(message: message, child: button),
      null => button,
    };
  }
}

/// The actions over the whole width they are given, however few they are;
/// more than fit scroll.
class _SpreadActions extends StatelessWidget {
  const _SpreadActions(this.actions);

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: actions,
        ),
      ),
    ),
  );
}
