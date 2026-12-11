// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

// Mihon's backup (`.tachibk`): a gzipped protobuf. Field numbers follow
// mihonapp/mihon `eu.kanade.tachiyomi.data.backup.models` (Backup,
// BackupManga, BackupChapter, BackupCategory, BackupHistory, BackupSource).
// Only what Kuchie reads or writes is modelled; other fields are skipped.

/// The largest backup file read, gzipped.
const mihonBackupMaxFileBytes = 32 * 1024 * 1024;

/// The largest backup read once unzipped, so a crafted file can't fill the
/// memory of a 2 GB iPhone.
const mihonBackupMaxBytes = 128 * 1024 * 1024;

class MihonBackup {
  const MihonBackup({
    this.manga = const [],
    this.categories = const [],
    this.sources = const [],
  });

  final List<MihonManga> manga;
  final List<MihonCategory> categories;
  final List<MihonSource> sources;
}

class MihonManga {
  const MihonManga({
    required this.source,
    required this.url,
    this.title = '',
    this.artist,
    this.author,
    this.description,
    this.genre = const [],
    this.status = 0,
    this.thumbnailUrl,
    this.dateAdded = 0,
    this.chapters = const [],
    this.categories = const [],
    this.trackingCount = 0,
    this.favorite = true,
    this.history = const [],
    this.notes = '',
  });

  /// The Mihon source id, a signed 64-bit number.
  final int source;
  final String url;
  final String title;
  final String? artist;
  final String? author;
  final String? description;
  final List<String> genre;

  /// 0 unknown, 1 ongoing, 2 completed, 3 licensed, 4 publishing finished,
  /// 5 cancelled, 6 on hiatus.
  final int status;
  final String? thumbnailUrl;
  final int dateAdded;
  final List<MihonChapter> chapters;

  /// The `order` of each [MihonCategory] the manga is in.
  final List<int> categories;

  /// Trackers the backup lists; read only to count them.
  final int trackingCount;

  /// Whether it is in the library; Mihon also keeps manga with history only.
  final bool favorite;
  final List<MihonHistory> history;
  final String notes;
}

class MihonChapter {
  const MihonChapter({
    required this.url,
    required this.name,
    this.scanlator,
    this.read = false,
    this.bookmark = false,
    this.lastPageRead = 0,
    this.dateFetch = 0,
    this.dateUpload = 0,
    this.chapterNumber = 0,
    this.sourceOrder = 0,
  });

  final String url;
  final String name;
  final String? scanlator;
  final bool read;
  final bool bookmark;

  /// The page last read, from 0.
  final int lastPageRead;
  final int dateFetch;
  final int dateUpload;
  final double chapterNumber;
  final int sourceOrder;
}

class MihonCategory {
  const MihonCategory({required this.name, this.order = 0, this.flags = 0});

  final String name;
  final int order;
  final int flags;
}

class MihonHistory {
  const MihonHistory({
    required this.url,
    required this.lastRead,
    this.readDuration = 0,
  });

  /// The chapter URL.
  final String url;
  final int lastRead;
  final int readDuration;
}

class MihonSource {
  const MihonSource({required this.sourceId, this.name = ''});

  final int sourceId;
  final String name;
}

/// The `.tachibk` bytes of [backup].
Uint8List encodeMihonBackupFile(MihonBackup backup) =>
    Uint8List.fromList(gzip.encode(encodeMihonBackupProto(backup)));

/// [backup] as plain protobuf, without gzip.
Uint8List encodeMihonBackupProto(MihonBackup backup) {
  final out = _Writer();
  for (final manga in backup.manga) {
    out.message(1, _encodeManga(manga));
  }
  for (final category in backup.categories) {
    out.message(
      2,
      (_Writer()
            ..string(1, category.name)
            ..varint(2, category.order)
            ..varint(100, category.flags, always: false))
          .done(),
    );
  }
  for (final source in backup.sources) {
    out.message(
      101,
      (_Writer()
            ..string(1, source.name)
            ..varint(2, source.sourceId))
          .done(),
    );
  }
  return out.done();
}

