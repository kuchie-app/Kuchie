import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/utils/network/timeout_http_client.dart';

http.Request _graphqlRequest(String query) =>
    http.Request('POST', Uri.parse('http://x/api/graphql'))
      ..body = jsonEncode({'query': query, 'variables': <String, dynamic>{}});

class _TrackingClient extends http.BaseClient {
  _TrackingClient(this.respond);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  respond;
  int closes = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      respond(request);

  @override
  void close() => closes++;
}

/// Emits its chunks and done normally; cancelling never completes.
class _StickyCancelStream extends Stream<List<int>> {
  _StickyCancelStream(this.chunks);

  final List<List<int>> chunks;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _StickyCancelSubscription(
    Stream.fromIterable(chunks).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    ),
  );
}

class _StickyCancelSubscription implements StreamSubscription<List<int>> {
  _StickyCancelSubscription(this._inner);

  final StreamSubscription<List<int>> _inner;

  @override
  Future<void> cancel() => Completer<void>().future;

  @override
  void onData(void Function(List<int> data)? handleData) =>
      _inner.onData(handleData);

  @override
  void onError(Function? handleError) => _inner.onError(handleError);

  @override
  void onDone(void Function()? handleDone) => _inner.onDone(handleDone);

  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);

  @override
  void resume() => _inner.resume();

  @override
  bool get isPaused => _inner.isPaused;

  @override
  Future<E> asFuture<E>([E? futureValue]) => _inner.asFuture(futureValue);
}

