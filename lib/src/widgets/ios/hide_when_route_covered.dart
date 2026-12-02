// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// Stops compositing a native glass view while another page covers its page.
///
/// iOS draws native views in their own layers. While a page slides over one,
/// as during a push or the back swipe, Flutter content of the covering page
/// painted over that region went missing and showed as a black block. The view
/// stays alive and returns as soon as its page is in front again.
///
/// Every enclosing route counts: a toolbar on a tab page is covered when a
/// detail page covers the whole tab shell, not only when its own tab pushes.
class HideWhenRouteCovered extends StatefulWidget {
  const HideWhenRouteCovered({super.key, required this.child});

  final Widget child;

  @override
  State<HideWhenRouteCovered> createState() => _HideWhenRouteCoveredState();
}

class _HideWhenRouteCoveredState extends State<HideWhenRouteCovered> {
  List<Animation<double>> _watched = const [];
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = <Animation<double>>[];
    var route = ModalRoute.of(context);
    while (route != null) {
      final secondary = route.secondaryAnimation;
      if (secondary != null) next.add(secondary);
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
    _covered = _isCovered();
  }

  // A route's secondary animation runs while the page above it enters or
  // leaves and rests at completed while it stays on top.
  bool _isCovered() => _watched.any(
    (animation) => animation.status != AnimationStatus.dismissed,
  );

  void _onStatus(AnimationStatus _) {
    final covered = _isCovered();
    if (covered != _covered && mounted) setState(() => _covered = covered);
  }

  @override
  void dispose() {
    for (final animation in _watched) {
      animation.removeStatusListener(_onStatus);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Visibility(
    visible: !_covered,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: widget.child,
  );
}
