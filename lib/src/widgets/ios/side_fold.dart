// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/extensions/custom_extensions.dart';
import 'apple_glass_toolbar.dart';
import 'side_bar.dart';

/// Puts the buttons an iPhone Duo's strip has no room for in its "…" menu,
/// as Apple does with a full bar. On its side a closed Duo has room for two
/// above the tabs.
class SideFold extends StatefulWidget {
  const SideFold({super.key, required this.room, required this.child});

  /// The height the buttons share, or null to leave them all.
  final double? room;
  final Widget child;

  /// So little room that a page's own buttons may not fit: they wait for the
  /// answer instead of showing cut off for a frame.
  static const _tight = 200.0;

  static const _button = 48.0;

  /// How many buttons of one group stay in the strip, below [above] buttons
  /// that stand alone, when the strip has [room] for all of them together.
  static int fitting(double room, {required int above}) =>
      ((room - above * (_button + SideBarColumn.gap) - SideBarColumn.gap) /
              _button)
          .floor();

  @override
  State<SideFold> createState() => _SideFoldState();
}

/// Where a control stands among the strip's, from the top.
class SideFoldSlot extends InheritedWidget {
  const SideFoldSlot({super.key, required this.index, required super.child});

  final int index;

  @override
  bool updateShouldNotify(SideFoldSlot oldWidget) => oldWidget.index != index;
}

class _SideFoldScope extends InheritedWidget {
  const _SideFoldScope({
    required this.fold,
    required this.plan,
    required super.child,
  });

  /// Null inside a toolbar that has its answer.
  final _SideFoldState? fold;
  final Map<_FoldingToolbarState, List<AppleGlassToolbarAction>> plan;

  @override
  bool updateShouldNotify(_SideFoldScope oldWidget) =>
      oldWidget.fold != fold || oldWidget.plan != plan;
}

class _SideFoldState extends State<SideFold> {
  final _toolbars = <_FoldingToolbarState>{};
  var _plan = const <_FoldingToolbarState, List<AppleGlassToolbarAction>>{};
  bool _scheduled = false;

  void _put(_FoldingToolbarState toolbar) {
    _toolbars.add(toolbar);
    _schedule();
  }

  void _take(_FoldingToolbarState toolbar) {
    _toolbars.remove(toolbar);
    _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) setState(() => _plan = _fold());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(SideFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room) _plan = _fold();
  }

  Map<_FoldingToolbarState, List<AppleGlassToolbarAction>> _fold() {
    final toolbars = _toolbars.sortedBy<num>((toolbar) => toolbar.slot);
    final whole = {
      for (final toolbar in toolbars) toolbar: toolbar.widget.toolbar.actions,
    };
    final room = widget.room;
    bool fits(Iterable<List<AppleGlassToolbarAction>> groups) =>
        groups.fold<double>(
          0,
          (sum, group) => group.isEmpty
              ? sum
              : sum + group.length * SideFold._button + SideBarColumn.gap,
        ) <=
        room!;
    if (room == null || fits(whole.values)) return whole;

    final all = [for (final group in whole.values) ...group];
    // The page's own "…", or one more button for a page without.
    final own = all.lastWhereOrNull(
      (action) => action.symbol == 'ellipsis' && action.menu.isNotEmpty,
    );
    final host =
        own ??
        AppleGlassToolbarAction(
          id: 'side-fold',
          symbol: 'ellipsis',
          label: context.l10n.more,
          fallbackIcon: FluentIcons.more_vertical_24_regular,
          onPressed: null,
        );
    final hostAt = own == null
        ? toolbars.last
        : toolbars.firstWhere((toolbar) => whole[toolbar]!.contains(own));
    int rank(AppleGlassToolbarAction action) => switch (action) {
      // A menu that opens beside its button needs the button.
      _ when action.popup != null => 0,
      AppleGlassToolbarAction(symbol: 'chevron.backward') => 0,
      AppleGlassToolbarAction(symbol: 'magnifyingglass') => 1,
      _ => 2,
    };
    final stays = {host};
    Map<_FoldingToolbarState, List<AppleGlassToolbarAction>> shown() => {
      for (final MapEntry(key: toolbar, value: group) in whole.entries)
        toolbar: [
          ...group.where(stays.contains),
          if (own == null && toolbar == hostAt) host,
        ],
    };
    for (final action in all.where((action) => action != own).sortedBy(rank)) {
      stays.add(action);
      if (!fits(shown().values)) {
        stays.remove(action);
        break;
      }
    }
    final folded = all.where((action) => !stays.contains(action)).toList();
    final full = AppleGlassToolbarAction(
      id: host.id,
      symbol: host.symbol,
      label: host.label,
      fallbackIcon: host.fallbackIcon,
      fallback: host.fallback,
      // A filter that is on still shows.
      color:
          host.color ??
          folded.firstWhereOrNull((action) => action.color != null)?.color,
      onPressed: null,
      menu: [for (final action in folded) action.asMenuItem(), ...host.menu],
    );
    return shown().map(
      (toolbar, group) => MapEntry(toolbar, [
        for (final action in group) action == host ? full : action,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _SideFoldScope(fold: this, plan: _plan, child: widget.child);
}

/// [toolbar] with only the buttons that have room in the strip.
class FoldingToolbar extends StatefulWidget {
  const FoldingToolbar({super.key, required this.toolbar});

  final AppleGlassToolbar toolbar;

  /// Whether a toolbar at [context] has to ask for its room.
  static bool asks(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SideFoldScope>()?.fold !=
      null;

  @override
  State<FoldingToolbar> createState() => _FoldingToolbarState();
}

class _FoldingToolbarState extends State<FoldingToolbar> {
  _SideFoldState? _fold;
  int slot = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fold = context
        .dependOnInheritedWidgetOfExactType<_SideFoldScope>()
        ?.fold;
    final at =
        context.dependOnInheritedWidgetOfExactType<SideFoldSlot>()?.index ?? 0;
    if (fold == _fold && at == slot) return;
    if (fold != _fold) _fold?._take(this);
    slot = at;
    _fold = fold?.._put(this);
  }

  @override
  void didUpdateWidget(FoldingToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.toolbar != widget.toolbar) _fold?._put(this);
  }

  @override
  void dispose() {
    final fold = _fold;
    if (fold != null && fold.mounted) fold._take(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _fold?.widget.room;
    final plan = context
        .dependOnInheritedWidgetOfExactType<_SideFoldScope>()
        ?.plan[this];
    if (plan == null && room != null && room < SideFold._tight) {
      return const SizedBox.shrink();
    }
    final toolbar = widget.toolbar;
    return _SideFoldScope(
      fold: null,
      plan: const {},
      child: AppleGlassToolbar(
        actions: plan ?? toolbar.actions,
        fallback: plan == null || plan.length == toolbar.actions.length
            ? toolbar.fallback
            : null,
        dark: toolbar.dark,
        shade: toolbar.shade,
        joined: toolbar.joined,
        allowParentScroll: toolbar.allowParentScroll,
        wide: toolbar.wide,
        maxWidth: toolbar.maxWidth,
      ),
    );
  }
}