Uint8List _encodeManga(MihonManga manga) {
  final out = _Writer()
    ..varint(1, manga.source)
    ..string(2, manga.url)
    ..string(3, manga.title)
    ..optionalString(4, manga.artist)
    ..optionalString(5, manga.author)
    ..optionalString(6, manga.description);
  for (final genre in manga.genre) {
    out.string(7, genre);
  }
  out
    ..varint(8, manga.status, always: false)
    ..optionalString(9, manga.thumbnailUrl)
    ..varint(13, manga.dateAdded, always: false);
  for (final chapter in manga.chapters) {
    out.message(16, _encodeChapter(chapter));
  }
  // Unpacked, as kotlinx.serialization writes a List<Long>.
  for (final order in manga.categories) {
    out.varint(17, order);
  }
  // Written even when true: an absent favorite also reads as true.
  out.varint(100, manga.favorite ? 1 : 0);
  for (final entry in manga.history) {
    out.message(
      104,
      (_Writer()
            ..string(1, entry.url)
            ..varint(2, entry.lastRead)
            ..varint(3, entry.readDuration, always: false))
          .done(),
    );
  }
  if (manga.notes.isNotEmpty) out.string(110, manga.notes);
  return out.done();
}

Uint8List _encodeChapter(MihonChapter chapter) =>
    (_Writer()
          ..string(1, chapter.url)
          ..string(2, chapter.name)
          ..optionalString(3, chapter.scanlator)
          ..varint(4, chapter.read ? 1 : 0, always: false)
          ..varint(5, chapter.bookmark ? 1 : 0, always: false)
          ..varint(6, chapter.lastPageRead, always: false)
          ..varint(7, chapter.dateFetch, always: false)
          ..varint(8, chapter.dateUpload, always: false)
          ..float(9, chapter.chapterNumber)
          ..varint(10, chapter.sourceOrder, always: false))
        .done();

/// Reads a Mihon backup, gzipped or not.
///
/// Throws a [FormatException] for anything else, such as a Kuchie JSON
/// backup or a damaged file.
MihonBackup decodeMihonBackupFile(Uint8List bytes) {
  if (bytes.length > mihonBackupMaxFileBytes) {
    throw const FormatException('The backup is too large.');
  }
  final Uint8List proto;
  if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
    proto = _gunzip(bytes);
  } else if (bytes.isNotEmpty && (bytes[0] == 0x7b || bytes[0] == 0x5b)) {
    throw const FormatException('This is not a Mihon backup.');
  } else {
    proto = bytes;
  }
  if (proto.isEmpty) throw const FormatException('The backup is empty.');
  return decodeMihonBackupProto(proto);
}

Uint8List _gunzip(Uint8List bytes) {
  final sink = _CappedSink();
  final inflater = gzip.decoder.startChunkedConversion(sink);
  try {
    // In slices, so an oversized file stops early.
    const slice = 64 * 1024;
    for (var start = 0; start < bytes.length; start += slice) {
      inflater.add(
        Uint8List.sublistView(
          bytes,
          start,
          math.min(start + slice, bytes.length),
        ),
      );
    }
    inflater.close();
  } on FormatException {
    rethrow;
  } on Exception {
    throw const FormatException('The backup is damaged.');
  }
  return sink.bytes.takeBytes();
}

class _CappedSink implements Sink<List<int>> {
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > mihonBackupMaxBytes) {
      throw const FormatException('The backup is too large.');
    }
    bytes.add(data);
  }

  @override
  void close() {}
}

/// Reads plain protobuf bytes as a [MihonBackup].
MihonBackup decodeMihonBackupProto(Uint8List bytes) {
  final manga = <MihonManga>[];
  final categories = <MihonCategory>[];
  final sources = <MihonSource>[];
  final reader = _Reader(bytes);
  while (reader.hasMore) {
    final (field, wire) = reader.key();
    switch ((field, wire)) {
      case (1, 2):
        manga.add(_decodeManga(reader.message()));
      case (2, 2):
        categories.add(_decodeCategory(reader.message()));
      case (101, 2):
        sources.add(_decodeSource(reader.message()));
      default:
        reader.skip(wire);
    }
  }
  return MihonBackup(manga: manga, categories: categories, sources: sources);
}

