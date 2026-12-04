// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Wraps every native view on a page, so the page slides whole over the native
/// views of the page below.
///
/// Flutter moves a page drawn over a native view to a layer above it and cuts
/// that area out of the layer below. What the page draws after a native view of
/// its own is judged apart: where it touches no native view it stays in the
/// layer below, inside the cut, and showed as a black block. An invisible mark
/// as large as the page makes it move along. A page needs it only while it
/// slides. A sheet or dialog needs it for as long as it is open, because the
/// page below stays on screen.
class RouteGlassView extends StatefulWidget {
  const RouteGlassView({super.key, required this.child});

  final Widget child;

  @override
  State<RouteGlassView> createState() => RouteGlassViewState();
}

class RouteGlassViewState extends State<RouteGlassView> {
  List<Animation<double>> _watched = const [];

  /// Whether a page this view is on slides in or out.
  @visibleForTesting
  bool sliding = false;

  /// Whether the page below can show through or beside this view's page.
  @visibleForTesting
  bool get marked => sliding || ModalRoute.of(context)?.opaque == false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = <Animation<double>>[];
    // Every enclosing page counts: a detail page slides with its navigator.
    var route = ModalRoute.of(context);
    while (route != null) {
      if (route.animation case final animation?) next.add(animation);
      final navigator = route.navigator;
      if (navigator == null || !navigator.mounted) break;
      route = ModalRoute.of(navigator.context);
    }
    for (final animation in _watched) {
      animation.removeStatusListener(_onStatus);
    }
    _watched = next;
    for (final animation in _watched) {
      animation.addStatusListener(_onStatus);
    }
    sliding = _isSliding();
  }

  bool _isSliding() => _watched.any((animation) => animation.isAnimating);

  void _onStatus(AnimationStatus _) {
    final now = _isSliding();
    if (now != sliding && mounted) setState(() => sliding = now);
  }

  @override
  void dispose() {
    for (final animation in _watched) {
      animation.removeStatusListener(_onStatus);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PageMark(
    page: marked ? ModalRoute.of(context) : null,
    child: widget.child,
  );
}

class _PageMark extends SingleChildRenderObjectWidget {
  const _PageMark({required this.page, super.child});

  /// Null draws no mark.
  final ModalRoute<Object?>? page;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPageMark(page);

  @override
  void updateRenderObject(BuildContext context, _RenderPageMark renderObject) =>
      renderObject.page = page;
}

class _RenderPageMark extends RenderProxyBox {
  _RenderPageMark(this._page);

  ModalRoute<Object?>? _page;
  set page(ModalRoute<Object?>? value) {
    if (value == _page) return;
    _page = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final page = _page?.subtreeContext?.findRenderObject();
    if (page is! RenderBox || !page.hasSize) return;
    context.canvas.drawRect(
      (offset - localToGlobal(Offset.zero, ancestor: page)) & page.size,
      // Too faint to change a pixel, but not skipped as a clear one is.
      Paint()
        ..color = const Color.from(alpha: 0.001, red: 0, green: 0, blue: 0),
    );
  }
}
