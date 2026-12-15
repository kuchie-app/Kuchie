import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:http/http.dart' as http;
import 'package:kuchie/src/features/auth/data/auth_coordinator.dart';
import 'package:kuchie/src/utils/network/graphql_errors.dart';

void main() {
  test('authentication status excludes permission and server errors', () {
    for (final status in [401, 403, 500, 503]) {
      final error = OperationException(
        linkException: HttpLinkServerException(
          response: http.Response('{"errors":[]}', status),
          parsedResponse: const Response(response: {}, errors: []),
        ),
      );
      expect(isAuthenticationRequired(error), status == 401);
      final decoded = OperationException(
        linkException: HttpLinkParserException(
          originalException: ServerNotJsonException(status, '<html>'),
          originalStackTrace: StackTrace.empty,
          response: http.Response('<html>', status),
        ),
      );
      expect(isAuthenticationRequired(decoded), status == 401);
    }
    expect(
      isAuthenticationRequired(
        OperationException(
          graphqlErrors: const [GraphQLError(message: 'Forbidden')],
        ),
      ),
      isFalse,
    );
  });

  group('isConnectionError', () {
    // A reverse proxy answering for a dead upstream is a connection loss.
    // gql_http_link wraps httpResponseDecoder throws in HttpLinkParserException
    // (a SIBLING of ServerException) — pin the real chain.
    test('gateway statuses through the real parser chain fall back', () {
      for (final status in [502, 503, 504, 521, 524]) {
        final e = OperationException(
          linkException: HttpLinkParserException(
            originalException: ServerNotJsonException(status, "<html>"),
            originalStackTrace: StackTrace.empty,
            response: http.Response('<html>', status),
          ),
        );
        expect(isConnectionError(e), isTrue, reason: 'HTTP $status');
      }
      // A gateway status with a JSON body still counts as unreachable.
      expect(
        isConnectionError(
          OperationException(
            linkException: HttpLinkServerException(
              response: http.Response('{"errors":[]}', 502),
              parsedResponse: const Response(response: {}, errors: []),
            ),
          ),
        ),
        isTrue,
      );
    });

    test(
      'an expired token whose refresh hit a gateway 502 is a connection error',
      () {
        final refresh = OperationException(
          linkException: ResponseFormatException(
            originalException: ServerNotJsonException(502, '<html>'),
          ),
        );
        expect(
          isConnectionError(
            OperationException(
              linkException: AccessTokenUnavailable(
                RefreshTransientFailure(refresh),
              ),
            ),
          ),
          isTrue,
        );
        final jsonProxy = OperationException(
          linkException: HttpLinkServerException(
            response: http.Response('{"errors":[]}', 502),
            parsedResponse: const Response(response: {}, errors: []),
          ),
        );
        expect(
          isConnectionError(
            OperationException(
              linkException: AccessTokenUnavailable(
                RefreshTransientFailure(jsonProxy),
              ),
            ),
          ),
          isTrue,
        );
      },
    );
  });

  group('kuchieHttpResponseDecoder', () {
    String library(int count) => jsonEncode({
      'data': {
        'mangas': {
          'nodes': [
            for (var i = 0; i < count; i++) {'id': i, 'title': 'Series $i'},
          ],
        },
      },
    });

    test('a small and a big body decode the same way', () async {
      final small = library(3);
      final big = library(4000);
      expect(small.length, lessThan(kOffMainDecodeBytes));
      expect(big.length, greaterThan(kOffMainDecodeBytes));
      for (final body in [small, big]) {
        final decoded = await kuchieHttpResponseDecoder(
          http.Response(body, 200),
        );
        expect(decoded, jsonDecode(body));
      }
    });

    test('a big non-JSON body still says which HTTP status came', () async {
      final page = '<html>${'x' * kOffMainDecodeBytes}</html>';
      await expectLater(
        () async => kuchieHttpResponseDecoder(http.Response(page, 502)),
        throwsA(
          isA<ServerNotJsonException>().having(
            (e) => e.statusCode,
            'statusCode',
            502,
          ),
        ),
      );
    });
  });
}
