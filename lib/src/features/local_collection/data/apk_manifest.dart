import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:archive/archive.dart' hide ZLibDecoder;

/// What an APK's `AndroidManifest.xml` says about itself, read without
/// running any of its code. [metaData] holds the values of its `meta-data`
/// entries, numbers as text.
typedef ApkManifest = ({
  String packageName,
  String versionName,
  String? label,
  Map<String, String> metaData,
});

const _maxManifestBytes = 1024 * 1024;

/// Reads the manifest of [apk]; anything that is not an APK with a readable
/// one throws a [FormatException].
ApkManifest readApkManifest(Uint8List apk) {
  try {
    String? packageName;
    String? versionName;
    String? label;
    final metaData = <String, String>{};
    _BinaryXml(_manifestBytes(apk)).forEachElement((tag, attributes) {
      switch (tag) {
        case 'manifest':
          packageName ??= attributes['package'];
          versionName ??= attributes['versionName'];
        case 'application':
          label ??= attributes['label'];
        case 'meta-data':
          if (attributes case {
            'name': final String name,
            'value': final String value,
          }) {
            metaData[name] = value;
          }
      }
    });
    return (
      packageName: packageName ?? '',
      versionName: versionName ?? '',
      label: label,
      metaData: metaData,
    );
  } on ArgumentError {
    // An offset or length pointed outside the file.
    throw const FormatException('The APK manifest is malformed.');
  }
}

Uint8List _manifestBytes(Uint8List apk) {
  final directory = ZipDirectory()..read(InputMemoryStream(apk));
  final entries = directory.fileHeaders.where(
    (header) => header.filename == 'AndroidManifest.xml',
  );
  final file = entries.length == 1 ? entries.single.file : null;
  if (file == null) {
    throw const FormatException('The file is not an APK archive.');
  }
  final raw = file.getRawContent();
  return switch (entries.single.compressionMethod) {
    0 => raw,
    8 => _inflate(raw),
    _ => throw const FormatException('The APK manifest is malformed.'),
  };
}

Uint8List _inflate(Uint8List raw) {
  final sink = _ManifestSink();
  ZLibDecoder(raw: true).startChunkedConversion(sink)
    ..add(raw)
    ..close();
  return sink.bytes.takeBytes();
}

/// Stops a manifest that expands too far.
class _ManifestSink implements Sink<List<int>> {
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > _maxManifestBytes) {
      throw const FormatException('The APK manifest is too large.');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}

/// Android's compiled XML: a string pool, then one chunk per tag.
class _BinaryXml {
  _BinaryXml(this._bytes) : _data = ByteData.sublistView(_bytes);

  final Uint8List _bytes;
  final ByteData _data;
  int? _pool;

  static const _xml = 0x0003;
  static const _stringPool = 0x0001;
  static const _startElement = 0x0102;

  int _u16(int offset) => _data.getUint16(offset, Endian.little);
  int _u32(int offset) => _data.getUint32(offset, Endian.little);

  void forEachElement(
    void Function(String tag, Map<String, String> attributes) read,
  ) {
    if (_u16(0) != _xml) {
      throw const FormatException('The APK manifest is malformed.');
    }
    var offset = _u16(2);
    while (offset < _bytes.length) {
      final size = _u32(offset + 4);
      if (size < 8 || size > _bytes.length - offset) {
        throw const FormatException('The APK manifest is malformed.');
      }
      switch (_u16(offset)) {
        case _stringPool:
          _pool ??= offset;
        case _startElement:
          // The tag's own fields follow a header that gives its line.
          final tag = offset + _u16(offset + 2);
          final attributes = <String, String>{};
          for (var i = 0; i < _u16(tag + 12); i++) {
            final at = tag + _u16(tag + 8) + i * _u16(tag + 10);
            final name = _string(_u32(at + 4));
            final value = _value(at);
            if (name != null && value != null) attributes[name] = value;
          }
          read(_string(_u32(tag + 4)) ?? '', attributes);
      }
      offset += size;
    }
  }

  /// Text or a whole number; null for what lives in the APK's resources.
  String? _value(int attribute) => switch (_bytes[attribute + 15]) {
    0x03 => _string(_u32(attribute + 16)),
    0x10 || 0x11 => '${_data.getInt32(attribute + 16, Endian.little)}',
    _ => null,
  };

  String? _string(int index) {
    final pool = _pool;
    if (pool == null || index >= _u32(pool + 8)) return null;
    final utf8Text = _u32(pool + 16) & 0x100 != 0;
    var at = pool + _u32(pool + 20) + _u32(pool + _u16(pool + 2) + index * 4);
    if (utf8Text) {
      // The length in characters, then in bytes; either may take two bytes.
      at += _bytes[at] & 0x80 != 0 ? 2 : 1;
      var length = _bytes[at++];
      if (length & 0x80 != 0) length = (length & 0x7f) << 8 | _bytes[at++];
      return utf8.decode(Uint8List.sublistView(_bytes, at, at + length));
    }
    var length = _u16(at);
    at += 2;
    if (length & 0x8000 != 0) {
      length = (length & 0x7fff) << 16 | _u16(at);
      at += 2;
    }
    return String.fromCharCodes([
      for (var i = 0; i < length; i++) _u16(at + i * 2),
    ]);
  }
}
