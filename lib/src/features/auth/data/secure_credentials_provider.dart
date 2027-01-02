// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../utils/logger/logger.dart';
import '../../../utils/platform/platform_runtime.dart';

part 'secure_credentials_provider.g.dart';

/// Uses secure platform storage for bearer-equivalent secrets.
/// Android migration keeps a backup; unrecoverable decryption errors reset the store for re-login.
@Riverpod(keepAlive: true)
FlutterSecureStorage secureStorage(Ref ref) => kSecureStorage;

/// Background isolates must use the same storage options to access the same credentials.
const FlutterSecureStorage kSecureStorage = _SecureStorage(
  aOptions: AndroidOptions(migrateWithBackup: true),
  // The login keychain works unsigned; the data-protection keychain requires a restricted entitlement.
  mOptions: MacOsOptions(usesDataProtectionKeychain: false),
);

/// Android's store makes its key on first use, even to find nothing. That takes an old phone
/// seconds, in which it may draw nothing, so an empty store is never asked.
class _SecureStorage extends FlutterSecureStorage {
  const _SecureStorage({super.aOptions, super.mOptions});

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => await secureStoreIsEmpty()
      ? null
      : super.read(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (await secureStoreIsEmpty()) return;
    await super.delete(
      key: key,
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      return delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    _storeUsed = true;
    await super.write(
      key: key,
      value: value,
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
  }
}

bool _storeUsed = false;

@visibleForTesting
set debugSecureStoreUsed(bool used) => _storeUsed = used;

/// Whether this Android phone has no secret saved yet. Other platforms never say so.
Future<bool> secureStoreIsEmpty() async {
  if (_storeUsed || !isAndroidRuntime) return false;
  try {
    final support = await getApplicationSupportDirectory();
    final saved = Directory(p.join(support.parent.path, 'shared_prefs'));
    // Every file flutter_secure_storage keeps starts like this.
    _storeUsed =
        saved.existsSync() &&
        saved.listSync().any(
          (file) => p.basename(file.path).startsWith('FlutterSecure'),
        );
  } catch (error) {
    logger.w('Could not look for saved secrets: $error');
    _storeUsed = true;
  }
  return !_storeUsed;
}

bool _keychainRefused = false;
bool _writeFailed = false;

/// A refused read suppresses further keychain prompts for this launch.
bool get keychainRefusedThisRun => _keychainRefused;

/// Failed persistence leaves sign-in active in memory but unsaved for the next launch.
bool get credentialWriteFailedThisRun => _writeFailed;

@visibleForTesting
void debugResetKeychainRefusal() {
  _keychainRefused = false;
  _writeFailed = false;
}

void resetCredentialWriteFailure() => _writeFailed = false;

void markCredentialPersistenceFailed() => _writeFailed = true;

String _describe(Object error) => error is PlatformException
    ? '${error.code} (details: ${error.details})'
    : error.runtimeType.toString();

/// Refused reads return null and suppress later reads for this launch to avoid repeated prompts.
Future<String?> readSecureOrAbsent(
  FlutterSecureStorage storage,
  String key,
) async {
  if (_keychainRefused) return null;
  try {
    return await storage.read(key: key);
  } catch (error) {
    _keychainRefused = true;
    logger.w(
      'Keychain refused a read for $key; treating credentials as absent for '
      'this run: ${_describe(error)}',
    );
    return null;
  }
}

/// Returns whether persistence succeeded; refusal leaves the caller's in-memory value active.
Future<bool> writeSecure(
  FlutterSecureStorage storage,
  String key,
  String? value,
) async {
  try {
    await storage.write(key: key, value: value);
    return true;
  } catch (error) {
    _keychainRefused = true;
    logger.w(
      'Keychain refused a write for $key; keeping it in memory for this run: '
      '${_describe(error)}',
    );
    return false;
  }
}

/// Returns false on refusal; in-memory state remains authoritative until persistence is retried.
Future<bool> deleteSecure(FlutterSecureStorage storage, String key) async {
  try {
    await storage.delete(key: key);
    return true;
  } catch (error) {
    logger.w(
      'Keychain refused a delete for $key; retrying on the next credential '
      'mutation: ${_describe(error)}',
    );
    return false;
  }
}
