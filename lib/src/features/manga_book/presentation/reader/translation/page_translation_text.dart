// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;
import 'dart:ui';

/// A piece of text Vision read on a page: a line, or on iOS 26 a whole
/// paragraph. [rect] is normalized to the page, origin top left.
class TextBlock {
  const TextBlock(
    this.text,
    this.rect, {
    this.letters = const [],
    this.letterSize,
    this.symbols = const [],
    this.vertical,
  });

  final String text;
  final Rect rect;

  /// The words' own boxes (normalized), when the reader gives them: clean
  /// translation erases inside these only.
  final List<Rect> letters;

  /// Each character and its box (normalized), when the reader gives them.
  final List<(String, Rect)> symbols;

  /// Set in columns; null leaves it to the block's shape.
  final bool? vertical;

  /// How tall one letter is (for columns, how wide), as a share of the
  /// page's height; null when the reader does not say.
  final double? letterSize;
}

/// One speech bubble or caption: its text in reading order and the box it
/// covers (normalized). [vertical] is for columns of CJK text.
class TextBubble {
  const TextBubble({
    required this.text,
    required this.rect,
    required this.vertical,
    this.area,
    this.fill,
    this.letters = const [],
    this.letterSize,
    this.letterWidth,
    this.caps = false,
  });

  final String text;
  final Rect rect;
  final bool vertical;

  /// The words' boxes (normalized), for clean translation; empty when the
  /// reader gave lines only.
  final List<Rect> letters;

  /// One letter's height as a share of the page's height, or null.
  final double? letterSize;

  /// The original's letters' width, space between them included, as a share
  /// of the page's width: how narrow its font is. Set on translation; null
  /// for columns, Japanese, Chinese and Korean, or with no word boxes.
  final double? letterWidth;

  /// The original was written in capitals, so its translation is too.
  final bool caps;

  /// The empty inside of the speech bubble around [rect] (normalized), where
  /// the translation has room; null when the page was not looked at.
  final Rect? area;

  /// The bubble's background colour (ARGB), to paint over the original text.
  final int? fill;

  TextBubble copyWith({
    String? text,
    Rect? area,
    int? fill,
    bool? caps,
    double? letterWidth,
  }) => TextBubble(
    text: text ?? this.text,
    rect: rect,
    vertical: vertical,
    area: area ?? this.area,
    fill: fill ?? this.fill,
    letters: letters,
    letterSize: letterSize,
    letterWidth: letterWidth ?? this.letterWidth,
    caps: caps ?? this.caps,
  );

  /// This bubble holding [translation] of its text.
  TextBubble translated(String translation) => copyWith(
    text: translation,
    caps: writtenInCapitals(text),
    letterWidth: _letterWidth(),
  );

  /// The words' boxes shared out over the letters they hold.
  double? _letterWidth() {
    if (vertical || letters.isEmpty || isCjk(text)) return null;
    final count = text.replaceAll(RegExp(r'\s'), '').runes.length;
    if (count < 2) return null;
    return letters.fold(0.0, (sum, r) => sum + r.width) / count;
  }

  Map<String, Object> toJson() => {
    't': text,
    'r': _rectJson(rect),
    'v': vertical,
    if (area case final area?) 'a': _rectJson(area),
    'f': ?fill,
    if (letters.isNotEmpty) 'g': [for (final l in letters) _rectJson(l)],
    's': ?letterSize,
    'l': ?letterWidth,
    if (caps) 'c': true,
  };

  static List<double> _rectJson(Rect r) => [r.left, r.top, r.width, r.height];

  static Rect? _rectFrom(Object? r) {
    if (r is! List || r.length != 4) return null;
    final values = [
      for (final v in r)
        if (v is num) v.toDouble(),
    ];
    if (values.length != 4) return null;
    return Rect.fromLTWH(values[0], values[1], values[2], values[3]);
  }