MihonManga _decodeManga(_Reader reader) {
  int? source;
  String? url;
  var title = '';
  String? artist, author, description, thumbnailUrl;
  final genre = <String>[];
  var status = 0;
  var dateAdded = 0;
  final chapters = <MihonChapter>[];
  final categories = <int>[];
  var tracking = 0;
  var favorite = true;
  final history = <MihonHistory>[];
  var notes = '';
  while (reader.hasMore) {
    final (field, wire) = reader.key();
    switch ((field, wire)) {
      case (1, 0):
        source = reader.varint();
      case (2, 2):
        url = reader.string();
      case (3, 2):
        title = reader.string();
      case (4, 2):
        artist = reader.string();
      case (5, 2):
        author = reader.string();
      case (6, 2):
        description = reader.string();
      case (7, 2):
        genre.add(reader.string());
      case (8, 0):
        status = reader.varint();
      case (9, 2):
        thumbnailUrl = reader.string();
      case (13, 0):
        dateAdded = reader.varint();
      case (16, 2):
        chapters.add(_decodeChapter(reader.message()));
      case (17, 0):
        categories.add(reader.varint());
      case (17, 2):
        final packed = reader.message();
        while (packed.hasMore) {
          categories.add(packed.varint());
        }
      case (18, 2):
        reader.skip(wire);
        tracking++;
      case (100, 0):
        favorite = reader.varint() != 0;
      case (104, 2):
        if (_decodeHistory(reader.message()) case final entry?) {
          history.add(entry);
        }
      case (110, 2):
        notes = reader.string();
      default:
        reader.skip(wire);
    }
  }
  if (source == null || url == null) {
    throw const FormatException('A manga in the backup has no source.');
  }
  return MihonManga(
    source: source,
    url: url,
    title: title,
    artist: artist,
    author: author,
    description: description,
    genre: genre,
    status: status,
    thumbnailUrl: thumbnailUrl,
    dateAdded: dateAdded,
    chapters: chapters,
    categories: categories,
    trackingCount: tracking,
    favorite: favorite,
    history: history,
    notes: notes,
  );
}

MihonChapter _decodeChapter(_Reader reader) {
  var url = '', name = '';
  String? scanlator;
  var read = false, bookmark = false;
  var lastPageRead = 0, dateFetch = 0, dateUpload = 0, sourceOrder = 0;
  var number = 0.0;
  while (reader.hasMore) {
    final (field, wire) = reader.key();
    switch ((field, wire)) {
      case (1, 2):
        url = reader.string();
      case (2, 2):
        name = reader.string();
      case (3, 2):
        scanlator = reader.string();
      case (4, 0):
        read = reader.varint() != 0;
      case (5, 0):
        bookmark = reader.varint() != 0;
      case (6, 0):
        lastPageRead = reader.varint();
      case (7, 0):
        dateFetch = reader.varint();
      case (8, 0):
        dateUpload = reader.varint();
      case (9, 5):
        number = reader.float();
      case (10, 0):
        sourceOrder = reader.varint();
      default:
        reader.skip(wire);
    }
  }
  return MihonChapter(
    url: url,
    name: name,
    scanlator: scanlator,
    read: read,
    bookmark: bookmark,
    lastPageRead: lastPageRead,
    dateFetch: dateFetch,
    dateUpload: dateUpload,
    chapterNumber: number,
    sourceOrder: sourceOrder,
  );
}

MihonHistory? _decodeHistory(_Reader reader) {
  String? url;
  var lastRead = 0, duration = 0;
  while (reader.hasMore) {
    final (field, wire) = reader.key();
    switch ((field, wire)) {
      case (1, 2):
        url = reader.string();
      case (2, 0):
        lastRead = reader.varint();
      case (3, 0):
        duration = reader.varint();
      default:
        reader.skip(wire);
    }
  }
  return url == null
      ? null
      : MihonHistory(url: url, lastRead: lastRead, readDuration: duration);
}

