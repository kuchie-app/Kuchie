// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

RegExp _pattern(String source) => RegExp(source, unicode: true);

/// 13, 13.5, 13,5 and 1,044; not the start of a date or a version.
const _number = r'(\d{1,3}(?:,\d{3})+|\d+)(?:[.,](\d{1,2}))?(?![.,]?\d)';

const _special =
    r'(?:(?<!\p{L})(?:extra|ekstra|special|spesial|especial|spécial|omake|'
    r'bonus|side ?stor(?:y|ies)|gaiden|spin-?off|prologue|epilogue|interlude|'
    r'экстра)s?(?!\p{L})|番外|外伝|外传|外傳|特別|特别|おまけ|특별|외전|번외)';

/// Volumes and seasons, whose numbers are not the chapter's.
final _volume = _pattern(
  r'(?<!\p{L})(?:volume|vol|v|season|s|book|tome|tomo|tom|том|tập|musim|시즌)'
  r'[\s.:#_]*\d+(?:\.\d+)?(?!\d)'
  r'|\d+(?:st|nd|rd|th) season'
  r'|第?\s*\d+\s*[巻卷季部]|\d+\s*권',
);

/// What comes before a chapter's number, the surest first.
final _markers = [
  _pattern(
    r'(?:(?<!\p{L})(?:chapter|chap|ch|episode|eps|ep|bab|capítulo|capitulo|'
    r'capitolo|cap|chapitre|kapitel|rozdział|bölüm|глава|гл|chương)'
    r'|ตอนที่|ตอน|الفصل)(?:-|[\s.:#_]*(?:-\s+)?)'
    '$_number',
  ),
  _pattern('(?<!\\p{L})c\\.?$_number|#\\s*$_number'),
  _pattern('(?<![\\d.,])$_number\\s*[話话화]'),
  _pattern('[第제]\\s*$_number\\s*[回章장]'),
];

/// A number the name opens with, and then ends or goes on to a title.
final _opening = _pattern(
  '^[\\s\\[\\]().:,_-]*$_number(?=[a-i]?\\s*(?:\$|[-–—:.|(\\[]))',
);

final _range = _pattern(r'^[-–~/&+]\d');
final _specialAfter = _pattern(
  '^\\s*[-(\\[]?\\s*$_special\\s*#?\\d*\\s*[)\\]]?\\s*\$',
);
final _specialAnywhere = _pattern(_special);
final _unnumberedPart = _pattern(r'^\s*[-(\[]?\s*[前中後后][編篇编]');
final _part = _pattern(
  r'^\s*[-:,(\[]*\s*(?:part|pt)[\s.]*(\d+)'
  r'|^\s*[(\[]\s*(\d)(?:\s*/\s*\d+)?\s*[)\]]',
);
final _letter = _pattern(r'^[a-i](?![\p{L}\d])');

/// The chapter number [name] gives, in any language's usual ways of writing
/// one; null when it gives none or leaves doubt, as "Extra 1" does: taken for
/// chapter 1, it would share that chapter's row and marks.
double? chapterNumberInName(String name) {
  final text = String.fromCharCodes([
    // Full-width forms as their plain ones.
    for (final rune in name.runes)
      rune >= 0xFF01 && rune <= 0xFF5E ? rune - 0xFEE0 : rune,
  ]).toLowerCase().replaceAll(_volume, ' ');
  if (!text.contains(_digit)) return null;
  RegExpMatch? match;
  for (final marker in _markers) {
    match = marker.firstMatch(text);
    if (match != null) break;
  }
  match ??= _opening.firstMatch(text);
  if (match == null ||
      text.substring(0, match.start).contains(_specialAnywhere)) {
    return null;
  }
  final after = text.substring(match.end);
  if (after.startsWith(_range) ||
      after.startsWith(_specialAfter) ||
      after.startsWith(_unnumberedPart)) {
    return null;
  }
  // The second pair is the other way a marker may be written.
  final second = match.groupCount > 2 && match[1] == null ? 2 : 0;
  final whole = match[1 + second]!.replaceAll(',', '');
  final decimals = match[2 + second];
  final letter = _letter.stringMatch(after);
  final part = _part.firstMatch(after);
  if (part == null && letter == null) {
    return double.tryParse('$whole.${decimals ?? 0}');
  }
  final place = part == null
      ? letter!.codeUnitAt(0) - 0x60
      : int.tryParse(part[1] ?? part[2]!) ?? 0;
  if (decimals != null || place < 1 || place > 9) return null;
  return double.tryParse('$whole.$place');
}

final _digit = RegExp(r'\d');
