// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';

import 'platform_runtime.dart';

/// What the device says about itself: `physicalMemory` in bytes and
/// `lowPowerMode`. On iOS the glass bridge answers.
MethodChannel get deviceChannel => MethodChannel(
  isAndroidRuntime ? 'kuchie/device' : 'kuchie/apple_liquid_glass',
);
