import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/auth/data/pending_tracker_oauth_store.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_oauth.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/features/tracking/presentation/settings/widgets/login_to_tracker.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repository extends TrackerRepository {
  _Repository()
    : super(
        GraphQLClient(
          cache: GraphQLCache(),
          link: Link.function((_, [forward]) => const Stream.empty()),
        ),
      );
  final callbacks = <String>[];
  @override
  Future<void> loginOAuth({
    required int trackerId,
    required String callbackUrl,
  }) async => callbacks.add(callbackUrl);
}

class _Pending implements PendingTrackerOAuthStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<bool> replace(String payload) async {
    value = payload;
    return true;
  }

  @override
  Future<bool> clearIfNonce(String nonce) async {
    value = null;
    return true;
  }

  @override
  Future<bool> claim(String expectedPayload) async {
    if (value != expectedPayload) return false;
    value = null;
    return true;
  }

  @override
  Future<bool> cancel() async {
    value = null;
    return true;
  }
}

const _channel = MethodChannel('kuchie/web_sign_in');

final _tracker = Fragment$TrackerDto(
  id: 1,
  name: 'AniList',
  icon: 'https://example.com/anilist.png',
  authUrl: 'https://tracker.test/authorize?client_id=public',
  isLoggedIn: false,
  isTokenExpired: false,
  supportsTrackDeletion: false,
  supportsPrivateTracking: false,
  supportsReadingDates: false,
  scores: const [],
  statuses: const [],
);

void main() {
  late _Repository repository;
  late List<String> opened;

  setUp(() {
    repository = _Repository();
    opened = [];
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  /// The sign-in sheet: [finish] gives where the site sends back to.
  void sheet(Uri? Function(Uri opened) finish) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          final url = Uri.parse((call.arguments as Map)['url'] as String);
          opened.add(url.toString());
          return finish(url)?.toString();
        });
  }

  Uri callback(Uri url) => Uri(
    scheme: 'kuchie',
    host: 'tracker-oauth',
    queryParameters: {
      'access_token': 'example-token',
      'state': url.queryParameters['state'],
    },
  );

  Future<void> signIn(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pending = _Pending();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          trackerRepositoryProvider.overrideWithValue(repository),
          trackerOAuthProvider.overrideWithValue(
            TrackerOAuth(
              pending: pending,
              captureSession: () =>
                  () => true,
              readOrigin: (_) async => 'origin-A',
              loginOAuth: (trackerId, callback) => repository.loginOAuth(
                trackerId: trackerId,
                callbackUrl: callback,
              ),
              onSuccess: () {},
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => loginToTracker(ref, _tracker),
              child: const Text('Login'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();
  }

  testWidgets('Server sign-in finishes in the in-app sign-in sheet', (
    tester,
  ) async {
    sheet(callback);
    await signIn(tester);

    expect(opened, hasLength(1));
    expect(opened.single, startsWith('https://tracker.test/authorize'));
    final state =
        jsonDecode(Uri.parse(opened.single).queryParameters['state']!)
            as Map<String, dynamic>;
    expect(state['redirectUrl'], nativeTrackerOAuthRedirect);
    expect(repository.callbacks, [
      callback(Uri.parse(opened.single)).toString(),
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('closing the sheet signs nobody in', (tester) async {
    sheet((_) => null);
    await signIn(tester);

    expect(opened, hasLength(1));
    expect(repository.callbacks, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a forged address from the sheet is refused', (tester) async {
    sheet(
      (_) => Uri(
        scheme: 'kuchie',
        host: 'tracker-oauth',
        queryParameters: {
          'access_token': 'attacker-token',
          'state': jsonEncode({
            'trackerId': 1,
            'redirectUrl': nativeTrackerOAuthRedirect,
          }),
        },
      ),
    );
    await signIn(tester);

    expect(repository.callbacks, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
