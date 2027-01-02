// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/in_app_web_view.dart';
import 'extensions/custom_extensions.dart';
import 'misc/toast/toast.dart';
import 'platform/platform_runtime.dart';

/// Opens a web link inside Kuchie: in iOS's own Safari view, with its Reader,
/// translation and page menu, in the browser's tab on Android, and in the
/// in-app WebView elsewhere.
///
/// A source's or server's page goes to [openInAppWebView] instead: what is
/// signed in to there has to reach the extensions, and Safari keeps its
/// cookies to itself.
Future<void> launchUrlInWeb(
  BuildContext context,
  String url, [
  Toast? toast,
  String? failureMessage,
]) async {
  final uri = Uri.tryParse(url.trim());
  final scheme = uri?.scheme.toLowerCase();
  if (!kIsWeb && (scheme == 'http' || scheme == 'https')) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final opened = await _safariPage.invokeMethod<bool>('open', {
        'url': uri.toString(),
        'dark': Theme.of(context).brightness == Brightness.dark,
      });
      if (opened == true || !context.mounted) return;
    }
    if (isAndroidRuntime) {
      // The browser's own tab, over Kuchie. Without a browser that has them,
      // the in-app WebView below.
      if (await supportsLaunchMode(LaunchMode.inAppBrowserView) &&
          await launchUrl(uri!, mode: LaunchMode.inAppBrowserView)) {
        return;
      }
      if (!context.mounted) return;
    }
    return openInAppWebView(context, url, toast: toast);
  }
  return launchUrlExternally(context, url, toast, failureMessage);
}

const _safariPage = MethodChannel('kuchie/safari_page');

/// Hands a link to the system browser. Only for flows a WebView breaks: the
/// WebView's "open in browser" button, sign-ins that need the browser, and
/// file downloads.
Future<void> launchUrlExternally(
  BuildContext context,
  String url, [
  Toast? toast,
  String? failureMessage,
]) async {
  final uri = Uri.tryParse(url);
  // Restrict to http(s): these URLs come from server/source data, and a
  // malicious source could otherwise trigger arbitrary intents (intent://, tel:, etc).
  final scheme = uri?.scheme.toLowerCase();
  final launched =
      uri != null &&
      (scheme == 'http' || scheme == 'https') &&
      await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: "_blank",
      );
  if (!launched) {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      toast?.showError(failureMessage ?? context.l10n.errorLaunchURL(url));
    }
  }
}
