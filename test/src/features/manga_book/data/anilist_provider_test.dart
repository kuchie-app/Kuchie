import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/manga_book/data/recommendations/providers/anilist_provider.dart';
import 'package:kuchie/src/features/manga_book/data/recommendations/recommendation_provider.dart';

void main() {
  Future<List<Recommendation>> fetch(String body) {
    final client = MockClient((_) async => http.Response(body, 403));
    addTearDown(client.close);
    return const AnilistProvider().fetch(
      RecommendationContext(
        title: 'Example',
        remoteIdByTracker: const {'anilist': '1'},
        sourceName: '',
        mangaUrl: null,
        client: client,
      ),
    );
  }

  test('recognizes the confirmed AniList API outage response', () async {
    await expectLater(
      fetch(
        r'''{"errors":[{"message":"The AniList API has been temporarily disabled due to severe stability issues.","status":403,"locations":[{"line":1,"column":1}]}],"data":null}''',
      ),
      throwsA(isA<RecommendationServiceUnavailable>()),
    );
  });

  for (final body in [
    '<html>Forbidden</html>',
    '{invalid',
    '{"errors":[{"message":"Forbidden"}]}',
    '{"errors":"Forbidden"}',
    'null',
  ]) {
    test('other 403 responses retain their HTTP error: $body', () async {
      await expectLater(
        fetch(body),
        throwsA(
          isA<RecommendationHttpException>().having(
            (error) => error.statusCode,
            'statusCode',
            403,
          ),
        ),
      );
    });
  }

  group('title search', () {
    Map<String, Object?> media(
      String title, {
      List<String> synonyms = const [],
      List<(String, int)>? recommends,
    }) => {
      'title': {'romaji': title},
      'synonyms': synonyms,
      'recommendations': {
        'edges': [
          for (final (name, rating) in recommends ?? [('Like $title', 5)])
            {
              'node': {
                'rating': rating,
                'mediaRecommendation': {
                  'title': {'english': name},
                  'siteUrl': 'https://anilist.test/$name',
                },
              },
            },
        ],
      },
    };

    Future<List<String>> search(String title, List<Object?> results) async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'data': {
              'Page': {'media': results},
            },
          }),
          200,
        ),
      );
      addTearDown(client.close);
      final found = await const AnilistProvider().fetch(
        RecommendationContext(
          title: title,
          remoteIdByTracker: const {},
          sourceName: '',
          mangaUrl: null,
          client: client,
        ),
      );
      return [for (final recommendation in found) recommendation.title];
    }

    test('uses only the series with that exact title', () async {
      expect(
        await search('Pepper & Carrot', [
          media('Pepper & Carrot: Side Stories'),
          media('Other', synonyms: ['PEPPER carrot']),
        ]),
        ['Like Other'],
      );
    });

    test('a lone longer title still counts, several do not', () async {
      expect(await search('Pepper', [media('Pepper Days')]), [
        'Like Pepper Days',
      ]);
      expect(
        await search('Pepper', [media('Pepper Days'), media('Dr Pepper')]),
        isEmpty,
      );
      expect(await search('Pepper', [media('Peppermint')]), isEmpty);
    });

    test('drops recommendations readers voted down', () async {
      expect(
        await search('Pepper', [
          media('Pepper', recommends: [('Good', 3), ('Bad', -2)]),
        ]),
        ['Good'],
      );
    });
  });
}
