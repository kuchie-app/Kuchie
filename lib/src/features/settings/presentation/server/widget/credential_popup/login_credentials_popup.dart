// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/endpoints.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../global_providers/global_providers.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/platform/web_auth_mode.dart';
import '../../../../../../widgets/ios/apple_glass_dropdown.dart';
import '../../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../../../widgets/popup_widgets/pop_button.dart';
import '../../../../../account/data/server_account_capability.dart';
import '../../../../../account/presentation/account_code_dialog.dart';
import '../../../../../auth/data/auth_coordinator.dart';
import '../../../../../auth/presentation/auth_failure_text.dart';
import '../../../../../auth/presentation/insecure_sign_in.dart';
import '../../../../../auth/presentation/sign_in_action.dart';
import '../../../../data/server_connection/auth_username.dart';
import '../../../../data/server_connection/server_port.dart';
import '../../../../data/server_connection/server_url.dart';

class LoginCredentialsPopup extends HookConsumerWidget {
  const LoginCredentialsPopup({
    super.key,
    required this.authType,
    this.allowModeSelection = false,
  });

  final AuthType authType;
  final bool allowModeSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMode = useState(this.authType);
    final authType = selectedMode.value;
    final web = ref.watch(isWebProvider);
    final unsupported = web && isWebUnsupportedAuthMode(authType);
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final username = useTextEditingController(
      text: ref.read(authUsernameProvider) ?? '',
    );
    final password = useTextEditingController();
    final testing = useState(false);
    final testResult = useState<String?>(null);
    final testResultIsError = useState(false);
    final probeBaseUrl = Endpoints.baseApi(
      baseUrl: ref.watch(serverUrlProvider) ?? DBKeys.serverUrl.initial,
      port: ref.watch(serverPortProvider),
      addPort: ref.watch(serverPortToggleProvider).ifNull(),
      appendApiToUrl: false,
    );
    final showAccountCodes = useAccountCodesOffered(
      ref,
      probeBaseUrl,
      authType,
    );

    Future<void> openCodeDialog(AccountCodeMode mode) async {
      final completed = await redeemAccountCode(context, ref, mode);
      if (completed && context.mounted) Navigator.pop(context);
    }

    String resolveBaseUrl() {
      final baseUrl = ref.read(serverUrlProvider) ?? DBKeys.serverUrl.initial;
      // Sign-in paths are appended to the server root.
      return Endpoints.baseApi(
        baseUrl: baseUrl,
        port: ref.read(serverPortProvider),
        addPort: ref.read(serverPortToggleProvider).ifNull(),
        appendApiToUrl: false,
      );
    }

    Future<void> doTest() async {
      if (!(formKey.currentState?.validate()).ifNull()) return;
      testing.value = true;
      testResult.value = null;
      try {
        final resolvedUrl = resolveBaseUrl();
        if (!await confirmInsecureSignIn(context, resolvedUrl)) {
          if (!context.mounted) return;
          testing.value = false;
          return;
        }
        final result = await ref
            .read(authCoordinatorProvider.notifier)
            .testConnection(
              authType: authType,
              serverBaseUrl: resolvedUrl,
              username: username.text,
              password: password.text,
              makeGqlClient: () =>
                  ref.read(unauthenticatedGraphQlClientProvider),
            );
        if (!context.mounted) return;
        if (result is TestConnectionSuccess) {
          testResult.value = context.l10n.authTestConnectionSuccess;
          testResultIsError.value = false;
        } else if (result is TestConnectionFailure) {
          testResultIsError.value = true;
          testResult.value = authFailureText(context, result.kind);
        }
      } finally {
        if (context.mounted) testing.value = false;
      }
    }

