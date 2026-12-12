// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/sources_sheet.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_edits.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';

MangaDto _manga(int id, [String? link]) =>
    MangaDto.fromJson(
      localMangaJson(
        LocalSeries(id: 's$id', title: 'Title $id', chapters: const []),
        id: id,
        categoryIds: const [],
      ),
    ).copyWith(
      meta: [
        if (link != null)
          Fragment$MangaDto$meta(key: sourceGroupMetaKey, value: link),
      ],
    );

void main() {
  test('a link reads back as written', () {
    for (final link in const [
      SourceLink(group: 'a', position: 0),
      SourceLink(group: 'a', position: 2, inAll: false),
      SourceLink(group: 'a', position: 1, inAll: true),
    ]) {
      expect(SourceLink.decode(link.encode()), link);
    }
    for (final broken in [null, '', 'x', '[]', '{"g":1}', '{"g":"","p":0}']) {
      expect(SourceLink.decode(broken), isNull, reason: '$broken');
    }
  });

  test('linked series form one group in their order', () {
    String link(String group, int position) =>
        SourceLink(group: group, position: position).encode();
    final groups = sourceGroupsOf([
      _manga(1, link('a', 1)),
      _manga(2, link('a', 0)),
      _manga(3),
      // Its partner is not in the library any more.
      _manga(4, link('b', 0)),
    ]);
    expect(groups.keys, unorderedEquals([1, 2]));
    expect(groups[1], groups[2]);
    expect(groups[1]!.mangaIds, [2, 1]);
    expect(groups[1]!.main.title, 'Title 2');
  });

  test('two series of one source are told apart by their titles', () {
    expect(sourceNamesOf([_manga(1), _manga(2)]), ['Title 1', 'Title 2']);
    expect(sourceNamesOf([_manga(1)]), ['Title 1'], reason: 'source gone');
  });

  test('resetting the details leaves the sources combined', () {
    expect(MangaEditKey.keys, isNot(contains(sourceGroupMetaKey)));
    expect(seriesOwnMetaKeys, contains(sourceGroupMetaKey));
  });

  test('languages', () {
    expect(sameSourceLanguage('en', 'EN'), isTrue);
    expect(sameSourceLanguage('pt', 'pt-BR'), isTrue);
    expect(sameSourceLanguage('all', 'id'), isTrue);
    expect(sameSourceLanguage('', 'id'), isTrue);
    expect(sameSourceLanguage('en', 'id'), isFalse);
    expect(sourceLanguageName('id'), 'Indonesian');
    expect(sourceLanguageName('pt-BR'), isNotNull);
    for (final none in ['', 'all', 'multi', 'localsourcelang']) {
      expect(sourceLanguageName(none), isNull, reason: none);
    }
  });
}
