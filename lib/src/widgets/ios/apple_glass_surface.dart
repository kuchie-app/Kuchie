// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'apple_glass_capability.dart';

/// Places the native backdrop behind Flutter content without intercepting input.
class AppleGlassSurface extends StatelessWidget {
  const AppleGlassSurface({
    super.key,
    required this.child,
    this.capsule = false,
    this.shade,
  });

  static const double radius = 32;

  final Widget child;

  /// Rounds the short sides fully, for pills shorter than [radius] * 2.
  final bool capsule;

  /// Keeps the glass this colour whatever lies behind it.
  final Color? shade;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: UiKitView(
              key: ValueKey(brightness),
              viewType: 'kuchie/apple_liquid_glass/sheet',
              layoutDirection: Directionality.of(context),
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
              creationParams: {
                'dark': brightness == Brightness.dark,
                if (capsule) 'capsule': true,
                if (shade != null) 'shade': shade!.toARGB32(),
              },
              creationParamsCodec: const StandardMessageCodec(),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Keeps the shadow of the glass bars behind [child] off it. In the light
/// theme that shadow reaches past the bars, onto anything Flutter draws.
class AppleGlassCover extends StatelessWidget {
  const AppleGlassCover({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!appleGlassEnabled(context) ||
        Theme.of(context).brightness == Brightness.dark) {
      return child;
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            child: UiKitView(
              viewType: 'kuchie/apple_liquid_glass/cover',
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            ),
          ),
        ),
        child,
      ],
    );
  }
}
