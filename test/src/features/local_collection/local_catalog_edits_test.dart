// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory workspace;
  late LocalCatalog catalog;

  LocalCatalog open(String name) =>
      LocalCatalog(Directory(p.join(workspace.path, name)));

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-edits-test');
    catalog = open('catalog');
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  test('keeps the reader\'s edits beside rating and tags', () async {
    await catalog.setRating('s', 4);
    await catalog.setEdits('s', {'kuchie_title': 'Mine', '': 'dropped'});
    await catalog.close();
    catalog = open('catalog');
    final meta = await catalog.seriesMeta('s');
    expect(meta.edits, {'kuchie_title': 'Mine'});
    expect(meta.rating, 4);
    expect((await catalog.libraryDetails())['s']?.edits, {
      'kuchie_title': 'Mine',
    });
    await catalog.setEdits('s', const {});
    expect((await catalog.seriesMeta('s')).edits, isEmpty);
  });

  test(
    'a catalog from before edits gains the column and keeps its data',
    () async {
      await catalog.setTags('s', ['Favorite']);
      await catalog.close();
      final db = sqlite3.open(
        p.join(workspace.path, 'catalog', 'catalog.sqlite'),
      );
      try {
        db.execute(
          'ALTER TABLE series_meta DROP COLUMN edits; PRAGMA user_version = 9',
        );
      } finally {
        db.close();
      }
      catalog = open('catalog');
      expect((await catalog.seriesMeta('s')).tags, ['Favorite']);
      expect((await catalog.seriesMeta('s')).edits, isEmpty);
      await catalog.setEdits('s', {'kuchie_author': 'Someone'});
      expect((await catalog.seriesMeta('s')).edits, {
        'kuchie_author': 'Someone',
      });
    },
  );

  test('backups carry rating, notes, tags and edits; a restore only fills '
      'what is empty', () async {
    await catalog.setRating('a', 5);
    await catalog.setNotes('a', 'Great');
    await catalog.setTags('a', ['Favorite']);
    await catalog.setEdits('a', {'kuchie_title': 'Mine'});
    await catalog.setRating('b', 2);
    await catalog.setEdits('b', {'kuchie_title': 'Old', 'kuchie_sources': 'g'});
    final backup = File(p.join(workspace.path, 'backup.json'));
    await catalog.exportMetadata(backup);
    await catalog.close();

    catalog = open('restored');
    // Changed here after the backup: kept.
    await catalog.setRating('b', 4);
    await catalog.setEdits('b', {'kuchie_title': 'New'});
    await catalog.restoreMetadata(backup);
    final a = await catalog.seriesMeta('a');
    expect((a.rating, a.notes), (5, 'Great'));
    expect(a.tags, ['Favorite']);
    expect(a.edits, {'kuchie_title': 'Mine'});
    expect((await catalog.seriesMeta('b')).rating, 4);
    expect((await catalog.seriesMeta('b')).edits, {
      'kuchie_title': 'New',
      'kuchie_sources': 'g',
    });
  });
}
