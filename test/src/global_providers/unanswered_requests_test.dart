import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/offline/data/server_reachability.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only the Library used to notice that the server was gone: every other page
/// stayed on it, failing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Its client answers every request by itself.
  setUp(() => HttpOverrides.global = null);

  /// How many requests count as unanswered after one to [port].
  Future<int> asks(int port) async {
    SharedPreferences.setMockInitialValues({
      DBKeys.serverUrl.name: 'http://127.0.0.1:$port',
      DBKeys.serverPortToggle.name: false,
      DBKeys.autoRefreshOnTimeout.name: false,
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final result = await container
        .read(graphQlClientProvider)
        .query(QueryOptions(document: gql('query Q { aboutServer { name } }')));
    expect(result.hasException, isTrue);
    await pumpEventQueue();
    return container.read(unansweredRequestsProvider);
  }

  Future<HttpServer> server(void Function(HttpRequest request) answer) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen(answer);
    return server;
  }

  test('a dead server leaves the request unanswered', () async {
    final gone = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = gone.port;
    await gone.close(force: true);
    expect(await asks(port), 1);
  });

  test('so does one that hangs up', () async {
    final hangsUp = await server((request) async {
      (await request.response.detachSocket(writeHeaders: false)).destroy();
    });
    expect(await asks(hangsUp.port), 1);
  });

  test('an error it answers with does not', () async {
    for (final (status, body) in [
      (200, '{"errors":[{"message":"no"}]}'),
      (500, '{"errors":[{"message":"no"}]}'),
      (500, '<html>'),
    ]) {
      final answers = await server((request) async {
        request.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(body);
        await request.response.close();
      });
      expect(await asks(answers.port), 0, reason: '$status $body');
    }
  });
}
