// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';

const _channel = MethodChannel('kuchie/web_sign_in');

/// iOS's own sign-in sheet (ASWebAuthenticationSession): opens [url] and
/// gives the kuchie:// address the site sent back to, or null when the user
/// closed it.
Future<Uri?> openWebSignIn(Uri url) async {
  final back = await _channel.invokeMethod<String>('start', {
    'url': url.toString(),
    'scheme': signInScheme(url),
  });
  return back == null ? null : Uri.tryParse(back);
}

/// The scheme the sign-in comes back on: its redirect's, kuchie:// when it
/// names none. Some sites (Comick) only take a reverse-domain scheme.
String signInScheme(Uri url) {
  final redirect = Uri.tryParse(url.queryParameters['redirect_uri'] ?? '');
  final scheme = redirect?.scheme ?? '';
  return scheme.isEmpty || scheme.startsWith('http') ? 'kuchie' : scheme;
}