void main() {
  test('after Kuchie slept, requests go out on a new connection', () async {
    final opened = <_TrackingClient>[];
    final client = TimeoutHttpClient(
      const Duration(seconds: 5),
      open: () {
        final inner = _TrackingClient(
          (request) async => http.StreamedResponse(Stream.value(<int>[]), 200),
        );
        opened.add(inner);
        return inner;
      },
    );
    Future<void> ask() async =>
        (await client.send(_graphqlRequest('{ a }'))).stream.drain<void>();
    await ask();
    await ask();
    expect(opened, hasLength(1));
    TimeoutHttpClient.appWoke();
    await ask();
    await ask();
    expect(opened, hasLength(2));
    // A request may still be running on the old one.
    expect(opened.first.closes, 0);
  });

  test('a download that stops halfway fails instead of hanging', () async {
    final body = StreamController<List<int>>();
    addTearDown(body.close);
    final client = TimeoutHttpClient(
      const Duration(seconds: 5),
      stallTimeout: const Duration(milliseconds: 300),
      inner: _TrackingClient(
        (request) async => http.StreamedResponse(body.stream, 200),
      ),
    );
    final download = http.Response.fromStream(
      await client.send(http.Request('GET', Uri.parse('http://x/cover'))),
    );
    // Slow, but still sending.
    for (var i = 0; i < 4; i++) {
      body.add([i]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await expectLater(download, throwsA(isA<TimeoutException>()));
  });

  group('TimeoutHttpClient close', () {
    test('an idle client releases its connection at once', () async {
      final inner = _TrackingClient(
        (request) async => http.StreamedResponse(Stream.value(<int>[]), 200),
      );
      final client = TimeoutHttpClient(
        const Duration(seconds: 5),
        inner: inner,
      );
      await (await client.send(_graphqlRequest('{ a }'))).stream.drain<void>();
      expect(inner.closes, 0);
      client.close();
      expect(inner.closes, 1);
    });

    test(
      'a response body still being read keeps the connection open',
      () async {
        final body = StreamController<List<int>>();
        final inner = _TrackingClient(
          (request) async =>
              http.StreamedResponse(body.stream, 200, request: request),
        );
        final client = TimeoutHttpClient(
          const Duration(seconds: 5),
          inner: inner,
        );

        final response = await client.send(_graphqlRequest('{ a }'));
        client.close();
        expect(inner.closes, 0, reason: 'the caller has not read the body yet');

        final read = http.Response.fromStream(response);
        body.add(utf8.encode('{"data":{}}'));
        await body.close();
        expect((await read).body, '{"data":{}}');
        expect(inner.closes, 1);
      },
    );

    test('a finished body completes even if its source never acknowledges '
        'a cancel', () async {
      // flutter_test's mock HttpClient delivers done, but cancelling its
      // subscription returns a future that never completes.
      final inner = _TrackingClient(
        (request) async => http.StreamedResponse(
          _StickyCancelStream([utf8.encode('ok')]),
          200,
          request: request,
        ),
      );
      final client = TimeoutHttpClient(
        const Duration(seconds: 5),
        inner: inner,
      );
      final response = await client.send(_graphqlRequest('{ a }'));
      final read = http.Response.fromStream(response);
      expect((await read.timeout(const Duration(seconds: 1))).body, 'ok');
    });

    test('a cancelled body releases the connection', () async {
      final inner = _TrackingClient(
        (request) async => http.StreamedResponse(
          StreamController<List<int>>().stream,
          200,
          request: request,
        ),
      );
      final client = TimeoutHttpClient(
        const Duration(seconds: 5),
        inner: inner,
      );
      final response = await client.send(_graphqlRequest('{ a }'));
      client.close();
      await response.stream.listen((_) {}).cancel();
      expect(inner.closes, 1);
    });

    test('a retry in progress finishes before the connection closes', () async {
      var attempts = 0;
      final inner = _TrackingClient((request) async {
        attempts++;
        if (attempts == 1) throw http.ClientException('reset');
        return http.StreamedResponse(Stream.value(<int>[]), 200);
      });
      final client = TimeoutHttpClient(
        const Duration(seconds: 5),
        retries: 1,
        retryDelay: Duration.zero,
        inner: inner,
      );
      final pending = client.send(_graphqlRequest('{ a }'));
      client.close();
      final response = await pending;
      expect(attempts, 2);
      expect(inner.closes, 0);
      await response.stream.drain<void>();
      expect(inner.closes, 1);
    });

    test('a request after close is served, then released', () async {
      final inner = _TrackingClient(
        (request) async => http.StreamedResponse(Stream.value(<int>[]), 200),
      );
      final client = TimeoutHttpClient(
        const Duration(seconds: 5),
        inner: inner,
      );
      await (await client.send(_graphqlRequest('{ a }'))).stream.drain<void>();
      client.close();
      expect(inner.closes, 1);
      final response = await client.send(_graphqlRequest('{ a }'));
      expect(response.statusCode, 200);
      expect(inner.closes, 1);
      await response.stream.drain<void>();
      expect(inner.closes, 2);
    });
  });

  group('TimeoutHttpClient', () {
    test('multipart uploads send, but a multipart timeout and a mutation '
        'timeout are not retried', () async {
      // A multipart upload goes through untouched.
      var multipartSends = 0;
      final ok = TimeoutHttpClient(
        const Duration(seconds: 5),
        retries: 2,
        inner: MockClient.streaming((request, bodyStream) async {
          multipartSends++;
          await bodyStream.drain<void>();
          return http.StreamedResponse(
            Stream.value(<int>[]),
            200,
            request: request,
          );
        }),
      );
      final upload = http.MultipartRequest('POST', Uri.parse('http://x/api'))
        ..files.add(http.MultipartFile.fromString('backup', 'data'));
      expect((await ok.send(upload)).statusCode, 200);
      expect(multipartSends, 1);

      // A multipart timeout never retries (single-use stream).
      var multipartAttempts = 0;
      final timeout = MockClient.streaming((request, bodyStream) async {
        multipartAttempts++;
        await bodyStream.drain<void>();
        throw TimeoutException('slow');
      });
      final multipartClient = TimeoutHttpClient(
        const Duration(seconds: 5),
        retries: 2,
        retryDelay: Duration.zero,
        inner: timeout,
      );
      final multipart = http.MultipartRequest('POST', Uri.parse('http://x/api'))
        ..fields['k'] = 'v';
      await expectLater(
        multipartClient.send(multipart),
        throwsA(isA<TimeoutException>()),
      );
      expect(multipartAttempts, 1);

      // A GraphQL mutation is not idempotent, so it never retries.
      var mutationAttempts = 0;
      final mutationClient = TimeoutHttpClient(
        const Duration(seconds: 5),
        retries: 2,
        retryDelay: Duration.zero,
        inner: MockClient.streaming((request, bodyStream) async {
          mutationAttempts++;
          await bodyStream.drain<void>();
          throw TimeoutException('slow');
        }),
      );
      await expectLater(
        mutationClient.send(_graphqlRequest('mutation UpdateChapter { id }')),
        throwsA(isA<TimeoutException>()),
      );
      expect(
        mutationAttempts,
        1,
        reason:
            'a mutation may already have been applied server-side; '
            'retrying risks silently doubling its effect',
      );
    });

    test('Basic uploads prime fresh cookies and remain compatible with stable', () async {
      var generation = 0;
      var sends = 0;
      final client = TimeoutHttpClient(
        const Duration(seconds: 5),
        inner: MockClient.streaming((request, body) async {
          sends++;
          final payload = utf8.decode(await body.toBytes());
          expect(request.headers['Authorization'], 'Basic dTpw');
          expect(request.headers['X-Proxy-Key'], 'proxy');
          if (request.headers['content-type'] == 'application/json') {
            generation++;
            expect(jsonDecode(payload)['query'],
                'query { downloadStatus { __typename } }');
            expect(request.headers['Cookie'], isNull);
            return http.StreamedResponse(const Stream.empty(), 200, headers: {
              if (generation < 3)
                'set-cookie': 'JSESSIONID=session$generation; Path=/; '
                    'Expires=Wed, 01 Jan 2030 00:00:00 GMT; HttpOnly, '
                    'suwayomi-basic-csrf=token$generation; Path=/; HttpOnly',
            });
          }
          expect(request.headers['Cookie'], generation < 3
              ? 'JSESSIONID=session$generation; suwayomi-basic-csrf=token$generation'
              : isNull);
          expect(payload, contains('file-data'));
          return http.StreamedResponse(const Stream.empty(), 200);
        }),
      );
      for (var upload = 0; upload < 3; upload++) {
        final request = http.MultipartRequest(
          'POST', Uri.parse('http://x/base/api/graphql'),
        )
          ..headers.addAll({
            'Authorization': 'Basic dTpw',
            'X-Proxy-Key': 'proxy',
          })
          ..files.add(http.MultipartFile.fromString('file', 'file-data'));
        expect((await client.send(request)).statusCode, 200);
      }
      expect(sends, 6);
      expect(generation, 3);
    });

    test('a session switch cancels pending retries', () async {
      // A late failure from an old session cannot resolve a new endpoint.
      var current = true;
      var sends = 0;
      var resolutions = 0;
      final started = Completer<void>();
      final failure = Completer<http.StreamedResponse>();
      final lateClient = TimeoutHttpClient(
        const Duration(seconds: 5),
        isCurrentSession: () => current,
        inner: MockClient.streaming((request, body) {
          sends++;
          started.complete();
          return failure.future;
        }),
        onConnectionFailure: (_) async {
          resolutions++;
          return Uri.parse('http://new/api/graphql');
        },
      );
      final late = expectLater(
        lateClient.send(_graphqlRequest('{ library { id } }')),
        throwsStateError,
      );
      await started.future;
      current = false;
      failure.completeError(http.ClientException('old connection failed'));
      await late;
      expect(sends, 1);
      expect(resolutions, 0);

      // A switch during endpoint resolution cancels the retry.
      var resolvingCurrent = true;
      var resolvingSends = 0;
      final resolving = Completer<void>();
      final endpoint = Completer<Uri?>();
      final resolvingClient = TimeoutHttpClient(
        const Duration(seconds: 5),
        isCurrentSession: () => resolvingCurrent,
        inner: MockClient.streaming((request, body) async {
          resolvingSends++;
          if (resolvingSends == 1) throw http.ClientException('offline');
          return http.StreamedResponse(const Stream.empty(), 200);
        }),
        onConnectionFailure: (_) {
          resolving.complete();
          return endpoint.future;
        },
      );
      final resolvingPending = expectLater(
        resolvingClient.send(_graphqlRequest('{ library { id } }')),
        throwsStateError,
      );
      await resolving.future;
      resolvingCurrent = false;
      endpoint.complete(Uri.parse('http://new/api/graphql'));
      await resolvingPending;
      expect(resolvingSends, 1);

      // A switch during the retry delay prevents another send.
      fakeAsync((clock) {
        var delayCurrent = true;
        var delaySends = 0;
        Object? error;
        final delayClient = TimeoutHttpClient(
          const Duration(seconds: 5),
          retries: 1,
          retryDelay: const Duration(seconds: 1),
          isCurrentSession: () => delayCurrent,
          inner: MockClient.streaming((request, body) async {
            delaySends++;
            if (delaySends == 1) throw TimeoutException('slow');
            return http.StreamedResponse(const Stream.empty(), 200);
          }),
        );
        delayClient
            .send(_graphqlRequest('{ library { id } }'))
            .then<void>(
              (_) {},
              onError: (Object failure) {
                error = failure;
              },
            );
        clock.flushMicrotasks();
        expect(delaySends, 1);
        delayCurrent = false;
        clock.elapse(const Duration(seconds: 1));
        expect(delaySends, 1);
        expect(error, isStateError);
      });
    });
  });
}