  static TextBubble? fromJson(Object? json) {
    if (json is! Map) return null;
    final text = json['t'];
    final rect = _rectFrom(json['r']);
    if (text is! String || rect == null) return null;
    final fill = json['f'];
    final letters = json['g'];
    final size = json['s'], width = json['l'];
    return TextBubble(
      text: text,
      rect: rect,
      vertical: json['v'] == true,
      area: _rectFrom(json['a']),
      fill: fill is int ? fill : null,
      letters: [
        if (letters is List)
          for (final l in letters) ?_rectFrom(l),
      ],
      letterSize: size is num ? size.toDouble() : null,
      letterWidth: width is num ? width.toDouble() : null,
      caps: json['c'] == true,
    );
  }
}

/// Whether [text] has more capital letters than small ones.
bool writtenInCapitals(String text) {
  var upper = 0, lower = 0;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    final up = char.toUpperCase(), low = char.toLowerCase();
    if (up == low) continue;
    if (char == up) {
      upper++;
    } else {
      lower++;
    }
  }
  return upper > lower;
}

final _kana = RegExp(r'[぀-ヿㇰ-ㇿｦ-ﾟ]');
final _hangul = RegExp(r'[ᄀ-ᇿ㄰-㆏가-힯]');
final _han = RegExp(r'[㐀-䶿一-鿿豈-﫿]');
final _letter = RegExp(r'\p{L}', unicode: true);

/// Whether [text] is written in a script without spaces between words.
bool isCjk(String text) =>
    _kana.hasMatch(text) || _han.hasMatch(text) || _hangul.hasMatch(text);

/// [bubbles] without the sound effects left in another script: a few
/// letters of kana on an English page ("ドン", "ギョッ"), of Latin on a
/// Japanese one, or of Thai OCR made of drawn lines ("ภา"). Scanlators
/// leave those drawn as they are; translated they read as nonsense ("ギョ"
/// came out as "IKAN", fish). A longer text in the other script is still
/// translated. Latin noises with no vowel ("TCH...!", "HMPH", "PSST") are
/// left too: "TCH" came out as "LIHAT".
List<TextBubble> leaveSoundEffects(List<TextBubble> bubbles) {
  int letters(String text) => text
      .replaceAll(RegExp(r'[\s\p{P}\p{S}\p{N}]', unicode: true), '')
      .runes
      .length;
  final counts = <String, int>{};
  for (final b in bubbles) {
    if (_script(b.text) case final script?) {
      counts[script] = (counts[script] ?? 0) + letters(b.text);
    }
  }
  final ranked = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  // No script ahead of the others: every bubble is kept.
  final page =
      ranked.isEmpty ||
          (ranked.length > 1 && ranked[0].value == ranked[1].value)
      ? null
      : ranked.first.key;
  return [
    for (final b in bubbles)
      if (!_noise(b.text) &&
          (page == null || _script(b.text) == page || letters(b.text) > 4))
        b,
  ];
}

final _scripts = {
  'latin': RegExp(r'\p{Script=Latin}', unicode: true),
  'cyrillic': RegExp(r'\p{Script=Cyrillic}', unicode: true),
  'greek': RegExp(r'\p{Script=Greek}', unicode: true),
  'thai': RegExp(r'\p{Script=Thai}', unicode: true),
  'arabic': RegExp(r'\p{Script=Arabic}', unicode: true),
  'hebrew': RegExp(r'\p{Script=Hebrew}', unicode: true),
  'devanagari': RegExp(r'\p{Script=Devanagari}', unicode: true),
};

