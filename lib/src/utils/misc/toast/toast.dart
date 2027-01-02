// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../routes/router_config.dart';
import '../../../widgets/ios/apple_glass_capability.dart';
import '../../extensions/custom_extensions.dart';
import '../../motion/reduce_motion.dart';
import '../../network/graphql_errors.dart';
import '../../platform/platform_runtime.dart';
import '../readable_error.dart';

part 'toast.g.dart';

class Toast {
  Toast(this._context) {
    // A pending Undo keeps its overlay; re-pointing would strand its queued followers.
    // A closed cover view leaves that overlay unmounted, so re-init then.
    final current = FToast().context;
    if (!_actionVisible || current == null || !current.mounted) {
      _fToast = FToast().init(_context);
    }
  }
  final BuildContext _context;
  FToast _fToast = FToast();

  static bool _actionVisible = false;
  static Timer? _actionTimer;

  /// The notice [showOngoing] has on screen, if any.
  static Object? _ongoing;

  Duration get _fadeDuration =>
      _context.reduceMotion ? Duration.zero : const Duration(milliseconds: 350);

  void show(
    String msg, {
    bool withMicrotask = false,
    bool instantShow = false,
    IconData? icon,
  }) {
    toast() {
      if ((instantShow || _ongoing != null) && !_actionVisible) close();
      _fToast.showToast(
        child: ToastWidget(
          text: msg,
          icon: icon == null
              ? null
              : Icon(icon, size: 20, color: _context.colorScheme.primary),
        ),
        gravity: ToastGravity.BOTTOM,
        positionedToastBuilder: _centeredBuilder(),
        fadeDuration: _fadeDuration,
      );
    }

    if (withMicrotask) {
      Future.microtask(toast);
    } else {
      toast();
    }
  }

  /// Keeps [message] on screen until the returned function is called. Another
  /// toast takes its place.
  VoidCallback showOngoing(ValueListenable<String> message) {
    if (_actionVisible) return () {};
    close();
    final notice = _ongoing = Object();
    _fToast.showToast(
      child: ValueListenableBuilder(
        valueListenable: message,
        builder: (_, text, _) => ToastWidget(text: text),
      ),
      gravity: ToastGravity.BOTTOM,
      positionedToastBuilder: _centeredBuilder(),
      toastDuration: const Duration(hours: 1),
      fadeDuration: _fadeDuration,
      // It stays a while: what lies under it can still be tapped.
      ignorePointer: true,
    );
    return () {
      if (identical(_ongoing, notice)) close();
    };
  }

  void showWithAction(
    String msg, {
    required String actionLabel,
    required VoidCallback onAction,
    Duration duration = const Duration(seconds: 5),
    BuildContext? overlayContext,
  }) {
    final target = overlayContext != null && overlayContext.mounted
        ? overlayContext
        : _context;
    // Anchor to the root navigator so the entry lands above every route, including dialogs.
    final rootContext = Navigator.of(target, rootNavigator: true).context;
    _fToast = FToast().init(rootContext);
    // FToast queues behind earlier toasts; drop the queue so Undo shows now.
    _fToast.removeQueuedCustomToasts();
    _ongoing = null;
    _actionTimer?.cancel();
    _actionVisible = true;
    _fToast.showToast(
      child: ToastWidget(
        text: msg,
        action: TextButton(
          onPressed: () {
            _actionTimer?.cancel();
            _actionVisible = false;
            close();
            onAction();
          },
          style: TextButton.styleFrom(
            foregroundColor: _context.colorScheme.primary,
          ),
          child: Text(actionLabel),
        ),
      ),
      gravity: ToastGravity.BOTTOM,
      positionedToastBuilder: _centeredBuilder(),
      toastDuration: duration,
      fadeDuration: _fadeDuration,
    );
    // Start after display so the guard tracks the visible toast.
    _actionTimer = Timer(
      duration + _fadeDuration,
      () => _actionVisible = false,
    );
  }

  /// Confirms a copy with a check mark, saying what was copied:
  /// “Futari Bus” copied. [what] is the text itself, or the name of a long
  /// one (Debug information); only its first line shows, cut at 40
  /// characters.
  void showCopied(String what) {
    final line = what.trim().split('\n').first.trim().characters;
    final shown = line.length > 40
        ? '${line.take(38).toString().trimRight()}…'
        : '$line';
    show(
      _context.l10n.copiedText(shown),
      instantShow: true,
      icon: Icons.check_circle_rounded,
    );
  }

