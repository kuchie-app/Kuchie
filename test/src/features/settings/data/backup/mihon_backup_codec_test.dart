// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/settings/data/backup/mihon_backup_codec.dart';

// Hand-written protobuf, as another encoder would lay it out.
List<int> _varint(int value) {
  final out = <int>[];
  var rest = value;
  while (rest & ~0x7f != 0) {
    out.add((rest & 0x7f) | 0x80);
    rest = rest >>> 7;
  }
  return out..add(rest);
}

List<int> _field(int number, int wire, List<int> body) => [
  ..._varint(number << 3 | wire),
  if (wire == 2) ..._varint(body.length),
  ...body,
];

List<int> _text(int number, String text) =>
    _field(number, 2, utf8.encode(text));

void main() {
  const backup = MihonBackup(
    manga: [
      MihonManga(
        source: -6573474728297532233,
        url: '/series/one-piece?lang=日本',
        title: 'Ōne Piece',
        artist: 'Oda',
        author: 'Oda Eiichiro',
        description: 'Pirates.',
        genre: ['Action', 'Adventure'],
        status: 1,
        thumbnailUrl: 'https://example.com/cover.jpg',
        dateAdded: 1765400000000,
        chapters: [
          MihonChapter(
            url: '/c/1',
            name: 'Chapter 1',
            scanlator: 'Team',
            read: true,
            bookmark: true,
            lastPageRead: 12,
            dateFetch: 1765400000001,
            dateUpload: 1765300000000,
            chapterNumber: 1.5,
            sourceOrder: 3,
          ),
          MihonChapter(url: '/c/2', name: 'Chapter 2', chapterNumber: -1),
        ],
        categories: [1, 2],
        history: [MihonHistory(url: '/c/1', lastRead: 1765400000002)],
        notes: 'Keep **reading**',
      ),
      MihonManga(source: 0, url: 'local/a', favorite: false),
    ],
    categories: [
      MihonCategory(name: 'Reading', order: 1),
      MihonCategory(name: 'Done', order: 2, flags: 64),
    ],
    sources: [MihonSource(sourceId: -6573474728297532233, name: 'MangaPlus')],
  );

  test('a backup survives encoding and decoding', () {
    final file = encodeMihonBackupFile(backup);
    expect(file.take(2), [0x1f, 0x8b]);
    final read = decodeMihonBackupFile(file);

    expect(read.manga, hasLength(2));
    final manga = read.manga.first;
    expect(manga.source, -6573474728297532233);
    expect(manga.url, '/series/one-piece?lang=日本');
    expect(manga.title, 'Ōne Piece');
    expect(manga.artist, 'Oda');
    expect(manga.author, 'Oda Eiichiro');
    expect(manga.description, 'Pirates.');
    expect(manga.genre, ['Action', 'Adventure']);
    expect(manga.status, 1);
    expect(manga.thumbnailUrl, 'https://example.com/cover.jpg');
    expect(manga.dateAdded, 1765400000000);
    expect(manga.categories, [1, 2]);
    expect(manga.favorite, isTrue);
    expect(manga.notes, 'Keep **reading**');
    expect(manga.history.single.url, '/c/1');
    expect(manga.history.single.lastRead, 1765400000002);

    final chapter = manga.chapters.first;
    expect(chapter.url, '/c/1');
    expect(chapter.name, 'Chapter 1');
    expect(chapter.scanlator, 'Team');
    expect(chapter.read, isTrue);
    expect(chapter.bookmark, isTrue);
    expect(chapter.lastPageRead, 12);
    expect(chapter.dateFetch, 1765400000001);
    expect(chapter.dateUpload, 1765300000000);
    expect(chapter.chapterNumber, 1.5);
    expect(chapter.sourceOrder, 3);
    expect(manga.chapters.last.chapterNumber, -1);
    expect(manga.chapters.last.read, isFalse);

    final second = read.manga.last;
    expect(second.favorite, isFalse);
    expect(second.artist, isNull);
    expect(second.title, '');

    expect(read.categories.map((c) => (c.name, c.order, c.flags)), [
      ('Reading', 1, 0),
      ('Done', 2, 64),
    ]);
    expect(read.sources.single.sourceId, -6573474728297532233);
    expect(read.sources.single.name, 'MangaPlus');
  });

  test('writes favorite even when true and keeps required fields', () {
    final proto = encodeMihonBackupProto(
      const MihonBackup(manga: [MihonManga(source: 0, url: 'u')]),
    );
    final manga = proto.sublist(2);
    // source = 0, url, title (empty but present), favorite = 1.
    expect(manga, [
      ..._field(1, 0, [0]),
      ..._text(2, 'u'),
      ..._text(3, ''),
      ..._field(100, 0, [1]),
    ]);
  });

  test('reads what other encoders write: packed lists, unknown fields, '
      'absent defaults, plain protobuf', () {
    final manga = [
      ..._field(1, 0, _varint(2499283573021220255)),
      ..._text(2, '/m'),
      ..._text(3, 'Title'),
      // Packed categories.
      ..._field(17, 2, [..._varint(1), ..._varint(300)]),
      // A tracker, a fixed64 and a field from a newer Mihon.
      ..._field(18, 2, [
        ..._field(1, 0, [2]),
        ..._field(2, 0, [9]),
      ]),
      ..._field(99, 1, List.filled(8, 7)),
      ..._text(112, '{}'),
      ..._field(16, 2, [
        ..._text(1, '/c'),
        ..._text(2, 'One'),
        ..._field(9, 5, [0, 0, 0x20, 0x40]),
        ..._field(13, 2, utf8.encode('{}')),
      ]),
    ];
    final proto = Uint8List.fromList([
      ..._field(1, 2, manga),
      ..._field(104, 2, [..._text(1, 'pref')]),
      ..._field(106, 2, [..._text(1, 'https://repo')]),
      ..._field(2, 2, [
        ..._text(1, 'Later'),
        ..._field(2, 0, [1]),
      ]),
    ]);

    final read = decodeMihonBackupFile(proto);
    final entry = read.manga.single;
    expect(entry.source, 2499283573021220255);
    expect(entry.categories, [1, 300]);
    expect(entry.trackingCount, 1);
    // Absent favorite means in the library.
    expect(entry.favorite, isTrue);
    expect(entry.chapters.single.chapterNumber, 2.5);
    expect(read.categories.single.name, 'Later');

    // And gzipped, as Mihon writes it.
    expect(
      decodeMihonBackupFile(
        Uint8List.fromList(gzip.encode(proto)),
      ).manga.single.url,
      '/m',
    );
  });

  // `fixtures/suwayomi_backup.tachibk` was made by Suwayomi Server 2.4.2366
  // (a kotlinx encoder, Mihon's schema) after restoring a Kuchie export of
  // the QA catalog.
  test('reads a backup Suwayomi made', () {
    final backup = decodeMihonBackupFile(
      File(
        'test/src/features/settings/data/backup/fixtures/'
        'suwayomi_backup.tachibk',
      ).readAsBytesSync(),
    );
    // Kotlinx leaves out order 0, which Suwayomi gives Default and the
    // first category of the user's alike.
    expect(
      backup.categories.map((category) => (category.name, category.order)),
      [('Default', 0), ('QA Reading', 0)],
    );
    expect(
      backup.manga.map((manga) => (manga.source, manga.url, manga.favorite)),
      unorderedEquals([
        (0, 'QA - Lantern Station', true),
        (0, 'QA - Paper Signal', true),
        (777, '/gone/1', true),
      ]),
    );
    final lantern = backup.manga.firstWhere(
      (manga) => manga.url == 'QA - Lantern Station',
    );
    expect(lantern.categories, [0]);
    final first = lantern.chapters.firstWhere(
      (chapter) => chapter.url.endsWith('Chapter 01'),
    );
    expect(first.read, isTrue);
    expect(first.bookmark, isTrue);
    // The server has no name for a source it lacks.
    expect(backup.sources.map((source) => (source.sourceId, source.name)), [
      (0, 'Local source'),
      (777, ''),
    ]);

    final again = decodeMihonBackupFile(encodeMihonBackupFile(backup));
    expect(again.manga.length, backup.manga.length);
    expect(
      again.manga.expand((manga) => manga.chapters).where((c) => c.read),
      hasLength(1),
    );
  });

  test('refuses what is not a Mihon backup', () {
    final json = Uint8List.fromList(utf8.encode('{"format":"kuchie"}'));
    expect(() => decodeMihonBackupFile(json), throwsFormatException);
    expect(() => decodeMihonBackupFile(Uint8List(0)), throwsFormatException);

    final whole = encodeMihonBackupProto(backup);
    final cut = Uint8List.sublistView(whole, 0, whole.length - 5);
    expect(() => decodeMihonBackupFile(cut), throwsFormatException);

    final gzipped = encodeMihonBackupFile(backup);
    final broken = Uint8List.fromList(gzipped)..[gzipped.length ~/ 2] ^= 0xff;
    expect(() => decodeMihonBackupFile(broken), throwsFormatException);
  });
}
