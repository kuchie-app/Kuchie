import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/diagram/sync_scene.dart';

/// The three steps of "how it works" (design 3.9): local, connected, away.
///
/// Each step lasts about 3.8 seconds and a tap moves on. With Reduce Motion
/// the steps only move on a tap. The last step stays.
class SyncExplainer extends ChangeNotifier {
  SyncExplainer({this.stepDuration = const Duration(milliseconds: 3800)});

  final Duration stepDuration;

  int _step = 0;
  Timer? _timer;
  bool _manual = false;

  /// The step on screen, 0 to 2.
  int get step => _step;

  static int get stepCount => explainerSteps.length;

  /// The scene of the current step.
  SyncScene get scene {
    final (method, status, _) = explainerSteps[_step];
    return sceneFor(method, status);
  }

  /// Starts from the first step. [manual] waits for taps instead of a timer.
  void start({bool manual = false}) {
    _manual = manual;
    goTo(0);
  }

  void goTo(int step) {
    _timer?.cancel();
    _step = step;
    if (!_manual && step < stepCount - 1) _timer = Timer(stepDuration, next);
    notifyListeners();
  }

  void next() {
    if (_step < stepCount - 1) goTo(_step + 1);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
