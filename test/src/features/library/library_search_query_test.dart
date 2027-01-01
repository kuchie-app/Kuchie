// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/library/domain/library_search_query.dart';

LibraryFilterFields _manga({
  String title = 'One Piece',
  String? author = 'Eiichiro Oda',
  String? artist = 'Eiichiro Oda',
  List<String> genres = const ['Action', 'Adventure', 'Slice of Life'],
  int unreadCount = 3,
  int downloadCount = 0,
  int? rating,
  List<String> userTags = const [],
  String? status = 'ONGOING',
  String? sourceName = 'MangaDex',
  Set<String> trackers = const {},
}) => LibraryFilterFields(
  title: title,
  author: author,
  artist: artist,
  genres: genres,
  unreadCount: unreadCount,
  downloadCount: downloadCount,
  rating: rating,
  userTags: userTags,
  status: status,
  sourceName: sourceName,
  trackers: trackers,
);

bool _matches(String query, LibraryFilterFields f) =>
    LibrarySearchQuery.parse(query).matches(f);

void main() {
  test('multiple bare words are AND-ed', () {
    expect(_matches('one action', _manga()), isTrue);
    expect(_matches('one horror', _manga()), isFalse);
  });

  test('tag: exact case-insensitive and quoted, genre: substring', () {
    final m = _manga(userTags: ['Reread', 'Favorites']);
    expect(_matches('tag:reread', m), isTrue);
    expect(_matches('tag:REREAD', m), isTrue);
    final t = _manga(userTags: ['slice of life']);
    expect(_matches('tag:"slice of life"', t), isTrue);
    expect(_matches('tag:slice', t), isFalse);

    expect(_matches('genre:life', _manga()), isTrue); // Slice of Life
    expect(_matches('genre:ACTION', _manga()), isTrue);
    expect(_matches('genre:horror', _manga()), isFalse);
  });

  test('rating comparisons, unread boolean and negation', () {
    expect(_matches('rating:>=4', _manga(rating: 5)), isTrue);
    expect(_matches('rating:>=4', _manga(rating: 3)), isFalse);
    expect(_matches('rating:<2', _manga(rating: 1)), isTrue);
    expect(_matches('rating:>3', _manga(rating: 3)), isFalse);

    expect(_matches('unread:true', _manga(unreadCount: 3)), isTrue);
    expect(_matches('unread:false', _manga(unreadCount: 3)), isFalse);
    expect(_matches('unread:false', _manga(unreadCount: 0)), isTrue);

    final m = _manga(userTags: ['Dropped']);
    expect(_matches('-tag:dropped', m), isFalse);
    expect(_matches('-tag:dropped', _manga(userTags: ['Reread'])), isTrue);
  });

  test('status, source and tracked filters', () {
    expect(_matches('status:ongoing', _manga(status: 'ONGOING')), isTrue);
    expect(_matches('status:completed', _manga(status: 'ONGOING')), isFalse);

    expect(_matches('source:mangadex', _manga(sourceName: 'MangaDex')), isTrue);
    expect(_matches('source:dex', _manga(sourceName: 'MangaDex')), isTrue);
    expect(_matches('source:comick', _manga(sourceName: 'MangaDex')), isFalse);

    expect(_matches('tracked:true', _manga(trackers: {'anilist'})), isTrue);
    expect(_matches('tracked:true', _manga(trackers: {})), isFalse);
    expect(_matches('tracked:false', _manga(trackers: {})), isTrue);
  });

  group('fuzzy words', () {
    // The edit distance table written out in full, to compare with.
    bool near(String word, String text) {
      var row = List.filled(text.length + 1, 0);
      for (var i = 1; i <= word.length; i++) {
        final next = [i];
        for (var j = 1; j <= text.length; j++) {
          next.add(
            [
              row[j - 1] + (word[i - 1] == text[j - 1] ? 0 : 1),
              next[j - 1] + 1,
              row[j] + 1,
            ].reduce(min),
          );
        }
        row = next;
      }
      return word.isEmpty || row.any((d) => d / word.length <= 0.35);
    }

    test('match as the whole table says, short and long', () {
      final random = Random(7);
      String make(String letters, int length) => [
        for (var i = 0; i < length; i++) letters[random.nextInt(letters.length)],
      ].join();
      for (var i = 0; i < 6000; i++) {
        final letters = const ['ab', 'abcde ', '進撃の巨人'][i % 3];
        final long = i % 10 == 0;
        final word = make(letters, random.nextInt(long ? 45 : 12));
        final text = make(letters, random.nextInt(long ? 80 : 30));
        expect(
          fuzzyLibraryWordMatches(word, text),
          near(word, text),
          reason: '"$word" in "$text"',
        );
      }
    });

    test('forgive a slip, accents and capitals', () {
      expect(fuzzyLibraryWordMatches('goldn', 'The GOLDEN Crown'), isTrue);
      expect(fuzzyLibraryWordMatches('Cafe', 'Petit café'), isTrue);
      expect(fuzzyLibraryWordMatches('ab', 'xaxb'), isFalse);
      expect(fuzzyLibraryWordMatches('golden', 'Silver Harbor'), isFalse);
    });
  });
}
