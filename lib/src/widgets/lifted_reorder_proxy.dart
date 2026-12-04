// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../utils/motion/reduce_motion.dart';

/// A [ReorderableListView.proxyDecorator] that lifts the dragged row a little
/// instead of the default opaque dark sheet, which shows as a black block
/// behind rounded cards and on sheets. [color] backs rows that have no card
/// of their own, so they don't show through the rows they pass over.
ReorderItemProxyDecorator liftedReorderProxy({Color? color}) =>
    (child, _, animation) => AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = Curves.easeOut.transform(animation.value);
        return Transform.scale(
          scale: context.reduceMotion ? 1 : 1 + .03 * t,
          child: Material(
            type: color == null
                ? MaterialType.transparency
                : MaterialType.canvas,
            color: color,
            elevation: color == null ? 0 : 3 * t,
            borderRadius: color == null ? null : BorderRadius.circular(12),
            child: child,
          ),
        );
      },
    );
