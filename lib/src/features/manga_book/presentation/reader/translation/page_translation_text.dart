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
  const TextBlock(this.text, this.rect);

  final String text;
  final Rect rect;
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
  });

  final String text;
  final Rect rect;
  final bool vertical;

  /// The empty inside of the speech bubble around [rect] (normalized), where
  /// the translation has room; null when the page was not looked at.
  final Rect? area;

  /// The bubble's background colour (ARGB), to paint over the original text.
  final int? fill;

  TextBubble copyWith({String? text, Rect? area, int? fill}) => TextBubble(
    text: text ?? this.text,
    rect: rect,
    vertical: vertical,
    area: area ?? this.area,
    fill: fill ?? this.fill,
  );

  Map<String, Object> toJson() => {
    't': text,
    'r': _rectJson(rect),
    'v': vertical,
    if (area case final area?) 'a': _rectJson(area),
    'f': ?fill,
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
    return TextBubble(
      text: text,
      rect: rect,
      vertical: json['v'] == true,
      area: _rectFrom(json['a']),
      fill: fill is int ? fill : null,
    );
  }
}

final _kana = RegExp(r'[぀-ヿㇰ-ㇿｦ-ﾟ]');
final _hangul = RegExp(r'[ᄀ-ᇿ㄰-㆏가-힯]');
final _han = RegExp(r'[㐀-䶿一-鿿豈-﫿]');
final _letter = RegExp(r'\p{L}', unicode: true);

/// Whether [text] is written in a script without spaces between words.
bool isCjk(String text) =>
    _kana.hasMatch(text) || _han.hasMatch(text) || _hangul.hasMatch(text);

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
              )
            : block,
  ];
  // Paragraphs are already whole bubbles, except vertical text: one
  // caption's columns often come back as a paragraph each, and translated
  // apart they read as broken sentences that crowd each other.
  bool join(TextBlock a, TextBlock b) =>
      (!paragraphs ||
          (_isVertical(a.rect, aspect, a.text) &&
              _isVertical(b.rect, aspect, b.text))) &&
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
    final vertical = lines.every((l) => _isVertical(l.rect, aspect, l.text));
    if (vertical) {
      // Columns read right to left.
      lines.sort((a, b) => b.rect.center.dx.compareTo(a.rect.center.dx));
    } else {
      lines.sort((a, b) => a.rect.top.compareTo(b.rect.top));
    }
    final rect = lines
        .map((l) => l.rect)
        .reduce((a, b) => a.expandToInclude(b));
    bubbles.add(
      TextBubble(
        text: _joinLines([for (final l in lines) l.text]),
        rect: rect,
        vertical: vertical,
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

String _joinLines(List<String> lines) {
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

bool _isVertical(Rect rect, double aspect, String text) {
  final width = rect.width * aspect;
  return _spaceless(text) &&
      rect.height > width * 1.4 &&
      text.trim().characters > 1;
}

bool _belongTogether(TextBlock a, TextBlock b, double aspect) {
  final va = _isVertical(a.rect, aspect, a.text);
  final vb = _isVertical(b.rect, aspect, b.text);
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
/// Traditional Chinese count as different.
bool needsTranslation(String? source, String target) {
  if (source == null) return true;
  if (baseLanguage(source) != baseLanguage(target)) return true;
  if (baseLanguage(source) == 'zh') {
    return _chineseScript(source) != _chineseScript(target);
  }
  return false;
}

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
