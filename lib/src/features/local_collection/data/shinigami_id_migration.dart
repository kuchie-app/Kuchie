import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../../sync/domain/sync_change.dart';

// Kuchie 2.1 and earlier read Shinigami with code of their own, under ids no
// other extension uses. This moves such series, once, to the ids the normal
// extension gives them. The sync tables move along: sync would otherwise take
// every chapter for unread here and tell the server so.

const _package = 'eu.kanade.tachiyomi.extension.id.shinigami';
const _sourceId = '$_package:3411809758861089969';

/// The origin of the store that lists the extension, part of its series' ids.
const _origin = 'https://raw.githubusercontent.com';

String _locatorId(String url) => SHA256Digest()
    .process(utf8.encode(url))
    .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
    .join();

/// The API's manga id in an old series id; null for any other series.
String? _oldMangaId(String seriesId) {
  try {
    return switch (jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(seriesId))),
    )) {
      [String _, _package, final String mangaId] => mangaId,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// Returns old series id → new series id.
Future<Map<String, String>> moveOldShinigamiSeries(GeneratedDatabase db) async {
  Future<List<QueryRow>> rows(String sql, [List<String> values = const []]) =>
      db
          .customSelect(
            sql,
            variables: [for (final value in values) Variable.withString(value)],
          )
          .get();

  const tables = [
    'series_categories',
    'series_meta',
    'chapters',
    'chapter_marks',
    'remote_history',
    'sync_transfers',
  ];
  final moved = <String, String>{};
  for (final row in await rows(
    'SELECT id FROM series '
    '${tables.map((table) => 'UNION SELECT series_id FROM $table').join(' ')}',
  )) {
    final old = row.read<String>('id');
    final mangaId = _oldMangaId(old);
    if (mangaId == null) continue;
    final id = base64Url
        .encode(
          utf8.encode(jsonEncode([_origin, _sourceId, _locatorId(mangaId)])),
        )
        .replaceAll('=', '');
    moved[old] = id;

    for (final (table, key) in [
      ('series', 'id'),
      ('remote_history', 'series_id'),
    ]) {
      for (final row in await rows(
        'SELECT DISTINCT source FROM $table WHERE $key = ?',
        [old],
      )) {
        final raw = row.readNullable<String>('source');
        final source = raw == null ? null : jsonDecode(raw);
        await db.customStatement(
          'UPDATE $table SET source = ? WHERE $key = ?',
          [
            jsonEncode({
              if (source is Map<String, Object?>) ...source,
              'sourceId': _sourceId,
              'mangaId': _locatorId(mangaId),
              'locator': mangaId,
            }),
            old,
          ],
        );
      }
    }
    for (final (table, key) in const [
      ('chapters', 'id'),
      ('chapter_marks', 'chapter_id'),
      ('remote_history', 'chapter_id'),
      ('sync_transfers', 'chapter_id'),
    ]) {
      for (final row in await rows(
        'SELECT $key AS chapter FROM $table WHERE series_id = ?',
        [old],
      )) {
        final chapter = row.read<String>('chapter');
        await db.customStatement(
          'UPDATE OR IGNORE $table SET $key = ? WHERE series_id = ? AND $key = ?',
          [_locatorId(chapter), old, chapter],
        );
      }
    }
    for (final table in tables) {
      await db.customStatement(
        'UPDATE OR IGNORE $table SET series_id = ? WHERE series_id = ?',
        [id, old],
      );
    }
    await db.customStatement(
      'UPDATE OR IGNORE series SET id = ? WHERE id = ?',
      [id, old],
    );
  }
  if (moved.isEmpty) return moved;

  // Reader settings stay under the old id in the preferences. Without a last
  // agreed value, sync takes the server's instead of deleting them there.
  for (final old in moved.keys) {
    await db.customStatement(
      'DELETE FROM sync_base WHERE kind = ? AND key = ?',
      [SyncRecordKind.readerMeta.storedName, old],
    );
  }
  for (final (table, column) in const [
    ('sync_links', 'local_key'),
    ('sync_base', 'key'),
    ('sync_changes', 'key'),
  ]) {
    for (final row in await rows(
      'SELECT DISTINCT $column AS key FROM $table',
    )) {
      final key = row.read<String>('key');
      final chapter = parseChapterStateKey(key);
      final renamed = chapter == null
          ? moved[key]
          : switch (moved[chapter.$1]) {
              final id? => chapterStateKey(id, _locatorId(chapter.$2)),
              null => null,
            };
      if (renamed == null) continue;
      await db.customStatement(
        'UPDATE OR IGNORE $table SET $column = ? WHERE $column = ?',
        [renamed, key],
      );
    }
  }
  return moved;
}
