// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:typed_data';

/// The system's text encodings.
abstract interface class TextDecoder {
  /// [bytes] read as [charset], an IANA name; null when they aren't valid
  /// in it or the system doesn't know it.
  Future<String?> decode(Uint8List bytes, String charset);
}

/// Encodings of files from before UTF-8, most telling first.
const _legacy = [
  'shift_jis',
  'euc-jp',
  'gb18030',
  'big5',
  'euc-kr',
  'windows-1251',
  'koi8-r',
  'windows-1252',
];

/// The text of a file, whatever it was saved in. Only a file without a mark
/// that isn't UTF-8 needs [decoder]; its start then tells the encoding.
Future<String> decodeTextFile(Uint8List bytes, TextDecoder decoder) async {
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    return utf8.decode(Uint8List.sublistView(bytes, 3), allowMalformed: true);
  }
  if (bytes.length >= 2) {
    final mark = bytes[0] << 8 | bytes[1];
    if (mark == 0xfffe || mark == 0xfeff) {
      final units = Uint16List((bytes.length - 2) ~/ 2);
      final data = ByteData.sublistView(bytes, 2);
      final order = mark == 0xfffe ? Endian.little : Endian.big;
      for (var i = 0; i < units.length; i++) {
        units[i] = data.getUint16(i * 2, order);
      }
      return String.fromCharCodes(units);
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // Older than UTF-8, or damaged.
  }
  if (declaredCharset(bytes) case final declared?) {
    if (await decoder.decode(bytes, declared) case final text?) return text;
  }
  if (await guessCharset(bytes, decoder) case final charset?) {
    if (await decoder.decode(bytes, charset) case final text?) return text;
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// The encoding an XML or HTML file names in its first lines.
String? declaredCharset(Uint8List bytes) {
  final head = latin1.decode(
    Uint8List.sublistView(bytes, 0, bytes.length < 2048 ? bytes.length : 2048),
  );
  final match = RegExp(
    r'''(?:encoding\s*=\s*["']|charset\s*=\s*["']?)([A-Za-z0-9_.:-]+)''',
    caseSensitive: false,
  ).firstMatch(head);
  final name = match?.group(1)?.toLowerCase();
  return name == null || name.startsWith('utf') ? null : name;
}

/// The encoding whose reading of the file's start looks most like language.
Future<String?> guessCharset(Uint8List bytes, TextDecoder decoder) async {
  var end = bytes.length;
  if (end > 32 * 1024) {
    // Cut after a line, never inside a character.
    end = 32 * 1024;
    while (end > 1024 && bytes[end - 1] != 10) {
      end--;
    }
  }
  final sample = Uint8List.sublistView(bytes, 0, end);
  if (_isJis(sample)) return 'iso-2022-jp';
  String? best;
  var bestScore = double.negativeInfinity;
  for (final charset in _legacy) {
    final text = await decoder.decode(sample, charset);
    if (text == null) continue;
    final score = readability(text, charset);
    if (score > bestScore) {
      best = charset;
      bestScore = score;
    }
  }
  return best;
}

bool _isJis(Uint8List bytes) {
  for (var i = 0; i + 2 < bytes.length; i++) {
    if (bytes[i] == 27 &&
        (bytes[i + 1] == 0x24 && (bytes[i + 2] | 2) == 0x42 ||
            bytes[i + 1] == 0x28 && bytes[i + 2] == 0x4a)) {
      return true;
    }
  }
  return false;
}

// The commonest characters of written Chinese; text in the wrong encoding
// has almost none of them.
final _simplified = '的一是不了在人有我他这个们中来上大为和国地到以说时要就出会可也你对生能而子那得于着下自之'.runes
    .toSet();
final _traditional = '的一是不了在人有我他這個們中來上大為和國地到以說時要就出會可也你對生能而子那得於著下自之'.runes
    .toSet();

/// How much [text] looks like the language [charset] was made for, per
/// character that isn't ASCII.
double readability(String text, String charset) {
  var others = 0;
  var good = 0.0;
  var previous = 0;
  final runes = text.runes.toList();
  bool latin(int rune) => (rune | 32) >= 0x61 && (rune | 32) <= 0x7a;
  for (final (index, rune) in runes.indexed) {
    if (rune < 0x80) {
      previous = rune;
      continue;
    }
    others++;
    final kana = rune >= 0x3041 && rune <= 0x30fe;
    final han = rune >= 0x4e00 && rune <= 0x9fff;
    final hangul = rune >= 0xac00 && rune <= 0xd7a3;
    final punctuation =
        rune >= 0x3000 && rune <= 0x3011 || rune >= 0xff01 && rune <= 0xff1f;
    final cyrillic = rune >= 0x400 && rune <= 0x45f;
    if ((kana || han || hangul || cyrillic) &&
        (latin(previous) ||
            index + 1 < runes.length && latin(runes[index + 1]))) {
      // One such character inside a Latin word is an accent misread.
      good -= 0.5;
    } else if (rune == 0xfffd ||
        rune >= 0xe000 && rune <= 0xf8ff ||
        rune < 0xa0) {
      good -= 3;
    } else if (punctuation) {
      good += 0.5;
    } else {
      good += switch (charset) {
        'shift_jis' || 'euc-jp' =>
          kana
              ? 1.0
              : han
              ? 0.35
              // Half-width kana: any high byte is one in Shift-JIS.
              : rune >= 0xff61 && rune <= 0xff9f
              ? -0.5
              : 0,
        'gb18030' =>
          _simplified.contains(rune)
              ? 2.0
              : han
              ? 0.3
              : -0.2,
        'big5' =>
          _traditional.contains(rune)
              ? 2.0
              : han
              ? 0.3
              : -0.2,
        'euc-kr' =>
          hangul
              ? 0.9
              : han
              ? -0.2
              : 0,
        'windows-1251' || 'koi8-r' => _cyrillic(rune, previous),
        _ =>
          // Accented letters stand alone among plain ones.
          rune >= 0xc0 && rune <= 0xff && rune != 0xd7 && rune != 0xf7
              ? (previous < 0x80 ? 0.55 : -0.4)
              : 0.1,
      };
    }
    previous = rune;
  }
  return others == 0 ? 0 : good / others;
}

/// Small letters are the rule; a capital after a small one means the two
/// Cyrillic encodings are mixed up.
double _cyrillic(int rune, int previous) {
  final small = rune >= 0x430 && rune <= 0x45f;
  final capital = rune >= 0x400 && rune <= 0x42f;
  if (small) return 0.9;
  if (!capital) return rune < 0x100 ? -0.2 : 0;
  final afterSmall = previous >= 0x430 && previous <= 0x45f;
  return afterSmall ? -1 : 0.2;
}
