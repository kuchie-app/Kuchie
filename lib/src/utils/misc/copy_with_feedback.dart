import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../routes/router_config.dart';
import 'toast/toast.dart';

/// Copies [text] and confirms it with a light haptic and the app's toast.
void copyWithFeedback(BuildContext context, String text) {
  if (text.trim().isEmpty) return;
  Clipboard.setData(ClipboardData(text: text)).ignore();
  HapticFeedback.selectionClick().ignore();
  final root = rootNavigatorKey.currentContext;
  if (root != null) Toast(root).showCopied();
}
