
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../extensions/custom_extensions.dart';
import 'toast/toast.dart';

abstract class AppUtils {
  static bool isMultiSelectPressed() {
    final keys = HardwareKeyboard.instance;
    return keys.isControlPressed ||
        keys.isMetaPressed ||
        keys.isShiftPressed;
  }

  static Widget wrapOn(Widget Function(Widget)? wrapper, Widget child) {
    if (wrapper != null) {
      return wrapper(child);
    }
    return child;
  }

  static Widget wrapChildIf({
    bool? condition,
    Widget Function(Widget)? wrap,
    Widget Function(Widget)? elseWrap,
    required Widget child,
  }) {
    if (wrap != null && condition.ifNull()) {
      return wrap(child);
    }
    return elseWrap?.call(child) ?? child;
  }

  static T? returnIf<T>(
    bool? condition,
    T? value, [
    T? elseValue,
  ]) {
    if (condition.ifNull()) {
      return value;
    }
    return elseValue;
  }

  static Future<T?> guard<T>(
    Future<T> Function() future,
    Toast? toast, [
    bool Function(Object)? test,
  ]) async =>
      (await AsyncValue.guard(future, test)).valueOrToast(toast);
}
