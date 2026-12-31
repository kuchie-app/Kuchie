// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';

import '../../../../../constants/enum.dart';
import 'sharpened_image_provider.dart';

/// Where sharpening stands for a page of the reader.
enum SharpenStage {
  /// Not on screen yet, or it failed to load: the page says so itself.
  loading,

  /// On screen, with its sharpened version on the way.
  working,

  sharpened,

  /// Shown as it is: off, or Auto finds it sharp already.
  asIs,

  /// Shown as it is because the device cannot sharpen it (too large).
  notPossible,
}

typedef PageSharpness = ({SharpenStage stage, PageSharpen level});

/// The sharpness of pages shown lately by their address, for the reader's
/// sign beside the page number. Pages report while they build; those who
/// listen are told once per frame, and only when something changed.
class PageSharpnessLog extends ChangeNotifier {
  final _pages = <String, PageSharpness>{};
  static const _limit = 300;
  bool _telling = false;

  PageSharpness? operator [](String? page) => _pages[page];

  void report(String page, SharpenStage stage, PageSharpen level) {
    final now = (stage: stage, level: level);
    if (_pages[page] == now) return;
    _pages
      ..remove(page)
      ..[page] = now;
    if (_pages.length > _limit) _pages.remove(_pages.keys.first);
    if (_telling || !hasListeners) return;
    _telling = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _telling = false;
      notifyListeners();
    });
  }

  @visibleForTesting
  void clear() => _pages.clear();
}

final pageSharpness = PageSharpnessLog();

/// Notes where [page] stands when it is drawn with [image]: [level] is what
/// it is shown at, null while Auto waits for its size. [drawn] tells whether
/// that version is on screen, [shown] whether any version of the page is.
void reportPageSharpness(
  BuildContext context,
  String page, {
  required PageSharpen? level,
  required ImageProvider image,
  required bool drawn,
  required bool shown,
}) => pageSharpness.report(page, switch (level) {
  null => SharpenStage.loading,
  _ when !drawn && !shown => SharpenStage.loading,
  PageSharpen.off => SharpenStage.asIs,
  _ when !drawn => SharpenStage.working,
  _ when couldNotSharpen(image, context) => SharpenStage.notPossible,
  _ => SharpenStage.sharpened,
}, level ?? PageSharpen.auto);
