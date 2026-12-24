import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_mihon_runtime.dart';

final _endpoint = Uri.parse('http://127.0.0.1:34879');
const _capabilities = '{"extensionInfo":true,"extensionHandles":true}';
const _source = MihonRuntimeSource(
  id: '9223372036854775807',
  name: 'Example',
  language: 'en',
);
const _manga = MihonRuntimeManga(
  locator: '/work|mangayomi-memo|eyJrIjoxfQ',
  title: 'Example comic',
);
const _chapter = MihonRuntimeChapter(
  locator: '|mangayomi-memo|eyJjIjoxfQ',
  title: 'Chapter 1',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'loads an APK on the first cache miss and keeps its opaque source identifier',
    () async {
      final apk = Uint8List.fromList([1, 3, 7, 9]);
      var inspected = false;
      String? key;
      final client = MockClient((request) async {
        if (request.url.path == '/capabilities') {
          expect(request.method, 'GET');
          return http.Response(_capabilities, 200);
        }
        expect(request.url.path, '/dalvik');
        expect(request.method, 'POST');
        expect(request.followRedirects, false);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['method'] == 'extensionInfo') {
          if (body['extensionId'] case final String id) {
            key = id;
            expect(key, matches(r'^[0-9a-f]{64}$'));
            return http.Response(
              '{"error":"Extension not loaded","code":409}',
              409,
            );
          }
          expect(body['data'], base64Encode(apk));
          inspected = true;
          return http.Response(
            jsonEncode({
              'packageName': 'example.manga',
              'itemType': 'manga',
              'sources': [
                {
                  'id': _source.id,
                  'name': _source.name,
                  'lang': _source.language,
                  'baseUrl': 'https://manga.example.com',
                },
              ],
            }),
            200,
          );
        }
        expect(inspected, true);
        expect(body['extensionId'], key);
        expect(body.containsKey('data'), false);
        expect(body['sourceId'], _source.id);
        expect(body['method'], 'getSearchManga');
        expect(body['search'], 'example');
        expect(body['page'], 2);
        return http.Response(
          jsonEncode({
            'hasNextPage': true,
            'mangas': [
              {'url': _manga.locator, 'title': _manga.title},
            ],
          }),
          200,
        );
      });
      final runtime = MihonRuntimeClient(
        client: client,
        resolveEndpoint: () async => _endpoint,
      );
      final sources = await runtime.inspect(apk, packageName: 'example.manga');
      expect(sources.single.id, _source.id);
      expect(sources.single.homepage.toString(), 'https://manga.example.com');
      final search = await runtime.browse(
        apk,
        sources.single,
        query: 'example',
        latest: false,
        page: 2,
      );
      expect(search.hasMore, true);
      expect(search.items.single.locator, _manga.locator);
      expect(search.items.single.stableLocator, '/work');
    },
  );

  test(
    'passes memo-only locators unchanged and keeps only safe page headers',
    () async {
      final client = MockClient((request) async {
        if (request.url.path == '/capabilities') {
          return http.Response(_capabilities, 200);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['method'] == 'getDetailsManga') {
          expect(body['mangaData']['url'], _manga.locator);
          return http.Response(
            jsonEncode({
              'url': _manga.locator,
              'title': _manga.title,
              'thumbnail_url': '$_endpoint/image/poster',
              'author': 'Example author',
              'artist': 'Example artist',
              'genre': 'Action, Manhwa',
              'status': 6,
            }),
            200,
          );
        }
        if (body['method'] == 'getChapterList') {
          expect(body['mangaData']['url'], _manga.locator);
          return http.Response(
            jsonEncode([
              {
                'url': _chapter.locator,
                'name': _chapter.title,
                'chapter_number': 1.5,
                'date_upload': 1794581045000,
              },
            ]),
            200,
          );
        }
        expect(body['method'], 'getPageList');
        expect(body['chapterData']['url'], _chapter.locator);
        return http.Response(
          jsonEncode([
            {
              'imageUrl': 'https://media.example.com/page.jpg',
              'headers': {
                'Referer': 'https://manga.example.com/',
                'Host': 'different.example.com',
                'X-Kuchie-Runtime-Token': 'attempted-bridge-header',
                'X-Injected': 'value\r\nBad: value',
              },
            },
            {
              'imageUrl': '$_endpoint/image/next-page',
              'headers': {'Referer': 'https://manga.example.com/'},
            },
          ]),
          200,
        );
      });
      final runtime = MihonRuntimeClient(
        client: client,
        resolveEndpoint: () async => _endpoint,
      );
      final apk = Uint8List.fromList([1, 3, 7, 9]);
      final manga = await runtime.details(apk, _source, _manga);
      expect(manga.cover.toString(), '$_endpoint/image/poster');
      expect(manga.author, 'Example author');
      expect(manga.artist, 'Example artist');
      expect(manga.genres, ['Action', 'Manhwa']);
      expect(manga.status, 6);
      final chapters = await runtime.chapters(apk, _source, manga);
      expect(chapters.single.stableLocator, _chapter.locator);
      expect(chapters.single.number, 1.5);
      expect(chapters.single.uploadDate?.millisecondsSinceEpoch, 1794581045000);
      final pages = await runtime.pages(apk, _source, chapters.single);
      expect(pages.first.url.toString(), 'https://media.example.com/page.jpg');
      expect(pages.first.headers, {'Referer': 'https://manga.example.com/'});
      expect(pages.last.url.toString(), '$_endpoint/image/next-page');
      expect(pages.last.headers, isEmpty);
    },
  );

  test(
    'asks the extension for a chapter\'s own page, web links only',
    () async {
      var answer = '"  https://manga.example.com/work/chapter-1  "';
      final client = MockClient((request) async {
        if (request.url.path == '/capabilities') {
          return http.Response(_capabilities, 200);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['method'], 'getChapterUrl');
        expect(body['chapterData']['url'], _chapter.locator);
        expect(body['chapterData']['name'], _chapter.title);
        return http.Response(answer, 200);
      });
      final runtime = MihonRuntimeClient(
        client: client,
        resolveEndpoint: () async => _endpoint,
      );
      final apk = Uint8List.fromList([1, 3, 7, 9]);
      final page = await runtime.chapterPage(apk, _source, _chapter);
      expect(page.toString(), 'https://manga.example.com/work/chapter-1');

      answer = '"javascript:alert(1)"';
      expect(await runtime.chapterPage(apk, _source, _chapter), isNull);
      answer = '""';
      expect(await runtime.chapterPage(apk, _source, _chapter), isNull);
    },
  );

  test(
    'rejects runtime endpoints off loopback before sending APK data',
    () async {
      final client = MockClient((request) async {
        fail('No request expected: ${request.url}');
      });
      final runtime = MihonRuntimeClient(
        client: client,
        resolveEndpoint: () async =>
            Uri.parse('http://server.example.com:34879'),
      );
      await expectLater(
        runtime.inspect(Uint8List.fromList([1]), packageName: 'example.manga'),
        throwsA(isA<MihonRuntimeException>()),
      );
    },
  );

  test('hands an APK to a runtime that takes uploads once, as it is', () async {
    final apk = Uint8List.fromList([80, 75, 3, 4, 200]);
    final calls = <String>[];
    var held = false;
    final client = MockClient((request) async {
      if (request.url.path == '/capabilities') {
        return http.Response(
          jsonEncode({
            ...jsonDecode(_capabilities) as Map<String, Object?>,
            'extensionUpload': true,
          }),
          200,
        );
      }
      if (request.method == 'PUT') {
        calls.add('PUT');
        expect(request.url.path, matches(r'^/extension/[0-9a-f]{64}$'));
        expect(request.bodyBytes, apk);
        held = true;
        return http.Response('', 204);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      calls.add(body['method'] as String);
      expect(body.containsKey('data'), isFalse);
      return held
          ? http.Response('{"mangas":[],"hasNextPage":false}', 200)
          : http.Response('{"error":"Extension not loaded","code":409}', 409);
    });
    final runtime = MihonRuntimeClient(
      client: client,
      resolveEndpoint: () async => _endpoint,
    );
    addTearDown(runtime.close);

    for (var i = 0; i < 2; i++) {
      await runtime.browse(apk, _source, query: '', latest: false, page: 1);
    }
    expect(calls, [
      'getPopularManga',
      'PUT',
      'getPopularManga',
      'getPopularManga',
    ]);
  });

  test("a sync's installs go one by one, behind a source being read", () async {
    final asked = <String>[];
    final browse = Completer<void>();
    final installs = <Completer<void>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/capabilities') {
        return http.Response(_capabilities, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      asked.add(body['method'] as String);
      if (body['method'] == 'getPopularManga') {
        await browse.future;
        return http.Response('{"mangas":[],"hasNextPage":false}', 200);
      }
      installs.add(Completer());
      await installs.last.future;
      return http.Response(
        '{"packageName":"a","itemType":"manga",'
        '"sources":[{"id":"1","name":"A","lang":"en"}]}',
        200,
      );
    });
    final runtime = MihonRuntimeClient(
      client: client,
      resolveEndpoint: () async => _endpoint,
    );
    Future<void> settle() => Future<void>.delayed(Duration.zero);
    final reading = runtime.browse(
      Uint8List.fromList([1]),
      _source,
      query: '',
      latest: false,
      page: 1,
    );
    await settle();
    Future<Object?> install(int apk) => runtime.inspect(
      Uint8List.fromList([apk]),
      packageName: 'a',
      background: true,
    );
    final synced = [install(2), install(3)];
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(asked, ['getPopularManga']);
    browse.complete();
    await reading;
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(asked, ['getPopularManga', 'extensionInfo']);
    installs.first.complete();
    await synced.first;
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(installs, hasLength(2));
    installs.last.complete();
    await synced.last;
  });

  test('passes the native runtime token to the HTTP bridge only', () async {
    const channel = MethodChannel('m_extension_server');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'startServer');
      return {'port': 34879, 'token': 'local-bridge-token'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final client = MockClient((request) async {
      expect(request.url.host, '127.0.0.1');
      expect(request.headers['x-kuchie-runtime-token'], 'local-bridge-token');
      if (request.url.path == '/capabilities') {
        return http.Response(_capabilities, 200);
      }
      return http.Response('{"mangas":[],"hasNextPage":false}', 200);
    });
    final runtime = MihonRuntimeClient(client: client);
    final result = await runtime.browse(
      Uint8List.fromList([1]),
      _source,
      query: '',
      latest: false,
      page: 1,
    );
    expect(result.items, isEmpty);
  });

  test('a big page is parsed in the background and reads the same', () async {
    const channel = MethodChannel('m_extension_server');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {'port': 34879, 'token': 'local-bridge-token'},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var invalid = false;
    final page = jsonEncode({
      'mangas': [
        for (var i = 0; i < 400; i++)
          {'url': '/series/$i', 'title': 'Series $i ${'x' * 80}'},
      ],
      'hasNextPage': true,
    });
    expect(page.length, greaterThan(32 * 1024));
    final client = MockClient((request) async {
      if (request.url.path == '/capabilities') {
        return http.Response(_capabilities, 200);
      }
      return http.Response(invalid ? '[${'x' * 40000}' : page, 200);
    });
    final runtime = MihonRuntimeClient(client: client);
    Future<({List<MihonRuntimeManga> items, bool hasMore})> browse() =>
        runtime.browse(
          Uint8List.fromList([1]),
          _source,
          query: '',
          latest: false,
          page: 1,
        );
    final result = await browse();
    expect(result.items, hasLength(400));
    expect(result.items.last.title, startsWith('Series 399 '));

    invalid = true;
    await expectLater(browse(), throwsA(isA<MihonRuntimeException>()));
  });

  test('accepts empty URLs and blank names the way Mihon does', () async {
    final apk = Uint8List.fromList([4, 2]);
    final pageRequests = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/capabilities') {
        return http.Response(_capabilities, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      return switch (body['method']) {
        'extensionInfo' when body['data'] == null => http.Response(
          '{"error":"Extension not loaded","code":409}',
          409,
        ),
        'extensionInfo' => http.Response(
          jsonEncode({
            'packageName': 'example.webcomic',
            'itemType': 'manga',
            'sources': [
              {'id': _source.id, 'name': _source.name, 'lang': 'en'},
            ],
          }),
          200,
        ),
        // A single-series source lists its comic at the site's front page.
        'getPopularManga' => http.Response(
          jsonEncode({
            'mangas': [
              {'url': '', 'title': 'Patch Friday'},
            ],
            'hasNextPage': false,
          }),
          200,
        ),
        // Details that leave the URL and title empty keep the listed ones.
        'getDetailsManga' => http.Response(
          jsonEncode({'url': '', 'title': ' ', 'description': 'Webcomic'}),
          200,
        ),
        'getChapterList' => http.Response(
          jsonEncode([
            {'url': '', 'name': '', 'chapter_number': 3.0},
            {'url': '/2', 'name': ' ', 'scanlator': 'Group A'},
          ]),
          200,
        ),
        'getPageList' => () {
          pageRequests.add(body['chapterData'] as Map<String, dynamic>);
          return http.Response(
            '[{"index":0,"imageUrl":"https://cdn.example/1.png"}]',
            200,
          );
        }(),
        _ => http.Response('{"error":"unexpected"}', 500),
      };
    });
    final runtime = MihonRuntimeClient(
      client: client,
      resolveEndpoint: () async => _endpoint,
    );
    addTearDown(runtime.close);
    await runtime.inspect(apk, packageName: 'example.webcomic');

    final listed = (await runtime.browse(
      apk,
      _source,
      query: '',
      latest: false,
      page: 1,
    )).items.single;
    expect(listed.locator, '');
    expect(listed.title, 'Patch Friday');

    final details = await runtime.details(apk, _source, listed);
    expect(details.locator, '');
    expect(details.title, 'Patch Friday');
    expect(details.description, 'Webcomic');

    final chapters = await runtime.chapters(apk, _source, details);
    expect(chapters.map((chapter) => chapter.stableLocator), ['', '/2']);
    expect(chapters.map((chapter) => chapter.title), ['Chapter 3', 'Chapter']);

    // Pages get the whole chapter back, as Mihon passes its SChapter: Guya
    // picks a translation group by scanlator.
    await runtime.pages(apk, _source, chapters.last);
    await runtime.pages(apk, _source, chapters.first);
    // The extension's own values come back unchanged, its blank name too.
    expect(pageRequests.first, {
      'url': '/2',
      'name': ' ',
      'scanlator': 'Group A',
    });
    expect(pageRequests.last['url'], '');
    expect(pageRequests.last['chapter_number'], 3.0);
  });

  test(
    'reads and changes source settings, sending them on later calls',
    () async {
      final apk = Uint8List.fromList([5, 6]);
      final requests = <Map<String, dynamic>>[];
      Map<String, Object?> language(int index) => {
        'key': 'lang',
        'listPreference': {
          'title': 'Language',
          'summary': '%s',
          'valueIndex': index,
          'entries': ['English', 'Indonesia'],
          'entryValues': ['en', 'id'],
        },
      };
      final client = MockClient((request) async {
        if (request.url.path == '/capabilities') {
          return http.Response(_capabilities, 200);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        return switch (body['method']) {
          'extensionInfo' when body['data'] == null => http.Response(
            '{"error":"Extension not loaded","code":409}',
            409,
          ),
          'preferencesManga' => http.Response(
            jsonEncode([
              language(0),
              {
                'key': 'nsfw',
                'switchPreferenceCompat': {'title': 'Adult', 'value': false},
              },
              {'key': 'unknown', 'somethingElse': {}},
            ]),
            200,
          ),
          'setPreferenceManga' => http.Response(jsonEncode([language(1)]), 200),
          'getPopularManga' => http.Response(
            '{"mangas":[],"hasNextPage":false}',
            200,
          ),
          _ => http.Response('{"error":"unexpected"}', 500),
        };
      });
      final runtime = MihonRuntimeClient(
        client: client,
        resolveEndpoint: () async => _endpoint,
      );
      addTearDown(runtime.close);

      final settings = await runtime.preferences(apk, _source);
      expect(settings.map((item) => item.key), ['lang', 'nsfw']);
      final lang = settings.first;
      expect(lang.kind, MihonPreferenceKind.list);
      expect(lang.selectedIndex, 0);
      expect(settings.last.checked, isFalse);

      final changed = await runtime.setPreference(
        apk,
        _source.withPreferences(settings),
        lang.withSelectedIndex(1),
      );
      expect(changed.single.selectedIndex, 1);
      final sent = requests.last['preferences'] as List;
      expect(sent.last, {
        'key': '__mangayomi_bridge_context__',
        'changedPreferenceKey': 'lang',
      });
      expect(sent.where((item) => item['key'] == 'lang').single, {
        'key': 'lang',
        'listPreference': containsPair('valueIndex', 1),
      });

      await runtime.browse(
        apk,
        _source.withPreferences(changed),
        query: '',
        latest: false,
        page: 1,
      );
      expect(requests.last['preferences'], [changed.single.toJson()]);
    },
  );

  test('reads a chapter while its series is being checked, but asks one '
      'series for one thing at a time', () async {
    final apk = Uint8List.fromList([4, 2]);
    final listing = Completer<void>();
    final asked = <(String, String?)>[];
    final client = MockClient((request) async {
      if (request.url.path == '/capabilities') {
        return http.Response(_capabilities, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = body['method'] as String;
      asked.add((method, request.headers['Kuchie-Lane']));
      switch (method) {
        case 'getChapterList':
          await listing.future;
          return http.Response('{"error":"The site is down","code":500}', 500);
        case 'getDetailsManga':
          return http.Response('{"url":"/work","title":"Example"}', 200);
        default:
          return http.Response(
            '[{"index":0,"imageUrl":"https://cdn.example/1.png"}]',
            200,
          );
      }
    });
    addTearDown(client.close);
    final runtime = MihonRuntimeClient(
      client: client,
      resolveEndpoint: () async => _endpoint,
    );

    final chapters = expectLater(
      runtime.chapters(apk, _source, _manga),
      throwsA(isA<MihonRuntimeException>()),
    );
    await pumpEventQueue();
    final details = runtime.details(apk, _source, _manga);
    await runtime.pages(apk, _source, _chapter);
    await runtime.details(
      apk,
      _source,
      const MihonRuntimeManga(locator: '/other', title: 'Other'),
    );
    expect(asked, [
      ('getChapterList', null),
      ('getPageList', 'reading'),
      ('getDetailsManga', 'reading'),
    ]);

    // The details of the series being checked follow, even after it failed.
    listing.complete();
    await chapters;
    await details;
    expect(asked, hasLength(4));
  });

  test(
    'sends UTF-8 JSON so non-Latin manga URLs reach the extension intact',
    () async {
      final apk = Uint8List.fromList([7, 7]);
      http.Request? details;
      final client = MockClient((request) async {
        if (request.url.path == '/capabilities') {
          return http.Response(_capabilities, 200);
        }
        final body =
            jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
        if (body['method'] == 'getDetailsManga') details = request;
        return switch (body['method']) {
          'extensionInfo' when body['data'] == null => http.Response(
            '{"error":"Extension not loaded","code":409}',
            409,
          ),
          _ => http.Response.bytes(
            utf8.encode('{"url":"/中字h漫/長途/","title":"長途"}'),
            200,
          ),
        };
      });
      final runtime = MihonRuntimeClient(
        client: client,
        resolveEndpoint: () async => _endpoint,
      );
      addTearDown(runtime.close);
      final manga = await runtime.details(
        apk,
        _source,
        const MihonRuntimeManga(locator: '/中字h漫/長途/', title: '長途'),
      );
      expect(
        details!.headers['content-type'],
        'application/json; charset=utf-8',
      );
      expect(
        (jsonDecode(utf8.decode(details!.bodyBytes)) as Map)['mangaData'],
        {'url': '/中字h漫/長途/', 'title': '長途'},
      );
      expect(manga.title, '長途');
    },
  );
}