/// The script most of [text]'s letters are in; kana, han and hangul count
/// as one. Null for no letters.
String? _script(String text) {
  final counts = <String, int>{};
  for (final rune in text.runes) {
    final c = String.fromCharCode(rune);
    if (!_letter.hasMatch(c)) continue;
    final script = isCjk(c)
        ? 'cjk'
        : _scripts.entries
              .firstWhere(
                (e) => e.value.hasMatch(c),
                orElse: () => MapEntry('other', _letter),
              )
              .key;
    counts[script] = (counts[script] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;
  return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

/// Whether [text] is only Latin words with no vowel, short ones: a noise
/// such as "TCH", "HMM" or "PSST", not a word.
bool _noise(String text) {
  final words = text
      .split(RegExp(r'[\s\p{P}\p{S}\p{N}]+', unicode: true))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty || words.length > 3) return false;
  return words.every(
    (w) =>
        w.length <= 6 &&
        RegExp(r'^[A-Za-z]+$').hasMatch(w) &&
        !RegExp('[aeiouyAEIOUY]').hasMatch(w),
  );
}

bool _spaceless(String text) => _kana.hasMatch(text) || _han.hasMatch(text);

/// Groups [blocks] into bubbles. With [paragraphs] each block already is a
/// bubble; otherwise lines that sit close together are merged.
/// [aspect] is the page's width / height, to measure in real proportions.
List<TextBubble> groupBubbles(
  List<TextBlock> blocks, {
  required double aspect,
  required bool paragraphs,
}) {
  final usable = [
    for (final block in blocks)
      if (_worthTranslating(block.text))
        paragraphs
            ? TextBlock(
                block.text.replaceAll(RegExp(r'\s*\n\s*'), _join(block.text)),
                block.rect,
                letters: block.letters,
                letterSize: block.letterSize,
                vertical: block.vertical,
              )
            : block,
  ];
  // Paragraphs are already whole bubbles, except vertical text: one
  // caption's columns often come back as a paragraph each, and translated
  // apart they read as broken sentences that crowd each other.
  bool join(TextBlock a, TextBlock b) =>
      (!paragraphs ||
          (_verticalBlock(a, aspect) && _verticalBlock(b, aspect))) &&
      _belongTogether(a, b, aspect);

  // Union-find over lines: two lines belong together when they overlap
  // across the reading direction and the gap between them is under about
  // one line's thickness.
  final parent = List<int>.generate(usable.length, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (var i = 0; i < usable.length; i++) {
    for (var j = i + 1; j < usable.length; j++) {
      if (join(usable[i], usable[j])) {
        parent[find(i)] = find(j);
      }
    }
  }
  final groups = <int, List<TextBlock>>{};
  for (var i = 0; i < usable.length; i++) {
    (groups[find(i)] ??= []).add(usable[i]);
  }

  final bubbles = <TextBubble>[];
  for (final lines in groups.values) {
    final vertical = lines.every((l) => _verticalBlock(l, aspect));
    if (vertical) {
      // Columns read right to left.
      lines.sort((a, b) => b.rect.center.dx.compareTo(a.rect.center.dx));
    } else {
      lines.sort((a, b) => a.rect.top.compareTo(b.rect.top));
    }
    final rect = lines
        .map((l) => l.rect)
        .reduce((a, b) => a.expandToInclude(b));
    // Letter size: what the reader measured, else a line's thickness (a
    // paragraph of several lines says nothing, and the native side
    // measures it from the pixels).
    final sizes = [
      for (final l in lines)
        if (l.letterSize case final size?)
          size
        else if (!paragraphs)
          vertical ? l.rect.width * aspect : l.rect.height,
    ]..sort();
    bubbles.add(
      TextBubble(
        text: joinLines([for (final l in lines) l.text]),
        rect: rect,
        vertical: vertical,
        letters: [
          for (final l in lines)
            if (l.letters.isEmpty) l.rect else ...l.letters,
        ],
        letterSize: sizes.isEmpty ? null : sizes[sizes.length ~/ 2],
      ),
    );
  }
  // Paragraphs keep the order they were read in.
  if (!paragraphs) bubbles.sort(_readingOrder);
  return bubbles;
}

int _readingOrder(TextBubble a, TextBubble b) {
  final rows = (a.rect.top - b.rect.top).abs() < 0.02;
  if (!rows) return a.rect.top.compareTo(b.rect.top);
  return a.rect.left.compareTo(b.rect.left);
}

String _join(String text) => _spaceless(text) ? '' : ' ';

/// The pieces of [text] a line may not break inside: its words, with a word
/// joined by a hyphen ("bersih-bersih", "Kurose-kun") in two, as a line may
/// break after the hyphen. A stutter ("T-Tuan") stays whole.
List<String> lineUnits(String text) => [
  for (final word in text.split(RegExp(r'\s+')))
    if (word.isNotEmpty) ...word.split(_afterHyphen),
];

final _afterHyphen = RegExp(r'(?<=\p{L}{2}-)(?=\p{L}{2})', unicode: true);

/// [lines] as one text: with a space between them, none in Japanese or
/// Chinese, and a word broken by a hyphen made whole again.
String joinLines(List<String> lines) {
  final out = StringBuffer();
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (out.isEmpty) {
      out.write(line);
      continue;
    }
    final soFar = out.toString();
    if (_spaceless(line) || _spaceless(soFar[soFar.length - 1])) {
      out.write(line);
    } else if (soFar.endsWith('-') &&
        line.isNotEmpty &&
        line[0].toLowerCase() == line[0] &&
        line[0].toUpperCase() != line[0]) {
      // A word broken over two lines.
      final joined = soFar.substring(0, soFar.length - 1) + line;
      out
        ..clear()
        ..write(joined);
    } else {
      out
        ..write(' ')
        ..write(line);
    }
  }
  return out.toString();
}

bool _verticalBlock(TextBlock block, double aspect) =>
    block.vertical ?? _isVertical(block.rect, aspect, block.text);

/// Rebuilds CJK set in columns that the reader took row by row: a cover
/// title in two columns comes back as rows of two characters, in the wrong
/// order and with lone characters left over. Characters close together
/// become one block read column by column (Korean left to right, Japanese
/// and Chinese right to left), its letters the whole columns, so one the
/// reader missed is erased too. [aspect] is the page's width / height.
List<TextBlock> rebuildCjkColumns(List<TextBlock> blocks, double aspect) {
  bool allCjk(TextBlock b) =>
      b.symbols.isNotEmpty && b.symbols.every((s) => isCjk(s.$1));
  // In units of the page's height.
  Rect real(Rect r) =>
      Rect.fromLTRB(r.left * aspect, r.top, r.right * aspect, r.bottom);
  double size(TextBlock b) {
    final sides = [
      for (final s in b.symbols) math.max(real(s.$2).width, real(s.$2).height),
    ]..sort();
    return sides[sides.length ~/ 2];
  }

  final candidates = [
    for (var i = 0; i < blocks.length; i++)
      if (allCjk(blocks[i])) i,
  ];
  if (candidates.length < 2 &&
      candidates.every((i) => blocks[i].symbols.length < 3)) {
    return blocks;
  }
  final parent = {for (final i in candidates) i: i};
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]!]!;
      i = parent[i]!;
    }
    return i;
  }

  for (final i in candidates) {
    for (final j in candidates) {
      if (j <= i) continue;
      final a = real(blocks[i].rect), b = real(blocks[j].rect);
      final letter = math.max(size(blocks[i]), size(blocks[j]));
      // A missed character leaves a hole of one letter in a column.
      final gapY = math.max(a.top, b.top) - math.min(a.bottom, b.bottom);
      final gapX = math.max(a.left, b.left) - math.min(a.right, b.right);
      final overlapX = math.min(a.right, b.right) - math.max(a.left, b.left);
      final overlapY = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
      final stacked =
          gapY < letter * 1.6 && overlapX > 0.3 * math.min(a.width, b.width);
      final sideBySide =
          gapX < letter * 0.9 && overlapY > 0.3 * math.min(a.height, b.height);
      if (stacked || sideBySide) parent[find(i)] = find(j);
    }
  }
  final groups = <int, List<int>>{};
  for (final i in candidates) {
    (groups[find(i)] ??= []).add(i);
  }

  final replaced = <int, TextBlock?>{};
  for (final members in groups.values) {
    final chars = [for (final i in members) ...blocks[i].symbols];
    if (chars.length < 3) continue;
    final widths = [for (final c in chars) real(c.$2).width]..sort();
    final width = widths[widths.length ~/ 2];
    chars.sort((a, b) => a.$2.center.dx.compareTo(b.$2.center.dx));
    final columns = <List<(String, Rect)>>[
      [chars.first],
    ];
    for (final c in chars.skip(1)) {
      final last = columns.last.last;
      if ((c.$2.center.dx - last.$2.center.dx) * aspect > width * 0.6) {
        columns.add([c]);
      } else {
        columns.last.add(c);
      }
    }
    if (chars.length / columns.length < 2) continue;
    final hangul = chars.any((c) => _hangul.hasMatch(c.$1));
    final ordered = hangul ? columns : columns.reversed.toList();
    for (final column in ordered) {
      column.sort((a, b) => a.$2.top.compareTo(b.$2.top));
    }
    final boxes = [
      for (final column in ordered)
        column.map((c) => c.$2).reduce((a, b) => a.expandToInclude(b)),
    ];
    // Furigana: a thin column of small kana beside the kanji it reads.
    // Read as text it came before its line ("あれくろせ黒瀬くん"); it is
    // erased with the rest (its box stays) but not translated.
    final sorted = [for (final c in chars) real(c.$2).width]..sort();
    final big = sorted[sorted.length * 3 ~/ 4];
    double columnWidth(List<(String, Rect)> column) {
      final widths = [for (final c in column) real(c.$2).width]..sort();
      return widths[widths.length ~/ 2];
    }

    bool ruby(int k) {
      final column = ordered[k];
      if (hangul ||
          !column.every((c) => _kana.hasMatch(c.$1)) ||
          columnWidth(column) >= big * 0.7) {
        return false;
      }
      final own = boxes[k];
      for (final n in [k - 1, k + 1]) {
        if (n < 0 || n >= ordered.length) continue;
        final main = boxes[n];
        if (ordered[n].any((c) => _han.hasMatch(c.$1)) &&
            columnWidth(ordered[n]) >= big * 0.85 &&
            own.height < main.height &&
            own.top >= main.top - big &&
            own.bottom <= main.bottom + big) {
          return true;
        }
      }
      return false;
    }

    final read = [
      for (var k = 0; k < ordered.length; k++)
        if (!ruby(k)) ordered[k],
    ];
    final rebuilt = TextBlock(
      read.map((c) => c.map((s) => s.$1).join()).join(hangul ? ' ' : ''),
      boxes.reduce((a, b) => a.expandToInclude(b)),
      letters: boxes,
      letterSize: width,
      symbols: chars,
      vertical: true,
    );
    members.sort();
    replaced[members.first] = rebuilt;
    for (final i in members.skip(1)) {
      replaced[i] = null;
    }
  }
  if (replaced.isEmpty) return blocks;
  return [
    for (var i = 0; i < blocks.length; i++)
      if (!replaced.containsKey(i)) blocks[i] else ?replaced[i],
  ];
}

