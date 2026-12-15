// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_edits.dart';
import 'package:kuchie/src/features/sync/domain/merge_rules.dart';
import 'package:kuchie/src/features/sync/domain/sync_meta_keys.dart';
import 'package:kuchie/src/features/sync/domain/sync_records.dart';

void main() {
  final title = MangaEditKey.title.key;
  final author = MangaEditKey.author.key;

  test('edits travel in the server\'s meta; null deletes them', () {
    final meta = seriesMetaFromServer({
      title: 'Mine',
      'flutter_rating': '3',
      'webUI_other': 'kept out',
    });
    expect(meta.edits, {title: 'Mine'});
    final out = seriesMetaToServer(meta);
    expect(out[title], 'Mine');
    expect(out[author], isNull);
    expect(out.containsKey(author), isTrue);
    expect(out.containsKey('webUI_other'), isFalse);
  });

  test('JSON keeps edits, and a base saved before edits still matches', () {
    const meta = SeriesMeta(rating: 2, edits: {'kuchie_title': 'Mine'});
    expect(SeriesMeta.fromJson(meta.toJson()), meta);
    const old = SeriesMeta(rating: 2);
    expect(old.toJson().containsKey('edits'), isFalse);
    expect(SeriesMeta.fromJson(old.toJson()), old);
  });

  test('edits merge per key: each side keeps what only it changed', () {
    final base = SeriesMeta(edits: {title: 'A', author: 'X'});
    final local = SeriesMeta(edits: {title: 'Local title', author: 'X'});
    final remote = SeriesMeta(edits: {title: 'A'});
    final merged = mergeSeriesMeta(
      base: base,
      local: local,
      remote: remote,
    ).value;
    expect(merged.edits, {title: 'Local title'});
  });

  test('both sides edited one key: the newer one wins', () {
    final base = SeriesMeta(edits: {title: 'A'});
    final merged = mergeSeriesMeta(
      base: base,
      local: SeriesMeta(edits: {title: 'Older'}),
      remote: SeriesMeta(edits: {title: 'Newer'}),
      localChangedAt: DateTime(2026, 1, 1),
      remoteChangedAt: DateTime(2026, 1, 2),
    ).value;
    expect(merged.edits, {title: 'Newer'});
  });
}
