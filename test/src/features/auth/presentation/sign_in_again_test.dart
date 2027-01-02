import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/account/data/account_notice.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/data/server_account_capability.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/auth/data/auth_coordinator.dart';
import 'package:kuchie/src/features/auth/data/auth_recovery_target.dart';
import 'package:kuchie/src/features/auth/data/auth_state.dart';
import 'package:kuchie/src/features/auth/data/basic_credentials_rejected.dart';
import 'package:kuchie/src/features/auth/data/pending_tracker_oauth_store.dart';
import 'package:kuchie/src/features/auth/data/pending_tracker_oauth_store_stub.dart'
    as pending;
import 'package:kuchie/src/features/auth/presentation/sign_in_again.dart';
import 'package:kuchie/src/features/auth/presentation/sign_in_again_sheet.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers a sign-in when the test says so.
class _Coordinator extends AuthCoordinator {
  final signIns = <(AuthType, String, String)>[];
  var answer = Completer<void>();

  Future<void> _asked(AuthType mode, String name, String password) {
    signIns.add((mode, name, password));
    return answer.future;
  }

  @override
  Future<void> loginBasic({
    required String serverBaseUrl,
    required String username,
    required String password,
  }) => _asked(AuthType.basic, username, password);

  @override
  Future<void> loginUi({
    required GraphQLClient gqlClient,
    required String username,
    required String password,
    String? serverBaseUrl,
  }) => _asked(AuthType.uiLogin, username, password);
}

class _Mode extends ServerMode {
  _Mode({required this.on});

  final bool on;

  @override
  bool build() => on;

  @override
  bool get wanted => on;
}

/// Finds out that the server wants the same as before.
class _Reconciler extends Fake implements AuthModeReconciler {
  _Reconciler(this._ref);

  final Ref _ref;

  @override
  Future<void> reconcile({bool authFailure = false}) async {
    if (!authFailure) return;
    _ref.read(authRecoveryTargetProvider.notifier).set(AuthType.uiLogin);
  }
}