/// Joins lines Cloud Vision cut at a word gap into paragraphs set side by
/// side: "BESIDES, IT'S / STILL TOO EARLY / TO CELEBRATE." came back as
/// "BESIDES, STILL TOO", "IT'S EARLY", "TO" and "CELEBRATE.", each
/// translated alone and out of order. Blocks with words on the same row
/// about a space apart become one, read row by row. Items a wider gap
/// apart (a role and a name in credits) stay apart. [aspect] is the
/// page's width / height.
List<TextBlock> rejoinSplitLines(List<TextBlock> blocks, double aspect) {
  bool candidate(TextBlock b) =>
      b.vertical != true &&
      b.letters.isNotEmpty &&
      b.symbols.isNotEmpty &&
      (b.letterSize ?? 0) > 0 &&
      !isCjk(b.text);
  final candidates = [
    for (var i = 0; i < blocks.length; i++)
      if (candidate(blocks[i])) i,
  ];
  if (candidates.length < 2) return blocks;
  // Words of [a] and [b] on one row, a space apart.
  bool sameRow(TextBlock a, TextBlock b) {
    final sa = a.letterSize!, sb = b.letterSize!;
    final letter = math.max(sa, sb);
    if (letter > math.min(sa, sb) * 1.3) return false;
    for (final wa in a.letters) {
      for (final wb in b.letters) {
        final overlap =
            math.min(wa.bottom, wb.bottom) - math.max(wa.top, wb.top);
        if (overlap < math.min(wa.height, wb.height) * 0.6) continue;
        final gap =
            (math.max(wa.left, wb.left) - math.min(wa.right, wb.right)) *
            aspect;
        if (gap > -letter * 0.2 && gap < letter * 1.5) return true;
      }
    }
    return false;
  }

  final parent = {for (final i in candidates) i: i};
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]!]!;
      i = parent[i]!;
    }
    return i;
  }

  for (final i in candidates) {
    for (final j in candidates) {
      if (j > i && sameRow(blocks[i], blocks[j])) parent[find(i)] = find(j);
    }
  }
  final groups = <int, List<int>>{};
  for (final i in candidates) {
    (groups[find(i)] ??= []).add(i);
  }
  final replaced = <int, TextBlock?>{};
  for (final members in groups.values) {
    if (members.length < 2) continue;
    // Each word's text: the characters inside its box.
    final words = <(String, Rect)>[];
    var whole = true;
    for (final i in members) {
      final block = blocks[i];
      for (final box in block.letters) {
        final chars = [
          for (final s in block.symbols)
            if (box.inflate(box.height * 0.1).contains(s.$2.center)) s,
        ]..sort((a, b) => a.$2.left.compareTo(b.$2.left));
        if (chars.isEmpty) {
          whole = false;
          break;
        }
        words.add((chars.map((c) => c.$1).join(), box));
      }
    }
    if (!whole) continue;
    words.sort((a, b) => a.$2.center.dy.compareTo(b.$2.center.dy));
    final rows = <List<(String, Rect)>>[];
    for (final word in words) {
      final row = rows.isEmpty ? null : rows.last;
      if (row != null &&
          (word.$2.center.dy - row.last.$2.center.dy).abs() <
              word.$2.height * 0.5) {
        row.add(word);
      } else {
        rows.add([word]);
      }
    }
    for (final row in rows) {
      row.sort((a, b) => a.$2.left.compareTo(b.$2.left));
    }
    final sizes = [for (final i in members) blocks[i].letterSize!]..sort();
    members.sort();
    replaced[members.first] = TextBlock(
      rows.map((row) => row.map((w) => w.$1).join(' ')).join('\n'),
      members.map((i) => blocks[i].rect).reduce((a, b) => a.expandToInclude(b)),
      letters: [for (final w in words) w.$2],
      symbols: [for (final i in members) ...blocks[i].symbols],
      letterSize: sizes[sizes.length ~/ 2],
    );
    for (final i in members.skip(1)) {
      replaced[i] = null;
    }
  }
  if (replaced.isEmpty) return blocks;
  return [
    for (var i = 0; i < blocks.length; i++)
      if (!replaced.containsKey(i)) blocks[i] else ?replaced[i],
  ];
}

