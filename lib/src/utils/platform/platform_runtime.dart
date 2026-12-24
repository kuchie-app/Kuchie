// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/foundation.dart';

/// Test override; null uses the real platform.
@visibleForTesting
bool? debugDesktopPlatformOverride;

/// Check !kIsWeb first: dart:io Platform throws on web.
bool get isDesktopPlatform =>
    debugDesktopPlatformOverride ??
    (!kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS));

bool get isKeyboardRuntime => kIsWeb || isDesktopPlatform;

/// An iPad or iPhone can have a mouse connected at any time.
bool get isMouseWheelRuntime =>
    isKeyboardRuntime || (!kIsWeb && Platform.isIOS);

/// Test override for Android-only controls; null uses the real platform.
@visibleForTesting
bool? debugAndroidOverride;

/// Test override for macOS layout; null uses the real platform.
@visibleForTesting
bool? debugMacOSOverride;

bool get isMacOSRuntime =>
    debugMacOSOverride ?? (!kIsWeb && Platform.isMacOS);

/// Test override for Linux layout; null uses the real platform.
@visibleForTesting
bool? debugLinuxOverride;

bool get isLinuxRuntime =>
    debugLinuxOverride ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux);

bool get isAndroidRuntime =>
    debugAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

/// Kuchie as its own reader, with the Local library and the native bridges:
/// iPhone, iPad and Android.
bool get isMobileRuntime =>
    isAndroidRuntime ||
    (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
