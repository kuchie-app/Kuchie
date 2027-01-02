// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Width of the strip along the left edge that starts a swipe back.
const kReaderSwipeBackEdge = 20.0;

/// Buttons that keep their touches where they reach into the edge. On an
/// iPhone on its side the edge is as wide as the camera's room and the corner
/// buttons stand in it.
class ReaderEdgeControls extends StatelessWidget {
  const ReaderEdgeControls({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MetaData(metaData: ReaderEdgeControls, child: child);
}

/// A reader route that closes by dragging from the left edge, as iOS pages
/// do: the reader follows the finger and the page under it shows through.
/// Letting go past halfway, or with a flick, closes it.
///
/// The edge strip keeps the touch to itself, so the reader under it does
/// not also turn a page.
class ReaderSwipeBackRoute<T> extends PageRoute<T> {
  ReaderSwipeBackRoute({
    required this.builder,
    RouteTransitionsBuilder? transitionsBuilder,
    this.transitionDuration = _duration,
    this.reverseTransitionDuration = _duration,
    super.settings,
  }) : transitionsBuilder = transitionsBuilder ?? _slideFromRight;

  static const _duration = Duration(milliseconds: 300);

  final WidgetBuilder builder;

  /// The transition used when the reader opens or closes without a swipe.
  final RouteTransitionsBuilder transitionsBuilder;

  final _swiping = ValueNotifier<bool>(false);

  /// The reader turns this off when its own settings say so; the edge then
  /// belongs to the page again.
  final swipeEnabled = ValueNotifier<bool>(true);

  static Widget _slideFromRight(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    textDirection: Directionality.maybeOf(context),
    position: Tween<Offset>(
      begin: const Offset(1, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
    child: child,
  );

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  final Duration transitionDuration;

  @override
  final Duration reverseTransitionDuration;

  /// The reader has an edge of its own, which follows its settings.
  @override
  bool get popGestureEnabled => false;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _SwipeBackEdge(
    route: this,
    // One widget tree either way, so the reader keeps its state when a
    // swipe starts: the swipe slides the whole page sideways while the
    // regular transition holds still.
    child: ValueListenableBuilder<bool>(
      valueListenable: _swiping,
      child: child,
      builder: (context, swiping, child) => SlideTransition(
        textDirection: Directionality.maybeOf(context),
        position: swiping
            ? Tween<Offset>(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(animation)
            : const AlwaysStoppedAnimation(Offset.zero),
        child: transitionsBuilder(
          context,
          swiping ? kAlwaysCompleteAnimation : animation,
          secondaryAnimation,
          child!,
        ),
      ),
    ),
  );

  bool get _canSwipeBack =>
      isCurrent &&
      !isFirst &&
      !(navigator?.userGestureInProgress ?? true) &&
      !(controller?.isAnimating ?? true) &&
      popDisposition != RoutePopDisposition.doNotPop;

  void _startSwipe() {
    navigator!.didStartUserGesture();
    _swiping.value = true;
  }

  void _updateSwipe(double fraction) {
    final controller = this.controller!;
    controller.value = (controller.value - fraction).clamp(0.0, 1.0);
  }

  /// [velocity] is in screen widths per second, positive towards closing.
  void _endSwipe(double velocity) {
    final controller = this.controller!;
    final close = velocity > 1 || (velocity >= -1 && controller.value < .5);
    if (close) {
      navigator!.pop();
      // On from the finger at one pace, however long closing takes otherwise.
      if (controller.isAnimating) {
        controller.animateBack(0, duration: _duration * controller.value);
      }
    } else {
      controller.animateTo(
        1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
    void finish() {
      navigator?.didStopUserGesture();
      _swiping.value = false;
    }

    if (!controller.isAnimating) {
      finish();
      return;
    }
    late final AnimationStatusListener listener;
    listener = (status) {
      if (status.isAnimating) return;
      controller.removeStatusListener(listener);
      finish();
    };
    controller.addStatusListener(listener);
  }

  @override
  void dispose() {
    _swiping.dispose();
    swipeEnabled.dispose();
    super.dispose();
  }
}

/// A [Page] for [ReaderSwipeBackRoute], for routes built by the router.
class ReaderSwipeBackPage<T> extends Page<T> {
  const ReaderSwipeBackPage({
    super.key,
    required this.child,
    this.transitionsBuilder,
    this.transitionDuration = ReaderSwipeBackRoute._duration,
    this.reverseTransitionDuration = ReaderSwipeBackRoute._duration,
  });

  final Widget child;
  final RouteTransitionsBuilder? transitionsBuilder;
  final Duration transitionDuration;
  final Duration reverseTransitionDuration;

  @override
  Route<T> createRoute(BuildContext context) => ReaderSwipeBackRoute<T>(
    settings: this,
    builder: (_) => child,
    transitionsBuilder: transitionsBuilder,
    transitionDuration: transitionDuration,
    reverseTransitionDuration: reverseTransitionDuration,
  );
}

class _SwipeBackEdge extends StatefulWidget {
  const _SwipeBackEdge({required this.route, required this.child});

  final ReaderSwipeBackRoute<dynamic> route;
  final Widget child;

  @override
  State<_SwipeBackEdge> createState() => _SwipeBackEdgeState();
}

class _SwipeBackEdgeState extends State<_SwipeBackEdge> {
  final _page = GlobalKey();
  bool _active = false;

  /// The page's width, below zero where the language reads from the right:
  /// the page under the reader moves that way there, and so does this.
  double get _width =>
      (context.size?.width ?? 1) *
      (Directionality.maybeOf(context) == TextDirection.rtl ? -1 : 1);

  void _onStart(DragStartDetails details) {
    if (!widget.route._canSwipeBack) return;
    _active = true;
    widget.route._startSwipe();
  }

  void _onUpdate(DragUpdateDetails details) {
    if (!_active) return;
    widget.route._updateSwipe(details.primaryDelta! / _width);
  }

  void _onEnd(DragEndDetails details) {
    if (!_active) return;
    _active = false;
    widget.route._endSwipe(details.velocity.pixelsPerSecond.dx / _width);
  }

  void _onCancel() {
    if (!_active) return;
    _active = false;
    widget.route._endSwipe(0);
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(key: _page, child: widget.child),
        ValueListenableBuilder<bool>(
          valueListenable: widget.route.swipeEnabled,
          builder: (context, enabled, edge) =>
              enabled ? edge! : const SizedBox.shrink(),
          child: PositionedDirectional(
            start: 0,
            // Below the top bar, so its back button stays fully tappable.
            top: padding.top + kToolbarHeight,
            bottom: 0,
            width:
                kReaderSwipeBackEdge +
                (Directionality.maybeOf(context) == TextDirection.rtl
                    ? padding.right
                    : padding.left),
            child: _BesideControls(
              page: _page,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: _onStart,
                onHorizontalDragUpdate: _onUpdate,
                onHorizontalDragEnd: _onEnd,
                onHorizontalDragCancel: _onCancel,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Leaves a touch on the [ReaderEdgeControls] of [page] to them.
class _BesideControls extends SingleChildRenderObjectWidget {
  const _BesideControls({required this.page, super.child});

  final GlobalKey page;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBesideControls(page);
}

class _RenderBesideControls extends RenderProxyBox {
  _RenderBesideControls(this._page);

  final GlobalKey _page;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_page.currentContext?.findRenderObject() case final RenderBox page) {
      final under = BoxHitTestResult();
      page.hitTest(
        under,
        position: page.globalToLocal(localToGlobal(position)),
      );
      for (final HitTestEntry(:target) in under.path) {
        if (target is RenderMetaData && target.metaData == ReaderEdgeControls) {
          return false;
        }
      }
    }
    return super.hitTest(result, position: position);
  }
}
