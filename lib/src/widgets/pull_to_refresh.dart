// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:material_ui/material_ui.dart';

/// Pull to refresh in the platform's own look. On iPhone the grey spinner
/// sits in the gap the pull opens above the list and the list waits below
/// it while refreshing, as in iOS apps; elsewhere it is Material's.
///
/// The iPhone one is part of the list itself: the scroll view under this
/// widget starts with [PullToRefresh.sliver].
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.edgeOffset = 0,
  });

  final RefreshCallback onRefresh;
  final Widget child;

  /// Where Material's spinner starts, below bars drawn over the list.
  final double edgeOffset;

  static bool _apple(BuildContext context) =>
      Theme.of(context).platform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) => _apple(context)
      ? _PullScope(onRefresh: onRefresh, child: child)
      : RefreshIndicator(
          onRefresh: onRefresh,
          edgeOffset: edgeOffset,
          child: child,
        );

  /// The list's first sliver: an empty [top] (room for bars drawn over the
  /// list), with the iPhone refresh just below it when one is above.
  static Widget sliver(BuildContext context, {double top = 0}) {
    final scope = context.dependOnInheritedWidgetOfExactType<_PullScope>();
    if (scope == null) {
      return SliverToBoxAdapter(child: SizedBox(height: top));
    }
    final control = CupertinoSliverRefreshControl(onRefresh: scope.onRefresh);
    // The padding passes the pull through, so the spinner opens below the
    // bars rather than behind them.
    return top > 0
        ? SliverPadding(
            padding: EdgeInsets.only(top: top),
            sliver: control,
          )
        : control;
  }
}

class _PullScope extends InheritedWidget {
  const _PullScope({required this.onRefresh, required super.child});

  final RefreshCallback onRefresh;

  @override
  bool updateShouldNotify(_PullScope oldWidget) =>
      oldWidget.onRefresh != onRefresh;
}
