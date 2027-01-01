// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputFileStream, ZipDirectory;
import 'package:xml/xml.dart';

import 'file_kind.dart';

typedef _Entry = ({int offset, int packed, int size, bool deflated});

/// Reads single entries of the ZIP a book is, without unpacking the rest.
class ZipBook {
  ZipBook._(this.path, this._entries);

  final String path;
  final Map<String, _Entry> _entries;

  /// Blocks: [open] is for the UI isolate.
  factory ZipBook.openSync(String path) {
    final input = InputFileStream(path);
    try {
      final directory = ZipDirectory()..read(input);
      final entries = <String, _Entry>{};
      for (final header in directory.fileHeaders) {
        final deflated = header.compressionMethod == 8;
        if (header.filename.endsWith('/') ||
            !deflated && header.compressionMethod != 0 ||
            header.generalPurposeBitFlag & 1 != 0) {
          continue;
        }
        entries[header.filename.replaceAll(r'\', '/')] = (
          offset: header.localHeaderOffset,
          packed: header.compressedSize,
          size: header.uncompressedSize,
          deflated: deflated,
        );
      }
      return ZipBook._(path, entries);
    } on Object {
      // The package throws several kinds of errors for a broken directory.
      throw const ImportException(ImportProblem.damaged);
    } finally {
      input.closeSync();
    }
  }

  Iterable<String> get names => _entries.keys;

  bool contains(String name) => _entries.containsKey(name);

  int sizeOf(String name) => _entries[name]?.size ?? 0;

  /// The entry [name], or null when there is none or it is over [max].
  Uint8List? read(String name, {int max = 64 * 1024 * 1024}) {
    final entry = _entries[name];
    if (entry == null || entry.size > max || entry.packed > max) return null;
    final file = File(path).openSync();
    try {
      // The local header repeats the name, with an extra field of its own.
      file.setPositionSync(entry.offset);
      final header = file.readSync(30);
      if (header.length < 30 || header[0] != 0x50 || header[1] != 0x4b) {
        throw const ImportException(ImportProblem.damaged);
      }
      final data = ByteData.sublistView(header);
      file.setPositionSync(
        entry.offset +
            30 +
            data.getUint16(26, Endian.little) +
            data.getUint16(28, Endian.little),
      );
      final packed = file.readSync(entry.packed);
      if (packed.length != entry.packed) {
        throw const ImportException(ImportProblem.damaged);
      }
      return entry.deflated ? _inflate(packed, max) : packed;
    } finally {
      file.closeSync();
    }
  }

  String? readText(String name, {int max = 16 * 1024 * 1024}) =>
      switch (read(name, max: max)) {
        final bytes? =>
          utf8.decode(bytes, allowMalformed: true).replaceFirst('\ufeff', ''),
        null => null,
      };

  /// The entry [name] as XML; null when it is missing or not XML.
  XmlDocument? readXml(String name) {
    final text = readText(name);
    if (text == null) return null;
    try {
      return XmlDocument.parse(text);
    } on XmlException {
      return null;
    }
  }

  static Uint8List _inflate(Uint8List packed, int max) {
    final output = BytesBuilder(copy: false);
    final sink = ZLibDecoder(
      raw: true,
    ).startChunkedConversion(_LimitedSink(output, max));
    try {
      sink
        ..add(packed)
        ..close();
    } on FormatException {
      throw const ImportException(ImportProblem.damaged);
    }
    return output.takeBytes();
  }
}

/// Stops an entry that unpacks to more than it declared.
class _LimitedSink implements Sink<List<int>> {
  _LimitedSink(this._output, this._max);

  final BytesBuilder _output;
  final int _max;

  @override
  void add(List<int> data) {
    if (_output.length + data.length > _max) {
      throw const ImportException(ImportProblem.tooLarge);
    }
    _output.add(data);
  }

  @override
  void close() {}
}
