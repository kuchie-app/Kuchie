// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/auth/data/credential_snapshot.dart';
import 'package:kuchie/src/features/auth/data/secure_credentials_provider.dart';
import 'package:kuchie/src/features/offline/data/background/record_seal.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android makes the secure store's key on first use, which holds up an old phone's first
/// picture for seconds. A phone without a saved secret must not get that far.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const store = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory phone;
  late Map<String, String> saved;
  late List<String> calls;

  setUp(() {
    debugAndroidOverride = true;
    debugSecureStoreUsed = false;
    phone = Directory.systemTemp.createTempSync('kuchie-secure');
    saved = {};
    calls = [];
    messenger.setMockMethodCallHandler(
      paths,
      (_) async => '${phone.path}/files',
    );
    messenger.setMockMethodCallHandler(store, (call) async {
      calls.add(call.method);
      final arguments = call.arguments as Map;
      final key = arguments['key'] as String;
      switch (call.method) {
        case 'read':
          return saved[key];
        case 'write':
          saved[key] = arguments['value'] as String;
        case 'delete':
          saved.remove(key);
      }
      return null;
    });
  });

  tearDown(() {
    debugAndroidOverride = null;
    debugSecureStoreUsed = false;
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(store, null);
    phone.deleteSync(recursive: true);
  });

  test(
    'an empty store on Android is not asked until something is saved',
    () async {
      expect(await kSecureStorage.read(key: 'a'), isNull);
      await kSecureStorage.delete(key: 'a');
      await kSecureStorage.write(key: 'a', value: null);
      expect(calls, isEmpty);

      await kSecureStorage.write(key: 'a', value: 'secret');
      expect(await kSecureStorage.read(key: 'a'), 'secret');
      expect(calls, ['write', 'read']);
    },
  );

  test('a secret from an earlier start is found', () async {
    saved['a'] = 'secret';
    File(
      '${phone.path}/shared_prefs/FlutterSecureStorage.xml',
    ).createSync(recursive: true);

    expect(await kSecureStorage.read(key: 'a'), 'secret');
  });

  test('an iPhone always asks its keychain', () async {
    debugAndroidOverride = false;
    saved['a'] = 'secret';

    expect(await secureStoreIsEmpty(), isFalse);
    expect(await kSecureStorage.read(key: 'a'), 'secret');
  });

  test(
    'the first sign-in makes the key that seals background records',
    () async {
      RecordSeal.debugKey = null;
      addTearDown(
        () => RecordSeal.debugKey = Uint8List.fromList(
          List<int>.generate(32, (i) => i),
        ),
      );
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final vault = credentialSnapshot(kSecureStorage, prefs);
      await vault.ensureLoaded(prefs);
      expect(calls, isEmpty);

      expect(
        await vault.update({kUiAccessTokenSecureKey: 'token'}, prefs),
        isTrue,
      );

      expect(RecordSeal.ready, isTrue);
      expect(saved, contains(RecordSeal.storageKey));
    },
  );
}
