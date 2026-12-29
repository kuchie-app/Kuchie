// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

typedef _Tile = ({int id, Element element, RenderBox box, double top});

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
    required this.ids,
    this.inset,
    required this.child,
  });

  /// Equal for as long as the list keeps its shape.
  final Object layout;

  /// The item a tile shows, null for any other widget.
  final int? Function(Widget widget) idOf;

  /// The items in list order; asked only when there is a place to find.
  final List<int> Function() ids;

  /// Height of what floats over the top of the list; the safe area's when null.
  final double? inset;

  final Widget child;

  @override
  State<KeepsListPlace> createState() => _KeepsListPlaceState();
}

class _KeepsListPlaceState extends State<KeepsListPlace> {
  final _page = GlobalKey();

  /// The item to bring back, and how far below the top edge it was.
  ({int id, double below})? _item;
  bool _moving = false;

  /// What floated over the list when it was last built.
  double _inset = 0;

  @override
  void didUpdateWidget(KeepsListPlace oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The old layout is still in place below. Folded twice before the page
    // was shown again, the first item still counts.
    if (oldWidget.layout == widget.layout || _item != null) return;
    for (final tile in _tiles()) {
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

  void _approach(List<int> ids, int index, double below, int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _item != null &&
          tries > 0 &&
          !_arrived(ids, index, below)) {
        return _approach(ids, index, below, tries - 1);
      }
      _moving = false;
      _item = null;
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Jumps towards the item; true once it is back or as near as it gets.
  bool _arrived(List<int> ids, int index, double below) {
    final tiles = _tiles();
    final target = tiles.where((tile) => tile.id == ids[index]).firstOrNull;
    final position = switch (target ?? tiles.firstOrNull) {
      final tile? => Scrollable.maybeOf(tile.element)?.position,
      null => _firstScroll(),
    };
    if (position == null || !position.hasContentDimensions) return true;
    final double distance;
    if (target != null) {
      // What is above the first row stays in view.
      if (index == 0 && target.top >= _edge(target)) return true;
      distance =
          target.top -
          _edge(target) -
          min(below, position.viewportDimension / 2);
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
    void visit(Element element) {
      final id = widget.idOf(element.widget);
      if (id == null) return element.visitChildren(visit);
      final box = element.renderObject;
      if (box is RenderBox && box.attached && box.hasSize) {
        tiles.add((
          id: id,
          element: element,
          box: box,
          top: box.localToGlobal(Offset.zero).dy,
        ));
      }
    }

    // visitChildElements refuses to run during a build, when the old layout
    // is read.
    (_page.currentContext as Element?)?.visitChildren(visit);
    return tiles..sort((a, b) => a.top.compareTo(b.top));
  }

  /// Where [tile]'s list starts to show.
  double _edge(_Tile tile) {
    final page = _page.currentContext!.findRenderObject()! as RenderBox;
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(tile.box);
    return max(
      page.localToGlobal(Offset.zero).dy + _inset,
      viewport is RenderBox ? viewport.localToGlobal(Offset.zero).dy : 0,
    );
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
