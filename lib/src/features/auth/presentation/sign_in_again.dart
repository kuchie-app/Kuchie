// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/db_keys.dart';
import '../../../constants/enum.dart';
import '../../../global_providers/global_providers.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../account/data/account_notice.dart';
import '../../local_collection/data/local_collection_platform.dart';
import '../../sync/controller/server_mode.dart';
import '../data/auth_lifecycle_observer.dart';
import '../data/auth_recovery_target.dart';
import '../data/auth_state.dart';
import 'sign_in_again_sheet.dart';

/// The sheet's own route: it stays when the screens under it change from the
/// server's to this iPhone's copy.
const signInAgainRoute = RouteSettings(name: 'sign-in-again');

class SignInSheetOpen extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool open) {
    if (ref.mounted) state = open;
  }
}

/// Whether the sheet that asks to sign in again is on screen.
final signInSheetOpenProvider = NotifierProvider<SignInSheetOpen, bool>(
  SignInSheetOpen.new,
);

/// Opens the sheet to sign in again, once however often it is asked for.
void openSignInAgain(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  final page = rootNavigatorKey.currentState?.overlay?.context;
  if (page == null || container.read(signInSheetOpenProvider)) return;
  final open = container.read(signInSheetOpenProvider.notifier)..set(true);
  final mode =
      container.read(authRecoveryTargetProvider) ??
      container.read(authTypeKeyProvider) ??
      DBKeys.authType.initial;
  showAppBottomSheet<void>(
    context: page,
    routeSettings: signInAgainRoute,
    builder: (_) => SignInAgainSheet(authType: mode),
  ).whenComplete(() => open.set(false));
}

/// What the sign-in is needed for, when it isn't just a session that ended.
String? signInNotice(BuildContext context, AccountNoticeKind? notice) =>
    switch (notice) {
      AccountNoticeKind.passwordUnconfirmed =>
        context.l10n.accountPasswordUnconfirmed,
      AccountNoticeKind.passwordSignInRequired =>
        context.l10n.accountPasswordSignInRequired,
      null => null,
    };

/// Asks once to sign in again when the server no longer takes the saved
/// login. Closed, Kuchie goes on without the server; Sync says it as well.
class SignInAgainHost extends ConsumerStatefulWidget {
  const SignInAgainHost({super.key, required this.child, this.enabled = true});
  final bool enabled;
  final Widget child;

  @override
  ConsumerState<SignInAgainHost> createState() => _SignInAgainHostState();
}

class _SignInAgainHostState extends ConsumerState<SignInAgainHost> {
  late final AuthLifecycleObserver _authObserver;

  @override
  void initState() {
    super.initState();
    // Android Doze suspends timers, so resume must trigger an overdue refresh.
    _authObserver = AuthLifecycleObserver(ref);
    if (widget.enabled) _enable();
  }

  @override
  void didUpdateWidget(covariant SignInAgainHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled == oldWidget.enabled) return;
    if (widget.enabled) {
      _enable();
    } else {
      WidgetsBinding.instance.removeObserver(_authObserver);
    }
  }

  void _enable() {
    WidgetsBinding.instance.addObserver(_authObserver);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.enabled) return;
      if (ref.read(accountNoticeProvider) != null ||
          ref.read(authRecoveryTargetProvider) != null) {
        _open();
      } else if (ref.read(needsReauthProvider)) {
        _findOutHow();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_authObserver);
    super.dispose();
  }

  void _open() {
    // Sync turned off, or a server still being connected: not now.
    if (supportsLocalCollection &&
        !ref.read(serverModeProvider.notifier).wanted) {
      return;
    }
    openSignInAgain(context);
  }

  /// How the server wants it, which opens the sheet.
  void _findOutHow() => unawaited(
    ref.read(authModeReconcilerProvider).reconcile(authFailure: true),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    ref.listen<bool>(needsReauthProvider, (_, needed) {
      if (needed) _findOutHow();
    });
    ref.listen<AuthType?>(authRecoveryTargetProvider, (_, target) {
      if (target == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.enabled) _open();
      });
    });
    return widget.child;
  }
}
