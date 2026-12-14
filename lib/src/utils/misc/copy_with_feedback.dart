import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../routes/router_config.dart';
import 'toast/toast.dart';

/// Copies [text] and says what was copied: “Title” copied. A long text is
/// cut short in the toast, never on the clipboard.
void copyWithFeedback(BuildContext context, String text) {
  if (text.trim().isEmpty) return;
  Clipboard.setData(ClipboardData(text: text)).ignore();
  HapticFeedback.selectionClick().ignore();
  final root = rootNavigatorKey.currentContext;
  if (root == null) return;
  Toast(root).showCopied(text);
}