void main() {
  late ProviderContainer container;
  late _Coordinator coordinator;

  const iPhone = TargetPlatformVariant({TargetPlatform.iOS});
  final sheet = find.byType(SignInAgainSheet);
  final password = find.byType(TextField).last;
  final signIn = find.widgetWithText(FilledButton, 'Sign in');

  Future<void> pumpApp(
    WidgetTester tester, {
    AuthType before = AuthType.uiLogin,
    String username = 'reader',
    bool sync = true,
    Size size = const Size(390, 844),
    double text = 1,
    double keyboard = 0,
    Locale locale = const Locale('en'),
  }) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      DBKeys.authType.name: before.index,
      DBKeys.authUsername.name: username,
      DBKeys.serverUrl.name: 'http://192.168.1.5',
    });
    final preferences = await SharedPreferences.getInstance();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    coordinator = _Coordinator();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        serverModeProvider.overrideWith(() => _Mode(on: sync)),
        authCoordinatorProvider.overrideWith(() => coordinator),
        authModeReconcilerProvider.overrideWith(_Reconciler.new),
        pendingTrackerOAuthStoreProvider.overrideWithValue(
          pending.createPendingTrackerOAuthStore(),
        ),
        settledAccountAccessProvider.overrideWithValue(
          AccountAccess(capability: AccountCapability.unsupported),
        ),
        accountProbeHttpClientProvider.overrideWithValue(
          () => MockClient((_) async => http.Response('', 404)),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: locale,
          navigatorKey: rootNavigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => SignInAgainHost(child: child!),
          home: const Scaffold(body: Text('Library')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> expire(WidgetTester tester) async {
    container.read(needsReauthProvider.notifier).set(true);
    await tester.pumpAndSettle();
  }

  /// Until the server is asked, or its answer is shown: a spinner never settles.
  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  bool enabled(WidgetTester tester) =>
      tester.widget<FilledButton>(signIn).onPressed != null;

  testWidgets('asks only for the password, and closes once signed in', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(sheet, findsNothing);
    await expire(tester);

    expect(sheet, findsOneWidget);
    expect(find.text('Your session on 192.168.1.5 has ended.'), findsOne);
    expect(find.text('reader'), findsOne);
    expect(find.text('Connection settings'), findsNothing);
    expect(enabled(tester), isFalse);
    expect(tester.widget<TextField>(password).focusNode!.hasFocus, isTrue);

    await tester.enterText(password, 'secret');
    await tester.pump();
    expect(enabled(tester), isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await wait(tester);
    expect(coordinator.signIns, [(AuthType.uiLogin, 'reader', 'secret')]);
    expect(find.byType(CircularProgressIndicator), findsOne);

    coordinator.answer.complete();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(container.read(needsReauthProvider), isFalse);
    expect(container.read(signInSheetOpenProvider), isFalse);
  }, variant: iPhone);

  testWidgets('a wrong password stays to be corrected', (tester) async {
    await pumpApp(tester);
    await expire(tester);
    await tester.enterText(password, 'wrong');
    await tester.pump();
    await tester.tap(signIn);
    await wait(tester);
    coordinator.answer.completeError(const BasicCredentialsRejected());
    await tester.pumpAndSettle();

    expect(sheet, findsOneWidget);
    expect(find.text('Login failed. Check username and password.'), findsOne);
    final field = tester.widget<TextField>(password);
    expect(field.controller!.text, 'wrong');
    expect(field.focusNode!.hasFocus, isTrue);
    expect(enabled(tester), isTrue);
  }, variant: iPhone);

  testWidgets('closed, it does not come back by itself', (tester) async {
    await pumpApp(tester);
    await expire(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.text('Library'), findsOne);

    // Later requests are refused as well.
    await expire(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(sheet, findsNothing);
  }, variant: iPhone);

  testWidgets('opens once, however often it is asked for', (tester) async {
    await pumpApp(tester);
    await expire(tester);
    openSignInAgain(rootNavigatorKey.currentContext!);
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
  }, variant: iPhone);

  testWidgets('stays away while sync is off', (tester) async {
    await pumpApp(tester, sync: false);
    await expire(tester);
    expect(sheet, findsNothing);
  }, variant: iPhone);

  testWidgets('shows at once how to sign in when the server changed it', (
    tester,
  ) async {
    await pumpApp(tester, before: AuthType.basic);
    await expire(tester);
    expect(find.text('Sign-in method'), findsOne);
    expect(find.text('Connection settings'), findsOne);
  }, variant: iPhone);

  testWidgets('says why when it is about a changed password', (tester) async {
    await pumpApp(tester);
    await container
        .read(accountNoticeProvider.notifier)
        .set(AccountNoticeKind.passwordSignInRequired);
    await expire(tester);
    final l10n = AppLocalizations.of(tester.element(sheet))!;
    expect(find.text(l10n.accountPasswordSignInRequired), findsOne);
  }, variant: iPhone);

  testWidgets(
    'everything can be reached with little room',
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
    (tester) async {
      for (final (size, keyboard, text, locale) in const [
        // iPhone SE, one held sideways, very large text, iPad.
        (Size(320, 568), 253.0, 1.0, Locale('de')),
        (Size(667, 375), 200.0, 1.0, Locale('id')),
        (Size(390, 844), 336.0, 3.1, Locale('ru')),
        (Size(820, 1180), 400.0, 1.0, Locale('ar')),
      ]) {
        await pumpApp(
          tester,
          size: size,
          keyboard: keyboard,
          text: text,
          locale: locale,
        );
        await expire(tester);
        expect(tester.takeException(), isNull, reason: '$size $locale');
        final button = find.byType(FilledButton);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(button).bottom,
          lessThanOrEqualTo(size.height - keyboard),
          reason: '$size $locale',
        );
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size $locale');
        Navigator.of(tester.element(sheet)).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
