// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../../widgets/popup_widgets/app_dialog.dart';

/// Asks before a password goes to [url] unencrypted over the internet. True
/// when it may be sent.
Future<bool> confirmInsecureSignIn(BuildContext context, String url) async {
  if (!url.startsWith('http://') || isLocalAddress(url)) return true;
  final proceed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AdaptiveAppAlert(
      icon: const Icon(FluentIcons.warning_24_regular),
      title: Text(context.l10n.authInsecureTransportTitle),
      content: Text(context.l10n.authInsecureTransportWarning),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: Text(context.l10n.cancel),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(dialogCtx, true),
          child: Text(context.l10n.authInsecureTransportContinue),
        ),
      ],
    ),
    animationStyle: context.motionStyle,
  );
  return proceed == true;
}

/// Recognizes localhost, 127.x and RFC1918 IPv4 hosts that skip the insecure-HTTP warning.
@visibleForTesting
bool isLocalAddress(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase();
  if (host == null || host.isEmpty) return false;
  if (host == 'localhost') return true;
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final octets = parts.map(int.tryParse).toList();
  if (octets.any((o) => o == null || o < 0 || o > 255)) return false;
  final a = octets[0]!;
  final b = octets[1]!;
  if (a == 127) return true; // 127.0.0.0/8
  if (a == 10) return true; // 10.0.0.0/8
  if (a == 192 && b == 168) return true; // 192.168.0.0/16
  if (a == 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12
  return false;
}
