import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/account/data/account_actions.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/data/server_account_capability.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/account/presentation/account_code_dialog.dart';
import 'package:kuchie/src/features/auth/data/auth_session_status.dart';
import 'package:kuchie/src/features/settings/presentation/connection/connection_account_section.dart';
import 'package:kuchie/src/features/settings/presentation/connection/inline_auth_section.dart';
import 'package:kuchie/src/features/settings/presentation/server/widget/credential_popup/login_credentials_popup.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Actions extends AccountActions {
  _Actions(super.ref);
  final submissions = <List<String?>>[];
  int signOutCalls = 0;
  @override
  Future<void> redeemCode({
    required String code,
    String? username,
    required String password,
  }) async {
    submissions.add([code, username, password]);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

void main() {
  late SharedPreferences preferences;
  late _Actions actions;
  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    AccountCapability capability = AccountCapability.unknown,
    bool stored = false,
  }) async {
    // Drop the previous scope so its provider cache cannot leak into this mount.
    await tester.pumpWidget(const SizedBox());
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      DBKeys.authType.name: AuthType.uiLogin.index,
    });
    preferences = await SharedPreferences.getInstance();
    await tester.binding.setSurfaceSize(const Size(600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          settledAccountAccessProvider.overrideWithValue(
            AccountAccess(capability: capability),
          ),
          hasStoredCredentialsProvider.overrideWithValue(stored),
          accountActionsProvider.overrideWith((ref) => actions = _Actions(ref)),
          accountProbeHttpClientProvider.overrideWithValue(
            () => MockClient.streaming((request, body) async {
              return http.StreamedResponse(
                Stream.value(
                  utf8.encode(
                    '{"data":null,"errors":[{"message":"Unauthorized"}]}',
                  ),
                ),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Signed in and Sign out stand in a card, in line with the row above',
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
    (tester) async {
      await mount(tester, const InlineAuthSection(), stored: true);
      Finder text(Finder row) =>
          find.descendant(of: row, matching: find.byType(Text)).first;
      final above = tester
          .getTopLeft(text(find.byType(ConnectionAuthTypeTile)))
          .dx;
      for (final row in ['Signed in', 'Sign out']) {
        expect(
          find.ancestor(
            of: find.text(row),
            matching: find.byType(SettingsGroupCard),
          ),
          findsOneWidget,
        );
        expect(tester.getTopLeft(find.text(row)).dx, above);
      }
    },
  );

  testWidgets(
    'signing in is one card with the method, and offered once',
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
    (tester) async {
      await mount(tester, const ConnectionAccountSection());
      final card = find.ancestor(
        of: find.byType(ConnectionAuthTypeTile),
        matching: find.byType(SettingsGroupCard),
      );
      for (final field in ['Username', 'Password']) {
        expect(
          find.descendant(
            of: card,
            matching: find.widgetWithText(TextField, field),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: card, matching: find.text('Test connection')),
        findsOneWidget,
      );
      expect(find.text('Sign in'), findsOneWidget);
      // Signed in, the fields are gone.
      await mount(tester, const ConnectionAccountSection(), stored: true);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Sign in'), findsNothing);
      expect(find.text('Sign out'), findsOneWidget);
    },
  );

  testWidgets(
    'UI login entry points reach recovery, and logout preserves mode',
    (tester) async {
      for (final popup in [false, true]) {
        await mount(
          tester,
          popup
              ? const LoginCredentialsPopup(authType: AuthType.uiLogin)
              : const InlineAuthSection(),
        );
        expect(find.text('Create account'), findsOneWidget);
        expect(find.text('Reset password'), findsOneWidget);
        await tester.tap(find.text('Reset password'));
        await tester.pumpAndSettle();
        final dialog = tester.widget<AccountCodeDialog>(
          find.byType(AccountCodeDialog),
        );
        expect(dialog.mode, AccountCodeMode.recovery);
        await dialog.onSubmit(code: 'code', password: 'password');
        expect(actions.submissions, [
          ['code', null, 'password'],
        ]);
      }

      await mount(tester, const InlineAuthSection(), stored: true);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Sign out'));
      await tester.pumpAndSettle();
      expect(actions.signOutCalls, 1);
      expect(preferences.getInt(DBKeys.authType.name), AuthType.uiLogin.index);
    },
  );
}
