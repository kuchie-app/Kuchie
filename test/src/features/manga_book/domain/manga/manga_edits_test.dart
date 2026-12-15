// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/library/domain/library_search_query.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/device_covers.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_edits.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_edit_save.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:path/path.dart' as p;

MangaDto _manga({
  List<String> genres = const ['Action', 'Comedy'],
  Map<String, String> meta = const {},
  String? thumbnailUrl,
}) {
  final json = localMangaJson(
    LocalSeries(id: 's', title: 'Source Title', chapters: const []),
    id: 1,
    categoryIds: const [],
  );
  return MangaDto.fromJson(json).copyWith(
    author: 'Source Author',
    description: 'Source description',
    status: Enum$MangaStatus.ONGOING,
    genre: genres,
    thumbnailUrl: thumbnailUrl,
    meta: [
      for (final MapEntry(:key, :value) in meta.entries)
        Fragment$MangaDto$meta(key: key, value: value),
    ],
  );
}

void main() {
  group('tag list', () {
    test('merges genres and own tags, without blanks, duplicates or '
        'hidden genres', () {
      expect(
        mergedTags(
          genres: ['Action', ' Comedy', 'Drama', ''],
          userTags: ['comedy', 'Favorite', ' '],
          hidden: ['drama'],
        ),
        ['Action', 'Comedy', 'Favorite'],
      );
    });

    test('a saved list splits back into own tags and hidden genres', () {
      final split = splitTags(
        genres: ['Action', 'Comedy', 'Drama'],
        tags: ['Action', 'Favorite', 'drama ', 'Favorite'],
      );
      expect(split.userTags, ['Favorite']);
      expect(split.hiddenGenres, ['Comedy']);
      // And merges into the same list again.
      expect(
        mergedTags(
          genres: ['Action', 'Comedy', 'Drama'],
          userTags: split.userTags,
          hidden: split.hiddenGenres,
        ),
        ['Action', 'Drama', 'Favorite'],
      );
    });

    test('existing own tags show in the one list with no migration', () {
      final manga = _manga(
        meta: {
          userTagsMetaKey: jsonEncode(['Reread']),
        },
      );
      expect(manga.withEdits().genre, ['Action', 'Comedy', 'Reread']);
    });
  });

  group('MangaEdits', () {
    test('meta round trip; null deletes, blank title is ignored', () {
      const edits = MangaEdits(
        title: 'Mine',
        altTitles: ['Alt'],
        author: '',
        status: Enum$MangaStatus.COMPLETED,
        hiddenGenres: ['Action'],
      );
      final meta = edits.toMeta();
      expect(meta[MangaEditKey.artist.key], isNull);
      expect(meta[MangaEditKey.description.key], isNull);
      final back = MangaEdits.fromMeta({
        for (final MapEntry(:key, :value) in meta.entries) key: ?value,
      });
      expect(back.title, 'Mine');
      expect(back.altTitles, ['Alt']);
      expect(back.author, '');
      expect(back.status, Enum$MangaStatus.COMPLETED);
      expect(back.hiddenGenres, ['Action']);
      expect(MangaEdits.fromMeta({MangaEditKey.title.key: '  '}).title, null);
      expect(
        MangaEdits.fromMeta({MangaEditKey.status.key: 'NOPE'}).status,
        null,
      );
      expect(const MangaEdits().isEmpty, isTrue);
    });
  });

  group('withEdits', () {
    test('shows the reader\'s fields over the source\'s', () {
      final manga = _manga(
        meta: {
          MangaEditKey.title.key: 'My Title',
          MangaEditKey.author.key: '',
          MangaEditKey.status.key: 'ON_HIATUS',
          MangaEditKey.hiddenGenres.key: jsonEncode(['Action']),
          MangaEditKey.altTitles.key: jsonEncode(['Alt Name']),
        },
      );
      final edited = manga.withEdits();
      expect(edited.title, 'My Title');
      expect(edited.author, '');
      expect(edited.description, 'Source description');
      expect(edited.status, Enum$MangaStatus.ON_HIATUS);
      expect(edited.genre, ['Comedy']);
      expect(edited.altTitles, ['Alt Name']);
      // Search finds it by an alternative title.
      expect(
        LibrarySearchQuery.parse('alt name').matches(edited.filterFields()),
        isTrue,
      );
      expect(
        LibrarySearchQuery.parse(
          'title:"alt name"',
        ).matches(edited.filterFields()),
        isTrue,
      );
    });

    test('is the same object each time and keeps the source row', () {
      final manga = _manga(meta: {MangaEditKey.title.key: 'Mine'});
      final edited = manga.withEdits();
      expect(identical(manga.withEdits(), edited), isTrue);
      expect(identical(edited.withEdits(), edited), isTrue);
      expect(identical(edited.sourceRow, manga), isTrue);
      expect(edited.sourceRow.title, 'Source Title');
      final plain = _manga();
      expect(identical(plain.withEdits(), plain), isTrue);
    });

    test('withMeta sets and removes keys', () {
      final manga = _manga(meta: {'a': '1', 'b': '2'});
      final next = manga.withMeta({'a': null, 'c': '3'});
      expect(next.metaMap, {'b': '2', 'c': '3'});
    });
  });

  group('save helpers', () {
    test('writes only keys that change', () {
      expect(
        changedMeta(
          {'title': 'A', 'author': 'B'},
          {'title': 'A', 'author': null, 'artist': null, 'status': 'X'},
        ),
        {'author': null, 'status': 'X'},
      );
    });

    test('restoring source data clears every edit and own tags', () {
      final reset = changedMeta({
        MangaEditKey.title.key: 'Mine',
        userTagsMetaKey: '["Favorite"]',
        'flutter_rating': '4',
      }, sourceDataMeta());
      expect(reset, {MangaEditKey.title.key: null, userTagsMetaKey: null});
    });
  });

  group('photo cover', () {
    late Directory workspace;

    setUp(() async {
      workspace = await Directory.systemTemp.createTemp('kuchie-covers');
      await DeviceCovers.instance.init(Directory(p.join(workspace.path, 'c')));
    });

    tearDown(() => workspace.delete(recursive: true));

    test('shows on the device that holds it, elsewhere the link or source '
        'cover', () async {
      final image = await File(
        p.join(workspace.path, 'pick.jpg'),
      ).writeAsBytes([1, 2, 3]);
      final name = await DeviceCovers.instance.add(image);
      final here = _manga(
        thumbnailUrl: 'http://server/cover',
        meta: {
          photoCoverMetaKey: name,
          MangaMetaKeys.customCover.key: 'http://link/cover',
        },
      );
      expect(here.displayCoverUrl, startsWith('file://'));
      expect(here.displayCoverUrl, endsWith(name));
      final elsewhere = _manga(
        thumbnailUrl: 'http://server/cover',
        meta: {
          photoCoverMetaKey: 'from-another-device.jpg',
          MangaMetaKeys.customCover.key: 'http://link/cover',
        },
      );
      expect(elsewhere.displayCoverUrl, 'http://link/cover');
      await DeviceCovers.instance.remove(name);
      expect(here.displayCoverUrl, 'http://link/cover');
      expect(
        await Directory(p.join(workspace.path, 'c')).list().toList(),
        isEmpty,
      );
    });

    test('refuses an empty image', () async {
      final empty = await File(p.join(workspace.path, 'e.jpg')).create();
      expect(
        () => DeviceCovers.instance.add(empty),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
