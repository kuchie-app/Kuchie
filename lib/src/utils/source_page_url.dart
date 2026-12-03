// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'extensions/custom_extensions.dart';

/// The page a series or chapter has on its source's own site.
///
/// Servers know [realUrl] only once they fetched the details, so most restored
/// libraries lack it; extensions keep [url] relative to their [homeUrl].
String? sourcePageUrl({String? realUrl, String? url, String? homeUrl}) {
  if (realUrl.isNotBlank) return realUrl;
  if (url.isBlank) return null;
  if (url!.startsWith('http://') || url.startsWith('https://')) return url;
  if (homeUrl.isBlank || !url.startsWith('/')) return null;
  return homeUrl!.endsWith('/')
      ? '${homeUrl.substring(0, homeUrl.length - 1)}$url'
      : '$homeUrl$url';
}
