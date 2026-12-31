// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../../../auth/data/secure_credentials_provider.dart';
import 'file_kind.dart';
import 'import_support.dart';

const _channel = MethodChannel('kuchie/files');

String _passwordKey(String chapterId) => 'kuchie.pdf.$chapterId';

/// The device's own PDF drawing, picture decoders and text encodings:
/// `FilesBridge` on iPhone and Android.
class NativeImportSupport extends ImportSupport {
  const NativeImportSupport();

  @override
  Future<int> pdfPageCount(File pdf, {String? password}) async =>
      await _call<int>('pdfPageCount', {
        'path': pdf.path,
        'password': password,
      }) ??
      0;

  @override
  Future<void> drawPdfPage(
    File pdf,
    int page,
    File target, {
    required int maxWidth,
    String? password,
  }) => _call<bool>('drawPdfPage', {
    'path': pdf.path,
    'password': password,
    'page': page,
    'target': target.path,
    'maxWidth': maxWidth,
  });

  Future<T?> _call<T>(String method, Map<String, Object?> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw ImportException(
        ImportProblem.values.asNameMap()[error.code] ?? ImportProblem.damaged,
      );
    } on MissingPluginException {
      throw const ImportException(ImportProblem.unsupported);
    }
  }

  @override
  Future<String?> decode(Uint8List bytes, String charset) async {
    try {
      return await _channel.invokeMethod<String>('decodeText', {
        'bytes': bytes,
        'charset': charset,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Decodes it as the reader would, but tiny.
  @override
  Future<bool> canShow(File picture) async {
    ui.ImmutableBuffer? buffer;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(picture.path);
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (_, _) => const ui.TargetImageSize(width: 16),
      );
      try {
        (await codec.getNextFrame()).image.dispose();
        return true;
      } finally {
        codec.dispose();
      }
    } on Object {
      return false;
    }
  }

  /// Passwords the keychain refused to keep, for as long as Kuchie runs.
  static final _refused = <String, String>{};

  @override
  Future<void> rememberPassword(String chapterId, String password) async {
    final key = _passwordKey(chapterId);
    if (await writeSecure(kSecureStorage, key, password)) {
      _refused.remove(key);
    } else {
      _refused[key] = password;
    }
  }

  static Future<String?> passwordOf(String chapterId) async {
    final key = _passwordKey(chapterId);
    return _refused[key] ?? await readSecureOrAbsent(kSecureStorage, key);
  }

  static Future<void> forgetPassword(String chapterId) async {
    final key = _passwordKey(chapterId);
    _refused.remove(key);
    await deleteSecure(kSecureStorage, key);
  }
}
