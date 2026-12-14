import 'package:flutter/foundation.dart';

/// Counts the times Browse was opened from another tab. Browse then shows
/// Sources from the top at once, whatever tab or place was left open, with
/// no swipe from that tab.
final browseReopened = ValueNotifier<int>(0);