bool _isVertical(Rect rect, double aspect, String text) {
  final width = rect.width * aspect;
  return _spaceless(text) &&
      rect.height > width * 1.4 &&
      text.trim().characters > 1;
}

bool _belongTogether(TextBlock a, TextBlock b, double aspect) {
  final va = _verticalBlock(a, aspect);
  final vb = _verticalBlock(b, aspect);
  if (va != vb) return false;
  // Work in units of the page's width.
  Rect scaled(Rect r) =>
      Rect.fromLTRB(r.left, r.top / aspect, r.right, r.bottom / aspect);
  final ra = scaled(a.rect);
  final rb = scaled(b.rect);
  if (va) {
    final thickness = math.min(ra.width, rb.width);
    final overlap = math.min(ra.bottom, rb.bottom) - math.max(ra.top, rb.top);
    final gap = math.max(ra.left, rb.left) - math.min(ra.right, rb.right);
    return overlap > 0.3 * math.min(ra.height, rb.height) &&
        gap < thickness * 0.9;
  }
  final thickness = math.min(ra.height, rb.height);
  final overlap = math.min(ra.right, rb.right) - math.max(ra.left, rb.left);
  final gap = math.max(ra.top, rb.top) - math.min(ra.bottom, rb.bottom);
  // Centered lines of different lengths still overlap.
  return overlap > 0.15 * math.min(ra.width, rb.width) &&
      gap < thickness * 0.9 &&
      // Similar text size: a title next to a caption stays apart.
      math.max(ra.height, rb.height) < thickness * 1.9;
}