    Future<void> doSave() async {
      if (unsupported || testing.value) return;
      if (!(formKey.currentState?.validate()).ifNull()) return;
      testing.value = true;
      testResult.value = null;
      try {
        final resolvedUrl = resolveBaseUrl();
        if (!await confirmInsecureSignIn(context, resolvedUrl)) {
          if (!context.mounted) return;
          testing.value = false;
          return;
        }
        await performSignIn(
          ref,
          authType: authType,
          serverBaseUrl: resolvedUrl,
          username: username.text,
          password: password.text,
        );
        if (context.mounted) Navigator.pop(context);
      } catch (e) {
        if (!context.mounted) return;
        testResultIsError.value = true;
        testResult.value = authFailureText(context, classifyAuthError(e).kind);
      } finally {
        if (context.mounted) testing.value = false;
      }
    }

    final authModes = [
      (value: AuthType.none, title: context.l10n.serverAuthNone),
      (value: AuthType.basic, title: context.l10n.serverAuthBasic),
      (value: AuthType.simpleLogin, title: context.l10n.serverAuthSimple),
      (value: AuthType.uiLogin, title: context.l10n.serverAuthUi),
    ];
    void selectAuth(AuthType? mode) {
      if (mode != null) selectedMode.value = mode;
      testResult.value = null;
    }

    return AdaptiveAppAlert(
      scrollable: true,
      title: Text(context.l10n.credentials),
      content: Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (allowModeSelection)
              AppleGlassDropdown<AuthType>(
                id: 'credentials-auth-mode',
                label: context.l10n.serverAuthMode,
                showLabel: true,
                value: authType,
                options: authModes,
                onSelected: testing.value ? null : selectAuth,
                fallback: DropdownButtonFormField<AuthType>(
                  icon: const Icon(FluentIcons.caret_down_24_filled),
                  initialValue: authType,
                  decoration: InputDecoration(
                    labelText: context.l10n.serverAuthMode,
                  ),
                  items: [
                    for (final mode in authModes)
                      DropdownMenuItem(
                        value: mode.value,
                        enabled: !(web && isWebUnsupportedAuthMode(mode.value)),
                        child: Text(mode.title),
                      ),
                  ],
                  onChanged: testing.value ? null : selectAuth,
                ),
              ),
            if (authType != AuthType.none) ...[
              TextFormField(
                controller: username,
                validator: (v) => v.isBlank ? context.l10n.errorUserName : null,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: context.l10n.userName,
                  border: const OutlineInputBorder(),
                ),
              ),
              const Gap(4),
              TextFormField(
                controller: password,
                validator: (v) => v.isBlank ? context.l10n.errorPassword : null,
                obscureText: true,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) {
                  if (!testing.value) doSave();
                },
                decoration: InputDecoration(
                  hintText: context.l10n.password,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            const Gap(12),
            Text(
              context.l10n.authReverseProxyHelp,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).hintColor,
              ),
            ),
            if (authType == AuthType.uiLogin) ...[
              const Gap(8),
              Text(
                context.l10n.authImageUrlLogWarning,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).hintColor,
                ),
              ),
            ],
            if (showAccountCodes)
              Wrap(
                children: [
                  TextButton(
                    onPressed: testing.value
                        ? null
                        : () => openCodeDialog(AccountCodeMode.registration),
                    child: Text(context.l10n.accountRegistrationTitle),
                  ),
                  TextButton(
                    onPressed: testing.value
                        ? null
                        : () => openCodeDialog(AccountCodeMode.recovery),
                    child: Text(context.l10n.accountRecoveryTitle),
                  ),
                ],
              ),
            if (testResult.value != null) ...[
              const Gap(8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 120),
                child: SingleChildScrollView(
                  child: SelectableText(
                    testResult.value!,
                    style: TextStyle(
                      color: testResultIsError.value
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        const PopButton(),
        TextButton(
          onPressed: testing.value || unsupported || authType == AuthType.none
              ? null
              : doTest,
          child: testing.value
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(context.l10n.authTestConnection),
        ),
        ElevatedButton(
          onPressed: testing.value || unsupported ? null : doSave,
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}
