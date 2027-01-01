import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/data/graphql/__generated__/account.graphql.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/auth/data/auth_recovery_target.dart';
import 'package:kuchie/src/features/auth/data/auth_state.dart';
import 'package:kuchie/src/features/onboarding/data/onboarding_complete.dart';
import 'package:kuchie/src/features/settings/data/server_connection/basic_auth_credentials.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/utils/network/graphql_errors.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('masked NONE recovery preserves the current credentials', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      DBKeys.authType.name: AuthType.uiLogin.index,
      DBKeys.onboardingComplete.name: true,
    });
    final client = GraphQLClient(
      cache: GraphQLCache(),
      link: HttpLink(
        'http://localhost/graphql',
        httpClient: MockClient(
          (_) async => http.Response(
            '{"data":{"__typename":"Query","settings":{"__typename":"SettingsType","authMode":"NONE","jwtAudience":"server"}}}',
            200,
          ),
        ),
        httpResponseDecoder: kuchieHttpResponseDecoder,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        unauthenticatedGraphQlClientProvider.overrideWithValue(client),
        settledAccountAccessProvider.overrideWithValue(
          AccountAccess(
            capability: AccountCapability.supported,
            user: Fragment$AccountDto(
              id: 2,
              username: 'reader',
              roles: const [],
              permissions: const [],
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authCredentialsStoreProvider.future);
    await container.read(credentialsProvider.future);
    final store = container.read(authCredentialsStoreProvider.notifier);
    await store.saveUiLoginTokens(accessToken: 'old', refreshToken: 'refresh');
    store.activateSession();
    final epoch = store.sessionEpoch;
    await container.read(authModeReconcilerProvider).reconcile();
    expect(container.read(authRecoveryTargetProvider), isNull);
    await container
        .read(authModeReconcilerProvider)
        .reconcile(authFailure: true);
    expect(container.read(authRecoveryTargetProvider), AuthType.uiLogin);
    expect(container.read(needsReauthProvider), isTrue);
    expect(container.read(authTypeKeyProvider), AuthType.uiLogin);
    expect(store.uiLoginTokens()?.accessToken, 'old');
    expect(store.sessionEpoch, epoch);
    container.read(authRecoveryTargetProvider.notifier).set(AuthType.uiLogin);
    await container
        .read(authModeReconcilerProvider)
        .reconcile(authFailure: true);
    expect(container.read(authRecoveryTargetProvider), AuthType.uiLogin);
  });

  test('auth failure before setup finishes stays silent', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      DBKeys.authType.name: AuthType.uiLogin.index,
    });
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(onboardingCompleteProvider), isFalse);
    await container
        .read(authModeReconcilerProvider)
        .reconcile(authFailure: true);
    expect(container.read(needsReauthProvider), isFalse);
    expect(container.read(authRecoveryTargetProvider), isNull);
  });

  group('an open server connected after one with a login', () {
    late int asked;

    /// Kuchie still waits for the last server's sign-in. [answer] is what this
    /// server says to someone who isn't signed in.
    Future<ProviderContainer> connect(String answer) async {
      asked = 0;
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({
        DBKeys.authType.name: AuthType.uiLogin.index,
        DBKeys.onboardingComplete.name: true,
      });
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
          unauthenticatedGraphQlClientProvider.overrideWithValue(
            GraphQLClient(
              cache: GraphQLCache(),
              link: HttpLink(
                'http://localhost/graphql',
                httpClient: MockClient((_) async {
                  asked++;
                  return http.Response(answer, 200);
                }),
                httpResponseDecoder: kuchieHttpResponseDecoder,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authCredentialsStoreProvider.future);
      await container.read(credentialsProvider.future);
      return container;
    }

    const open =
        '{"data":{"__typename":"Query","settings":{"__typename":"SettingsType",'
        '"authMode":"NONE","jwtAudience":"server"}}}';

    bool mayUninstall(ProviderContainer container) => container
        .read(settledAccountAccessProvider)
        .allows(Enum$UserPermission.UNINSTALL_EXTENSIONS);

    test('no longer waits for that sign-in', () async {
      final container = await connect(open);
      expect(mayUninstall(container), isFalse, reason: 'rights are unknown');
      await container.read(authModeReconcilerProvider).answered();
      expect(container.read(authTypeKeyProvider), AuthType.none);
      expect(container.read(needsReauthProvider), isFalse);
      expect(mayUninstall(container), isTrue);
      // Settled: nothing more to ask.
      await container.read(authModeReconcilerProvider).answered();
      expect(asked, 1);
    });

    test('goes on waiting where the server does ask for one', () async {
      final container = await connect(
        '{"data":null,"errors":[{"message":"Unauthorized"}]}',
      );
      await container.read(authModeReconcilerProvider).answered();
      expect(asked, 1);
      expect(container.read(authTypeKeyProvider), AuthType.uiLogin);
    });

    test('a sign-in that is there is kept, unasked', () async {
      final container = await connect(open);
      final store = container.read(authCredentialsStoreProvider.notifier);
      await store.saveUiLoginTokens(
        accessToken: 'access',
        refreshToken: 'refresh',
      );
      await container.read(authModeReconcilerProvider).answered();
      expect(asked, 0);
      expect(container.read(authTypeKeyProvider), AuthType.uiLogin);
      expect(store.uiLoginTokens()?.accessToken, 'access');
    });
  });
}