/// Page numbers, lone symbols and sound effects of one letter are left as
/// they are.
bool _worthTranslating(String text) {
  final letters = _letter.allMatches(text).length;
  if (letters == 0) return false;
  if (isCjk(text)) return true;
  return letters >= 2;
}

/// The language a page is written in, from its script: kana means Japanese,
/// hangul Korean, Chinese characters alone Chinese. Latin and other scripts
/// go by [recognized], NaturalLanguage's guess. A page mostly in another
/// script (an English page with one sound effect in kana) goes by
/// [recognized] too.
String? pageLanguage(String text, String? recognized) {
  var kana = 0, hangul = 0, han = 0, other = 0;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    if (_kana.hasMatch(char)) {
      kana++;
    } else if (_hangul.hasMatch(char)) {
      hangul++;
    } else if (_han.hasMatch(char)) {
      han++;
    } else if (_letter.hasMatch(char)) {
      other++;
    }
  }
  // One CJK character says about as much as three letters of a word.
  if (other > (kana + hangul + han) * 3) {
    if (recognized == null ||
        recognized == 'und' ||
        const {'ja', 'ko', 'zh'}.contains(baseLanguage(recognized))) {
      return null;
    }
    return recognized;
  }
  if (hangul > 0 && hangul >= kana) return 'ko';
  if (kana > 0) return 'ja';
  if (han > 0) {
    final guess = recognized ?? '';
    return guess.startsWith('zh') ? guess : 'zh-Hans';
  }
  if (recognized == null || recognized == 'und') return null;
  return recognized;
}

