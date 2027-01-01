// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

/// Reads comic archives (ZIP, RAR, 7z, TAR) through libarchive.
@DefaultAsset('package:kuchie_archive/kuchie_archive.dart')
library;

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

final class _Reader extends Opaque {}

@Native<Pointer<_Reader> Function(Pointer<Utf8>, Pointer<Int32>)>(
  symbol: 'ka_open',
)
external Pointer<_Reader> _open(Pointer<Utf8> path, Pointer<Int32> result);

@Native<Int32 Function(Pointer<_Reader>)>(symbol: 'ka_next')
external int _next(Pointer<_Reader> reader);

@Native<Pointer<Uint8> Function(Pointer<_Reader>)>(symbol: 'ka_name')
external Pointer<Uint8> _name(Pointer<_Reader> reader);

@Native<Int64 Function(Pointer<_Reader>)>(symbol: 'ka_size')
external int _size(Pointer<_Reader> reader);

@Native<Int32 Function(Pointer<_Reader>)>(symbol: 'ka_is_file')
external int _isFile(Pointer<_Reader> reader);

@Native<Int32 Function(Pointer<_Reader>)>(symbol: 'ka_is_locked')
external int _isLocked(Pointer<_Reader> reader);

@Native<Int64 Function(Pointer<_Reader>, Pointer<Utf8>, Int64)>(
  symbol: 'ka_write',
)
external int _write(Pointer<_Reader> reader, Pointer<Utf8> path, int limit);

@Native<Void Function(Pointer<_Reader>)>(symbol: 'ka_close')
external void _close(Pointer<_Reader> reader);

/// Why an archive can't be read.
enum ArchiveProblem {
  /// Broken or cut short.
  damaged(-1),

  /// It needs a password.
  locked(-2),

  /// A kind of compression this build can't open, such as a solid RAR 4.
  unsupported(-3),

  /// An entry is larger than the caller allows.
  tooLarge(-4),

  /// The page could not be written: the device is full.
  disk(-5),

  /// Not an archive.
  unknownFormat(-6);

  const ArchiveProblem(this._code);

  final int _code;

  static ArchiveProblem _of(int code) =>
      values.firstWhere((value) => value._code == code, orElse: () => damaged);
}

class ArchiveReadException implements Exception {
  const ArchiveReadException(this.problem);

  final ArchiveProblem problem;

  @override
  String toString() => 'ArchiveReadException: ${problem.name}';
}

/// One entry, as [ArchiveReader.moveNext] reached it.
typedef ArchiveEntry = ({
  String name,

  /// Bytes, or null when the archive doesn't say.
  int? size,

  /// False for folders and links.
  bool isFile,

  /// Its content needs a password.
  bool locked,
});

/// Walks an archive once, front to back: a solid RAR or 7z can't be read in
/// any other order. Every call blocks, so use it off the UI isolate.
class ArchiveReader {
  ArchiveReader._(this._reader);

  factory ArchiveReader.open(String path) => using((arena) {
    final result = arena<Int32>();
    final reader = _open(path.toNativeUtf8(allocator: arena), result);
    if (reader == nullptr) {
      throw ArchiveReadException(ArchiveProblem._of(result.value));
    }
    return ArchiveReader._(reader);
  });

  Pointer<_Reader> _reader;

  ArchiveEntry get current => _current!;
  ArchiveEntry? _current;

  /// Goes to the next entry; false at the end.
  bool moveNext() {
    final result = _next(_reader);
    if (result < 0) throw ArchiveReadException(ArchiveProblem._of(result));
    if (result == 0) {
      _current = null;
      return false;
    }
    final size = _size(_reader);
    _current = (
      name: _readName(_name(_reader)),
      size: size < 0 ? null : size,
      isFile: _isFile(_reader) != 0,
      locked: _isLocked(_reader) != 0,
    );
    return true;
  }

  /// Writes the current entry to [path] and returns its size. After a
  /// failure the file may be there, incomplete.
  int writeTo(String path, {required int maxBytes}) => using((arena) {
    final result = _write(
      _reader,
      path.toNativeUtf8(allocator: arena),
      maxBytes,
    );
    if (result < 0) throw ArchiveReadException(ArchiveProblem._of(result));
    return result;
  });

  void close() {
    if (_reader == nullptr) return;
    _close(_reader);
    _reader = nullptr;
  }

  /// Old archives keep names in the encoding of the computer that made them;
  /// each byte then stands for itself, so names still differ and sort.
  static String _readName(Pointer<Uint8> name) {
    if (name == nullptr) return '';
    var length = 0;
    while (name[length] != 0) {
      length++;
    }
    final bytes = name.asTypedList(length);
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }
}
