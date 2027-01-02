// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/db_keys.dart';
import '../../../constants/endpoints.dart';
import '../../../constants/enum.dart';
import '../../../global_providers/global_providers.dart';
import '../../../routes/router_config.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../../utils/platform/web_auth_mode.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/popup_widgets/radio_list_popup.dart';
import '../../account/data/account_notice.dart';
import '../../account/data/server_account_capability.dart';
import '../../account/presentation/account_code_dialog.dart';
import '../../local_collection/presentation/local_ui.dart';
import '../../settings/data/server_connection/auth_username.dart';
import '../../settings/data/server_connection/server_port.dart';
import '../../settings/data/server_connection/server_url.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../data/auth_coordinator.dart';
import 'auth_failure_text.dart';
import 'insecure_sign_in.dart';
import 'sign_in_action.dart';
import 'sign_in_again.dart';

/// Asks for the password again after the server stopped taking the saved
/// login. The name is filled in, and what is only needed when the server
/// itself changed waits under Advanced.
class SignInAgainSheet extends HookConsumerWidget {
  const SignInAgainSheet({super.key, required this.authType});

  /// How the server asks to sign in now.
  final AuthType authType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.theme.colorScheme;
    final isWeb = ref.watch(isWebProvider);
    final mode = useState(authType);
    final username = useTextEditingController(
      text: ref.read(authUsernameProvider) ?? '',
    );
    final password = useTextEditingController();
    final passwordFocus = useFocusNode();
    final nameKnown = useMemoized(() => username.text.isNotBlank);
    final passwordShown = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    // The server asks in another way than before, or for nothing: show it.
    final advanced = useState(
      authType == AuthType.none || authType != ref.read(authTypeKeyProvider),
    );
    useListenable(Listenable.merge([username, password]));

    final url = Endpoints.baseApi(
      baseUrl: ref.watch(serverUrlProvider) ?? DBKeys.serverUrl.initial,
      port: ref.watch(serverPortProvider),
      addPort: ref.watch(serverPortToggleProvider).ifNull(),
      appendApiToUrl: false,
    );
    final showAccountCodes = useAccountCodesOffered(ref, url, mode.value);
    final asksPassword = mode.value != AuthType.none;
    final unsupported = isWeb && isWebUnsupportedAuthMode(mode.value);
    final ready =
        !unsupported &&
        (!asksPassword ||
            (username.text.isNotBlank && password.text.isNotBlank));

