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

/// Opens a web link in the in-app WebView, so the user stays in Kuchie. The
/// WebView's own "open in browser" button still hands it to the browser.
Future<void> launchUrlInWeb(
  BuildContext context,
  String url, [
  Toast? toast,
  String? failureMessage,
]) async {
  final uri = Uri.tryParse(url.trim());
  final scheme = uri?.scheme.toLowerCase();
  if (!kIsWeb && (scheme == 'http' || scheme == 'https')) {
    return openInAppWebView(context, url, toast: toast);
  }
  return launchUrlExternally(context, url, toast, failureMessage);
}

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
