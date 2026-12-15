// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../constants/db_keys.dart';
import '../../constants/enum.dart';
import '../mixin/shared_preferences_client_mixin.dart';

part 'motion_tier.g.dart';

/// How a screen moves, after the user's choice and the device are weighed.
enum MotionTier {
  /// Every animation, loops and springs included.
  full,

  /// Short fades and slides only: loops stand still, springs settle at once.
  light,

  /// Nothing moves.
  off,
}

@riverpod
class AnimationsModeKey extends _$AnimationsModeKey
    with SharedPreferenceEnumClientMixin<AnimationsMode> {
  @override
  AnimationsMode? build() =>
      initialize(DBKeys.animationsMode, enumList: AnimationsMode.values);
}

/// Under this the iPhone is an older or smaller one (2–3 GB): iPhone 8, X,
/// SE 2, iPad 6. The same line Clean translation uses for its model.
const kLightMotionMemoryBytes = 3500 * 1000 * 1000;

const _channel = MethodChannel('kuchie/apple_liquid_glass');

/// What the device says about itself: little memory, or Low Power Mode on.
@Riverpod(keepAlive: true)
class DeviceMotionHint extends _$DeviceMotionHint {
  AppLifecycleListener? _lifecycle;

  @override
  bool build() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    _lifecycle = AppLifecycleListener(onResume: _check);
    ref.onDispose(() => _lifecycle?.dispose());
    _check();
    return false;
  }

  Future<void> _check() async {
    final memory = await _ask<int>('physicalMemory');
    final lowPower = await _ask<bool>('lowPowerMode');
    state =
        (memory != null && memory < kLightMotionMemoryBytes) ||
        lowPower == true;
  }

  /// Null when the bridge cannot answer: tests, other platforms, an old build.
  static Future<T?> _ask<T>(String method) async {
    try {
      return await _channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

MotionTier resolveMotionTier({
  required AnimationsMode mode,
  required bool systemReduceMotion,
  required bool deviceIsLight,
}) {
  if (systemReduceMotion || mode == AnimationsMode.off) return MotionTier.off;
  return switch (mode) {
    AnimationsMode.full => MotionTier.full,
    AnimationsMode.light => MotionTier.light,
    _ => deviceIsLight ? MotionTier.light : MotionTier.full,
  };
}

/// Carries the tier to every screen; ReduceMotionScope puts it in place.
class MotionTierScope extends InheritedWidget {
  const MotionTierScope({super.key, required this.tier, required super.child});

  final MotionTier tier;

  @override
  bool updateShouldNotify(MotionTierScope oldWidget) => tier != oldWidget.tier;
}

extension MotionTierContext on BuildContext {
  MotionTier get motionTier =>
      dependOnInheritedWidgetOfExactType<MotionTierScope>()?.tier ??
      (MediaQuery.maybeDisableAnimationsOf(this) == true
          ? MotionTier.off
          : MotionTier.full);

  /// [full] at full motion, about 60% of it when light, zero when off.
  Duration motionDuration(Duration full) => switch (motionTier) {
    MotionTier.full => full,
    MotionTier.light => full * .6,
    MotionTier.off => Duration.zero,
  };

  /// Springs and overshoots only at full motion.
  Curve motionCurve(Curve full) =>
      motionTier == MotionTier.full ? full : Curves.easeOutCubic;

  /// Loops (illustrations, previews) only at full motion.
  bool get motionLoops => motionTier == MotionTier.full;
}
