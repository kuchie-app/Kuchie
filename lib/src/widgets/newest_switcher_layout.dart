// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/widgets.dart';

/// Lays out an [AnimatedSwitcher] with only the newest child fading out.
///
/// The switcher keeps every child until it has faded. A value that goes back
/// and forth faster than that leaves two with the same key, which breaks the
/// page around it.
Widget newestSwitcherLayout(Widget? current, List<Widget> previous) =>
    AnimatedSwitcher.defaultLayoutBuilder(current, [?previous.lastOrNull]);
