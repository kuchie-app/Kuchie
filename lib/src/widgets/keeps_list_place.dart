// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// [top] is measured from the top of the page.
typedef _Tile = ({Object id, Element element, double top});

/// Keeps the item on top of a long list where it is while the page is laid out
/// anew: a foldable opens or closes, a phone turns, a window is resized.
/// The list may be another one afterwards, or have more columns, so the
/// number of pixels scrolled says nothing.
///
/// Give it a [GlobalKey] when what is around it can change with the layout, as
/// a Scaffold does that stops drawing behind its bar: it has to live on.
///
/// It costs nothing until [layout] changes; then it walks the built tiles once
/// and jumps, in two or three frames, to where the item is now.
class KeepsListPlace extends StatefulWidget {
  const KeepsListPlace({
    super.key,
    required this.layout,
    required this.idOf,
    this.groupOf,
    required this.ids,
    this.inset,
    required this.child,
  });

  /// Equal for as long as the list keeps its shape.
  final Object layout;

  /// The item a tile shows, null for any other widget.
  final int? Function(Widget widget) idOf;

  /// The group a widget holds, for a list that can show an item in more than
  /// one of them; [ids] are then (group, id) pairs.
  final Object? Function(Widget widget)? groupOf;

  /// The items in list order; asked only when there is a place to find.
  final List<Object> Function() ids;

  /// Height of what floats over the top of the list; the safe area's when null.
  final double? inset;

  final Widget child;

  @override
  State<KeepsListPlace> createState() => _KeepsListPlaceState();
}

class _KeepsListPlaceState extends State<KeepsListPlace> {
  final _page = GlobalKey();

  /// The item to bring back, and how far below the top edge it was.
  ({Object id, double below})? _item;
  bool _moving = false;

  /// The item last brought back and where that left the list. Until the reader
  /// scrolls it stays the one: with the first of its row instead, folding back
  /// and forth would creep up the list.
  ({Object id, double below, double pixels})? _kept;

  /// What floated over the list when it was last built.
  double _inset = 0;

  @override
  void didUpdateWidget(KeepsListPlace oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The old layout is still in place below. Folded twice before the page
    // was shown again, the first item still counts.
    if (oldWidget.layout == widget.layout || _item != null) return;
    final tiles = _tiles();
    final kept = _kept;
    _kept = null;
    if (kept != null &&
        tiles.isNotEmpty &&
        _scrollOf(tiles.first)?.position.pixels == kept.pixels) {
      _item = (id: kept.id, below: kept.below);
      return;
    }
    for (final tile in tiles) {
      final below = tile.top - _edge(tile);
      if (below < -1) continue;
      _item = (id: tile.id, below: below);
      return;
    }
  }

  /// The list has its new size, at once or when a page above it closes.
  bool _onMetrics(ScrollMetricsNotification _) {
    final item = _item;
    if (item == null || _moving) return false;
    final ids = widget.ids();
    final index = ids.indexOf(item.id);
    if (index < 0) {
      _item = null;
      return false;
    }
    _moving = true;
    _approach(ids, index, item.below, 12);
    return false;
  }

  bool _onScroll(UserScrollNotification notification) {
    if (notification.direction != ScrollDirection.idle &&
        notification.metrics.axis == Axis.vertical) {
      _item = null;
    }
    return false;
  }