MihonCategory _decodeCategory(_Reader reader) {
  var name = '';
  var order = 0, flags = 0;
  while (reader.hasMore) {
    final (field, wire) = reader.key();
    switch ((field, wire)) {
      case (1, 2):
        name = reader.string();
      case (2, 0):
        order = reader.varint();
      case (100, 0):
        flags = reader.varint();
      default:
        reader.skip(wire);
    }
  }
  return MihonCategory(name: name, order: order, flags: flags);
}

MihonSource _decodeSource(_Reader reader) {
  var name = '';
  var id = 0;
  while (reader.hasMore) {
    final (field, wire) = reader.key();
    switch ((field, wire)) {
      case (1, 2):
        name = reader.string();
      case (2, 0):
        id = reader.varint();
      default:
        reader.skip(wire);
    }
  }
  return MihonSource(sourceId: id, name: name);
}

class _Writer {
  final _out = BytesBuilder(copy: false);

  // Two's complement, as protobuf writes int64: a negative number takes ten
  // bytes.
  void _raw(int value) {
    var rest = value;
    while (rest & ~0x7f != 0) {
      _out.addByte((rest & 0x7f) | 0x80);
      rest = rest >>> 7;
    }
    _out.addByte(rest);
  }

  void _key(int field, int wire) => _raw(field << 3 | wire);

  void varint(int field, int value, {bool always = true}) {
    if (!always && value == 0) return;
    _key(field, 0);
    _raw(value);
  }

  void float(int field, double value) {
    if (value == 0) return;
    _key(field, 5);
    _out.add(
      (ByteData(4)..setFloat32(0, value, Endian.little)).buffer.asUint8List(),
    );
  }

  void message(int field, List<int> data) {
    _key(field, 2);
    _raw(data.length);
    _out.add(data);
  }

  void string(int field, String text) => message(field, utf8.encode(text));

  void optionalString(int field, String? text) {
    if (text != null) string(field, text);
  }

  Uint8List done() => _out.toBytes();
}

class _Reader {
  _Reader(this._bytes, [int start = 0, int? end])
    : _offset = start,
      _end = end ?? _bytes.length;

  final Uint8List _bytes;
  int _offset;
  final int _end;

  bool get hasMore => _offset < _end;

  static const _damaged = FormatException('The backup is damaged.');

  int varint() {
    var result = 0;
    for (var shift = 0; shift < 70; shift += 7) {
      if (_offset >= _end) throw _damaged;
      final byte = _bytes[_offset++];
      if (shift < 64) result |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return result;
    }
    throw _damaged;
  }

  (int field, int wire) key() {
    final key = varint();
    final field = key >>> 3;
    if (field == 0) throw _damaged;
    return (field, key & 7);
  }

  int _length() {
    final length = varint();
    if (length < 0 || length > _end - _offset) throw _damaged;
    return length;
  }

  _Reader message() {
    final length = _length();
    final reader = _Reader(_bytes, _offset, _offset + length);
    _offset += length;
    return reader;
  }

  String string() {
    final length = _length();
    final text = utf8.decode(
      Uint8List.sublistView(_bytes, _offset, _offset + length),
      allowMalformed: true,
    );
    _offset += length;
    return text;
  }

  double float() {
    _need(4);
    final value = ByteData.sublistView(
      _bytes,
      _offset,
      _offset + 4,
    ).getFloat32(0, Endian.little);
    _offset += 4;
    return value;
  }

  void _need(int count) {
    if (count > _end - _offset) throw _damaged;
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        _need(8);
        _offset += 8;
      case 2:
        // Read first: the length moves the offset past itself.
        final length = _length();
        _offset += length;
      case 5:
        _need(4);
        _offset += 4;
      default:
        throw _damaged;
    }
  }
}
