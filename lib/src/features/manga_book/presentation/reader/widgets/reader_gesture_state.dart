// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// Use ref.read for gesture-time flags; watching them would trigger reader rebuilds.

import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/legacy.dart';

/// Snapshot fling state on pointer-down: the first tap arrests it without opening chrome.
final readerTapArrestsFlingProvider = StateProvider<bool>((ref) => false);

/// Read zoom state during gestures so chapter-swipe recognizers yield to page panning.
final readerIsZoomedInProvider = StateProvider<bool>((ref) => false);

/// Ends the zoom state with the strip, so a strip left zoomed in cannot turn
/// off chapter swipes in the next one.
void useZoomStateReset(WidgetRef ref) => useEffect(() {
  // Capture the notifier before teardown; ref is unsafe during hook disposal.
  final notifier = ref.read(readerIsZoomedInProvider.notifier);
  // Providers can't change while widgets build or unmount.
  void reset() => scheduleMicrotask(() {
    if (notifier.mounted) notifier.state = false;
  });
  reset();
  return reset;
}, const []);

/// A finger is holding the strip to scroll it. Ends with the strip, so a
/// reader closed mid-hold never leaves the next one scrolling.
final readerHoldScrollingProvider = StateProvider.autoDispose<bool>(
  (ref) => false,
);