    Future<void> signIn() async {
      if (!ready || busy.value) return;
      busy.value = true;
      error.value = null;
      var signedIn = false;
      try {
        if (!await confirmInsecureSignIn(context, url) || !context.mounted) {
          return;
        }
        await performSignIn(
          ref,
          authType: mode.value,
          serverBaseUrl: url,
          username: username.text,
          password: password.text,
        );
        // The password manager may offer to keep it.
        TextInput.finishAutofillContext();
        signedIn = true;
        if (context.mounted) Navigator.pop(context);
      } catch (failure) {
        if (!context.mounted) return;
        error.value = authFailureText(context, classifyAuthError(failure).kind);
        // A field takes the focus back only once it is enabled again.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) passwordFocus.requestFocus();
        });
      } finally {
        // It stays busy while it closes.
        if (!signedIn && context.mounted) busy.value = false;
      }
    }

    Future<void> useCode(AccountCodeMode code) async {
      final completed = await redeemAccountCode(context, ref, code);
      if (completed && context.mounted) Navigator.pop(context);
    }

    String modeName(AuthType mode) => switch (mode) {
      AuthType.none => l10n.serverAuthNone,
      AuthType.basic => l10n.serverAuthBasic,
      AuthType.simpleLogin => l10n.serverAuthSimple,
      AuthType.uiLogin => l10n.serverAuthUi,
    };

    void pickMode() => showDialog<void>(
      context: context,
      builder: (dialog) => RadioListPopup<AuthType>(
        title: l10n.onboardingAuthMode,
        optionList: connectionAuthChoices(isWeb: isWeb),
        value: mode.value,
        getOptionTitle: modeName,
        onChange: (option) {
          Navigator.pop(dialog);
          mode.value = option;
          error.value = null;
        },
      ),
      animationStyle: context.motionStyle,
    );

    void openConnection() {
      Navigator.pop(context);
      const ConnectionRoute().push(rootNavigatorKey.currentContext ?? context);
    }

    final host = Uri.tryParse(url)?.host ?? '';
    final reason =
        signInNotice(context, ref.watch(accountNoticeProvider)) ??
        switch (authType) {
          _ when host.isEmpty => l10n.authSessionExpired,
          AuthType.basic => localText(
            context,
            '$host no longer accepts the saved password.',
            '$host tidak lagi menerima kata sandi yang tersimpan.',
          ),
          _ => localText(
            context,
            'Your session on $host has ended.',
            'Sesi di $host sudah berakhir.',
          ),
        };
    final failure = unsupported ? l10n.webUnsupportedAuthMode : error.value;

    final sheet = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSheetHeader(
          title: localText(context, 'Sign in again', 'Masuk lagi'),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Text(
                    reason,
                    style: TextStyle(
                      fontSize: 15,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (asksPassword)
                  AutofillGroup(
                    child: SettingsGroupCard(
                      children: [
                        SettingsTextFieldRow(
                          controller: username,
                          hint: l10n.userName,
                          enabled: !busy.value,
                          autofocus: !nameKnown,
                          autofillHints: const [AutofillHints.username],
                          textInputAction: TextInputAction.next,
                        ),
                        SettingsTextFieldRow(
                          controller: password,
                          hint: l10n.password,
                          obscure: !passwordShown.value,
                          enabled: !busy.value,
                          focusNode: passwordFocus,
                          autofocus: nameKnown,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.go,
                          onSubmitted: (_) => signIn(),
                          trailing: IconButton(
                            tooltip: passwordShown.value
                                ? l10n.koreaderSyncHidePassword
                                : l10n.koreaderSyncShowPassword,
                            icon: Icon(
                              passwordShown.value
                                  ? FluentIcons.eye_24_regular
                                  : FluentIcons.eye_off_24_regular,
                              color: colors.onSurfaceVariant,
                            ),
                            onPressed: () =>
                                passwordShown.value = !passwordShown.value,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (failure != null)
                  Semantics(
                    liveRegion: true,
                    child: SettingsGroupFooter(failure, color: colors.error),
                  ),
                SettingsPillButton(
                  label: l10n.onboardingSignIn,
                  onPressed: ready && !busy.value ? signIn : null,
                  child: busy.value
                      ? Semantics(
                          label: l10n.onboardingSigningIn,
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.primary,
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 4),
                Center(
                  child: TextButton.icon(
                    iconAlignment: IconAlignment.end,
                    icon: Icon(
                      advanced.value
                          ? FluentIcons.chevron_up_24_regular
                          : FluentIcons.chevron_down_24_regular,
                      size: 16,
                    ),
                    label: Text(l10n.advanced),
                    onPressed: () => advanced.value = !advanced.value,
                  ),
                ),
                if (advanced.value) ...[
                  const SizedBox(height: 8),
                  SettingsGroupCard(
                    children: [
                      SettingsChoiceTile(
                        title: l10n.onboardingAuthMode,
                        value: modeName(mode.value),
                        onTap: busy.value ? null : pickMode,
                      ),
                      if (showAccountCodes) ...[
                        SettingsActionRow(
                          title: l10n.accountRecoveryTitle,
                          onTap: busy.value
                              ? null
                              : () => useCode(AccountCodeMode.recovery),
                        ),
                        SettingsActionRow(
                          title: l10n.accountRegistrationTitle,
                          onTap: busy.value
                              ? null
                              : () => useCode(AccountCodeMode.registration),
                        ),
                      ],
                      SettingsActionRow(
                        title: l10n.serverUnreachableAction,
                        onTap: busy.value ? null : openConnection,
                      ),
                    ],
                  ),
                  SettingsGroupFooter(l10n.authReverseProxyHelp),
                  if (mode.value == AuthType.uiLogin)
                    SettingsGroupFooter(l10n.authImageUrlLogWarning),
                ],
              ],
            ),
          ),
        ),
      ],
    );
    final theme = context.theme;
    return Theme(
      // A group's own colour is lost on the sheet's glass.
      data: theme.copyWith(
        cardTheme: theme.cardTheme.copyWith(
          color: colors.onSurface.withValues(alpha: .06),
        ),
      ),
      child: sheet,
    );
  }
}