  /// Shows why a server request failed, saying so when the server is out of reach.
  void showServerError(Object error) {
    final cause = error is OperationMessageException ? error.exception : error;
    showError(
      isConnectionError(cause)
          ? _context.l10n.needsServerConnection
          : readableError(_context, error),
    );
  }

  /// Shows why something failed, in words for the reader.
  void showFailure(Object error) => showError(readableError(_context, error));

  void showError(
    String error, {
    bool withMicrotask = false,
    bool instantShow = false,
  }) {
    final text = isPermissionDenied(error)
        ? _context.l10n.accountPermissionDenied
        : error.trim().isNotBlank
        ? error.trim()
        : _context.l10n.errorSomethingWentWrong;
    toast() {
      if ((instantShow || _ongoing != null) && !_actionVisible) close();
      _fToast.showToast(
        child: ToastWidget(text: text, isError: true),
        gravity: ToastGravity.TOP,
        positionedToastBuilder: _centeredBuilder(),
        fadeDuration: _fadeDuration,
      );
    }

    if (withMicrotask) {
      Future.microtask(toast);
    } else {
      toast();
    }
  }

  void close() {
    _ongoing = null;
    _fToast.removeCustomToast();
  }

  PositionedToastBuilder _centeredBuilder() {
    return (context, child, gravity) {
      final toast = Align(
        alignment: gravity == ToastGravity.TOP
            ? Alignment.topCenter
            : Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: child,
        ),
      );
      if (gravity == ToastGravity.TOP) {
        return Positioned(top: 100, left: 24, right: 24, child: toast);
      }
      // An upright phone has its tab bar there; the glass one is lower.
      final overTabBar =
          context.windowSizeClass < WindowSizeClass.medium &&
          !context.isLandscapePhone;
      final gap = !overTabBar
          ? 24
          : supportsAppleGlass(context)
          ? 64
          : (NavigationBarTheme.of(context).height ?? 80) + 8;
      return Positioned(
        bottom: max(
          MediaQuery.viewPaddingOf(context).bottom + gap,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        left: 24,
        right: 24,
        child: toast,
      );
    };
  }
}

class ToastWidget extends StatelessWidget {
  const ToastWidget({
    super.key,
    required this.text,
    this.icon,
    this.action,
    this.isError = false,
  });
  final String text;
  final Widget? icon;
  final Widget? action;
  final bool isError;
  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final leading =
        icon ??
        (isError
            ? Icon(Icons.error_rounded, size: 20, color: scheme.error)
            : null);
    final textWidget = Text(
      text,
      style: context.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      textAlign: leading != null || action != null
          ? TextAlign.start
          : TextAlign.center,
    );
    // A capsule as wide as its words, like the system's own notices: one
    // line reads as a pill, longer messages keep the same rounded corners.
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(22)),
    );
    final content = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        leading != null ? 14 : 20,
        action != null ? 4 : 12,
        action != null ? 6 : 20,
        action != null ? 4 : 12,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading, const Gap(10)],
          Flexible(child: textWidget),
          if (action != null) ...[const Gap(4), action!],
        ],
      ),
    );
    final panel = DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        // No panel shadow token in the theme; shadow role keeps it neutral in every theme.
        shadows: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: shape),
        child: isAndroidRuntime
            ? ColoredBox(color: scheme.surfaceContainerHighest, child: content)
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: DecoratedBox(
                  // No outline, as iOS draws its notices: the blur and the
                  // shadow set it apart.
                  decoration: ShapeDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.86,
                    ),
                    shape: shape,
                  ),
                  child: content,
                ),
              ),
      ),
    );
    return Material(type: MaterialType.transparency, child: panel);
  }
}

/// Shows [message] in the app's toast from anywhere, without a context.
void showAppNotice(String message) {
  final context = rootNavigatorKey.currentContext;
  if (context != null) Toast(context).show(message, instantShow: true);
}

/// Keeps [message] in the app's toast until the returned function is called.
VoidCallback showOngoingNotice(ValueListenable<String> message) {
  final context = rootNavigatorKey.currentContext;
  return context == null ? () {} : Toast(context).showOngoing(message);
}

@riverpod
Toast? toast(Ref ref) {
  final context = rootNavigatorKey.currentContext;
  if (context == null) {
    return null;
  }
  return Toast(context);
}
