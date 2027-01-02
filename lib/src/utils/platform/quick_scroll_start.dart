// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// How far a finger moves before an iOS list follows it. Measured on Apple's
/// Settings; Flutter waits for 18 on iOS, which reads as a heavy start.
const double kIosDragSlop = 10;

/// Starts one-finger drags after [kIosDragSlop] on iOS, as its own apps do.
///
/// Every list, page and back swipe is set here together, so none of them gains
/// on another. Taps and holds keep Flutter's wider 18: they stay easy to hit.
/// A touch keeps 18 for its drags too when something would lose to the list:
/// - two fingers: a pinch needs 18 itself;
/// - a zoomed page, which is panned before the list around it moves;
/// - a handle that drags a row to another place, which waits for 18 as well;
/// - a slider: its drag joins as part of a team and can't be set from here.
class QuickDragArena extends GestureArenaManager {
  static const _quick = DeviceGestureSettings(touchSlop: kIosDragSlop);

  final Set<int> _fingers = {};
  final List<DragGestureRecognizer> _quickened = [];
  bool _wide = false;

  @override
  GestureArenaEntry add(int pointer, GestureArenaMember member) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      if (_fingers.isEmpty) _wide = false;
      _fingers.add(pointer);
      if (_fingers.length > 1 || _losesToAList(member)) _widen();
      if (member is HorizontalDragGestureRecognizer) _set(member);
      if (member is VerticalDragGestureRecognizer) _set(member);
    }
    return super.add(pointer, member);
  }

  bool _losesToAList(GestureArenaMember member) => switch (member) {
    ScaleGestureRecognizer(:final gestureSettings) =>
      (gestureSettings?.touchSlop ?? kTouchSlop) < kIosDragSlop,
    // One that starts after a hold lets the list go first anyway.
    DelayedMultiDragGestureRecognizer() => false,
    MultiDragGestureRecognizer() => true,
    GestureRecognizer() => false,
    // A team.
    _ => true,
  };

  void _set(DragGestureRecognizer drag) {
    if (!_wide) {
      drag.gestureSettings = _quick;
      _quickened.add(drag);
    } else if (drag.gestureSettings == _quick) {
      drag.gestureSettings = null;
    }
  }

  void _widen() {
    _wide = true;
    for (final drag in _quickened) {
      drag.gestureSettings = null;
    }
    _quickened.clear();
  }

  @override
  void sweep(int pointer) {
    forget(pointer);
    super.sweep(pointer);
  }

  /// A cancelled touch ends without a [sweep].
  void forget(int pointer) {
    _fingers.remove(pointer);
    if (_fingers.isEmpty) _quickened.clear();
  }
}

/// Puts a [QuickDragArena] in the app's binding.
mixin QuickDrags on GestureBinding {
  final _arena = QuickDragArena();

  @override
  GestureArenaManager get gestureArena => _arena;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    super.handleEvent(event, entry);
    if (event is PointerCancelEvent) _arena.forget(event.pointer);
  }
}

/// Takes away Flutter's second wait from iOS's bounce, its parent: once the
/// drag has started, that one holds the list for another 3.5, so the finger is
/// one more frame ahead.
class QuickStartScrollPhysics extends ScrollPhysics {
  const QuickStartScrollPhysics({super.parent});

  @override
  QuickStartScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      QuickStartScrollPhysics(parent: buildParent(ancestor));

  @override
  double? get dragStartDistanceMotionThreshold => null;
}
