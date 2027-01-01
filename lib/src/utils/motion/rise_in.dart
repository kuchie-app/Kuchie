// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import 'reduce_motion.dart';

/// Comes up from below when it is called for, for the bars that take each
/// other's place at the bottom of the screen. It goes at once: what comes
/// next is already on its way up.
class RiseIn extends StatefulWidget {
  const RiseIn({
    super.key,
    this.shown = true,
    this.atFirst = true,
    required this.child,
  });

  /// Each change to true brings it up again.
  final bool shown;

  /// Whether it also comes up the first time it is built.
  final bool atFirst;

  final Widget child;

  @override
  State<RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<RiseIn> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  late final _offset = Tween(
    begin: const Offset(0, 1),
    end: Offset.zero,
  ).animate(CurveTween(curve: Curves.easeOutCubic).animate(_controller));
  bool _built = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_built && widget.atFirst && widget.shown && !context.reduceMotion) {
      _controller.value = 0;
      // Native glass is made right after this frame; the way up starts when
      // that is done, or its first half would go by unseen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.forward();
      });
    }
    _built = true;
  }

  @override
  void didUpdateWidget(RiseIn old) {
    super.didUpdateWidget(old);
    if (widget.shown && !old.shown && !context.reduceMotion) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SlideTransition(position: _offset, child: widget.child);
}