  void _approach(List<Object> ids, int index, double below, int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _item != null &&
          tries > 0 &&
          !_arrived(ids, index, below)) {
        return _approach(ids, index, below, tries - 1);
      }
      final item = _item;
      _moving = false;
      _item = null;
      if (!mounted || item == null) return;
      final tile = _tiles().firstOrNull;
      final position = tile == null ? null : _scrollOf(tile)?.position;
      if (position == null) return;
      _kept = (id: item.id, below: item.below, pixels: position.pixels);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Jumps towards the item; true once it is back or as near as it gets.
  bool _arrived(List<Object> ids, int index, double below) {
    final tiles = _tiles();
    final target = tiles.where((tile) => tile.id == ids[index]).firstOrNull;
    final position = switch (target ?? tiles.firstOrNull) {
      final tile? => _scrollOf(tile)?.position,
      null => _firstScroll(),
    };
    if (position == null || !position.hasContentDimensions) return true;
    final double distance;
    if (target != null) {
      final edge = _edge(target);
      // What is above the first row stays in view.
      if (index == 0 && target.top >= edge) return true;
      // On a lower screen no further down than where all of it shows.
      final room = position.viewportDimension - _inset;
      final height = (target.element.renderObject! as RenderBox).size.height;
      distance =
          target.top - edge - min(below, max(0, min(room / 2, room - height)));
    } else if (tiles.length > 1) {
      // Tiles are built as they come near; go by the height of those there are.
      final first = ids.indexOf(tiles.first.id);
      final last = ids.indexOf(tiles.last.id);
      if (last <= first) return true;
      final height = (tiles.last.top - tiles.first.top) / (last - first);
      distance =
          tiles.first.top + height * (index - first) - _edge(tiles.first);
    } else {
      distance = position.viewportDimension;
    }
    final offset = min(
      max(position.pixels + distance, position.minScrollExtent),
      position.maxScrollExtent,
    );
    if ((offset - position.pixels).abs() < 1) return true;
    position.jumpTo(offset);
    return target != null;
  }

  /// The built tiles from top to bottom.
  List<_Tile> _tiles() {
    final tiles = <_Tile>[];
    Object? group;
    void visit(Element element) {
      final id = widget.idOf(element.widget);
      if (id == null) {
        final outer = group;
        group = widget.groupOf?.call(element.widget) ?? outer;
        element.visitChildren(visit);
        group = outer;
        return;
      }
      final top = _topOf(element.renderObject);
      if (top != null) {
        tiles.add((
          id: group == null ? id : (group, id),
          element: element,
          top: top,
        ));
      }
    }

    // visitChildElements refuses to run during a build, when the old layout
    // is read.
    (_page.currentContext as Element?)?.visitChildren(visit);
    return tiles..sort((a, b) => a.top.compareTo(b.top));
  }

  /// The scroll view that moves [tile]: not the grid of one row it may sit in.
  ScrollableState? _scrollOf(_Tile tile) {
    final nearest = Scrollable.maybeOf(tile.element);
    var scroll = nearest;
    while (scroll != null) {
      final position = scroll.position;
      if (position.axis == Axis.vertical &&
          position.hasContentDimensions &&
          position.maxScrollExtent > position.minScrollExtent) {
        return scroll;
      }
      scroll = Scrollable.maybeOf(scroll.context);
    }
    return nearest;
  }

  /// Where [tile]'s list starts to show.
  double _edge(_Tile tile) =>
      max(_inset, _topOf(_scrollOf(tile)?.context.findRenderObject()) ?? 0);

  /// How far below the top of the page [object] is; null when it is not in the
  /// page or has no place yet. It looks no higher than the page: what is around
  /// it may be new, without a size until this frame is laid out.
  double? _topOf(RenderObject? object) {
    final page = _page.currentContext?.findRenderObject();
    if (object is! RenderBox || page is! RenderBox) return null;
    for (RenderObject? at = object; ; at = at.parent) {
      if (at == null || at is RenderBox && !at.hasSize) return null;
      if (at == page) break;
    }
    return object.localToGlobal(Offset.zero, ancestor: page).dy;
  }

  ScrollPosition? _firstScroll() {
    ScrollPosition? found;
    void visit(Element element) {
      if (found != null) return;
      if (element case StatefulElement(
        state: final ScrollableState state,
      ) when state.widget.axis == Axis.vertical) {
        found = state.position;
        return;
      }
      element.visitChildren(visit);
    }

    (_page.currentContext as Element?)?.visitChildren(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    _inset = widget.inset ?? MediaQuery.paddingOf(context).top;
    return NotificationListener<UserScrollNotification>(
      onNotification: _onScroll,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: KeyedSubtree(key: _page, child: widget.child),
      ),
    );
  }
}
