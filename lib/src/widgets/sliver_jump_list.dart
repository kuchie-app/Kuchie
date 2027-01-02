// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A [SliverList] for long lists with a FastScroller. Dragging its handle
/// crosses hundreds of rows at once, and a SliverList builds every row it
/// passes to learn its height. This one goes straight to the rows that will
/// show, placed by the height of those it has; scrolled by hand, it is a
/// SliverList.
class SliverJumpList extends SliverMultiBoxAdaptorWidget {
  SliverJumpList.builder({
    super.key,
    required NullableIndexedWidgetBuilder itemBuilder,
    required int itemCount,
  }) : super(
         delegate: SliverChildBuilderDelegate(
           itemBuilder,
           childCount: itemCount,
         ),
       );

  @override
  SliverMultiBoxAdaptorElement createElement() =>
      SliverMultiBoxAdaptorElement(this, replaceMovedChildren: true);

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderSliverJumpList(
        childManager: context as SliverMultiBoxAdaptorElement,
      );
}

class _RenderSliverJumpList extends RenderSliverList {
  _RenderSliverJumpList({required super.childManager});

  @override
  void performLayout() {
    if (_landing() case (final index, final offset)?) {
      collectGarbage(childCount, 0);
      addInitialChild(index: index, layoutOffset: offset);
    }
    super.performLayout();
  }

  /// The row to go on from, and where it starts, when what will show is more
  /// than a screen away from the rows there are.
  (int, double)? _landing() {
    final first = firstChild;
    final last = lastChild;
    if (first == null || last == null) return null;
    // A row that was just replaced, as by a search, has no height yet.
    if (!last.hasSize) return null;
    final start = childScrollOffset(first);
    final lastStart = childScrollOffset(last);
    if (start == null || lastStart == null) return null;
    final end = lastStart + paintExtentOf(last);
    final target = constraints.scrollOffset + constraints.cacheOrigin;
    final screen = constraints.viewportMainAxisExtent;
    if (target <= end + screen && target >= start - screen) return null;
    if (target <= 0) return (0, 0);
    final rows = indexOf(last) - indexOf(first) + 1;
    final height = (end - start) / rows;
    if (height <= 0) return null;
    if (target > end) {
      final most = childManager.childCount - 1 - indexOf(last);
      if (most <= 0) return null;
      final ahead = ((target - end) / height).floor().clamp(0, most - 1);
      return (indexOf(last) + 1 + ahead, end + ahead * height);
    }
    final back = ((start - target) / height).ceil();
    final offset = start - back * height;
    return back >= indexOf(first) || offset <= 0
        ? (0, 0)
        : (indexOf(first) - back, offset);
  }
}
