// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Upper bound so a stuck or endless animation never drops the work.
const _maxWait = Duration(milliseconds: 1200);

/// Runs [action] once no Flutter animation is ticking, such as a page
/// sliding in or popping back, or after a short bound when something keeps
/// animating. Keeps refetches and their rebuilds out of page transitions.
///
/// A pushed page first builds offstage with its animation reported as done;
/// the push ticker already runs then, so this still waits for the slide.
void runAfterAnimations(VoidCallback action) {
  final binding = SchedulerBinding.instance;
  var done = false;
  Timer? fallback;
  void run() {
    if (done) return;
    done = true;
    fallback?.cancel();
    action();
  }

  // Tickers book their next frame while running, so after a frame a zero
  // count means every animation has stopped.
  void check(Duration _) {
    if (done) return;
    if (binding.transientCallbackCount == 0) {
      run();
    } else {
      binding.addPostFrameCallback(check);
    }
  }

  fallback = Timer(_maxWait, run);
  binding.addPostFrameCallback(check);
  binding.ensureVisualUpdate();
}
