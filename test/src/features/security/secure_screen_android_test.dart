// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/security/app_security.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("Android's switcher is told when Secure screen changes", () async {
    debugAndroidOverride = true;
    addTearDown(() => debugAndroidOverride = null);
    SharedPreferences.setMockInitialValues({'security.secureScreen': true});
    final calls = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('kuchie/device'), (
          call,
        ) async {
          if (call.method == 'hideInRecents') calls.add(call.arguments);
          return null;
        });

    final security = AppSecurityPreferences.instance;
    await security.load();
    expect(calls, [true], reason: 'a kept setting applies at the start');

    await security.setSecureScreen(false);
    expect(calls, [true, false]);
  });
}