/// The base language of a BCP 47 code: "pt-BR" → "pt", "zh-Hant" → "zh".
String baseLanguage(String code) =>
    code.split(RegExp('[-_]')).first.toLowerCase();

/// Whether text in [source] needs translating to [target]. Simplified and
/// Traditional Chinese count as different; Indonesian and Malay, which
/// readers take for each other, count as one.
bool needsTranslation(String? source, String target) {
  if (source == null) return true;
  if (_languageFamily(source) != _languageFamily(target)) return true;
  if (baseLanguage(source) == 'zh') {
    return _chineseScript(source) != _chineseScript(target);
  }
  return false;
}

/// [code]'s base language, with languages one reads as the other joined:
/// an Indonesian page is often recognized as Malay ("in" is Indonesian's
/// old code).
String _languageFamily(String code) => switch (baseLanguage(code)) {
  'in' || 'ms' => 'id',
  final base => base,
};

String _chineseScript(String code) {
  final lower = code.toLowerCase();
  if (lower.contains('hant') ||
      lower.endsWith('-tw') ||
      lower.endsWith('-hk') ||
      lower.endsWith('-mo')) {
    return 'hant';
  }
  return 'hans';
}

/// A source's language as a series language: "all", "multi" and
/// "localsourcelang" say nothing about the pages.
String? seriesLanguage(String? sourceLang) {
  if (sourceLang == null) return null;
  final lang = sourceLang.trim();
  if (lang.isEmpty ||
      const {'all', 'multi', 'other', 'localsourcelang'}.contains(lang)) {
    return null;
  }
  return lang;
}

/// A code Apple Translation accepts for [code].
String translationLanguage(String code) {
  final base = baseLanguage(code);
  switch (base) {
    case 'zh':
      return _chineseScript(code) == 'hant' ? 'zh-Hant' : 'zh-Hans';
    case 'pt':
      return 'pt-BR';
    case 'in':
      return 'id';
    default:
      return base;
  }
}

/// Languages the translation can write.
const translationTargets = <String, String>{
  'en': 'English',
  'id': 'Bahasa Indonesia',
  'es': 'Español',
  'pt-BR': 'Português (Brasil)',
  'fr': 'Français',
  'de': 'Deutsch',
  'it': 'Italiano',
  'nl': 'Nederlands',
  'pl': 'Polski',
  'ru': 'Русский',
  'uk': 'Українська',
  'tr': 'Türkçe',
  'ar': 'العربية',
  'hi': 'हिन्दी',
  'th': 'ไทย',
  'vi': 'Tiếng Việt',
  'ja': '日本語',
  'ko': '한국어',
  'zh-Hans': '简体中文',
  'zh-Hant': '繁體中文',
};

/// The target language for [locale] (the app's language), or English.
String defaultTranslationTarget(Locale? locale) {
  if (locale == null) return 'en';
  final code = locale.scriptCode == null
      ? (locale.countryCode == null
            ? locale.languageCode
            : '${locale.languageCode}-${locale.countryCode}')
      : '${locale.languageCode}-${locale.scriptCode}';
  final target = translationLanguage(code);
  return translationTargets.containsKey(target) ? target : 'en';
}

extension on String {
  int get characters => runes.length;
}
