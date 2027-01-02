// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:typed_data';

import 'book_converter.dart';
import 'book_details.dart';
import 'code_pages.dart';
import 'epub_builder.dart';

/// Writes an RTF file's text, headings, tables, pictures and notes. Its
/// page layout stays behind.
Converted convertRtf(Uint8List bytes, EpubBuilder builder) {
  final reader = _Rtf(bytes, builder)..read();
  return (
    details: BookDetails(
      title: _filled(reader.info['title']),
      author: _filled(reader.info['author']),
    ),
    cover: null,
    language: null,
  );
}

String? _filled(StringBuffer? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// Where the text of a group goes.
enum _Place { body, skipped, fonts, styles, info, picture, note }

class _State {
  _State();

  _State.of(_State other)
    : place = other.place,
      bold = other.bold,
      italic = other.italic,
      underline = other.underline,
      strike = other.strike,
      hidden = other.hidden,
      raised = other.raised,
      codePage = other.codePage,
      unicodeSkip = other.unicodeSkip,
      infoName = other.infoName;

  _Place place = _Place.body;
  bool bold = false;
  bool italic = false;
  bool underline = false;
  bool strike = false;
  bool hidden = false;

  /// 1 for superscript, -1 for subscript.
  int raised = 0;
  int? codePage;

  /// Characters after a \u that repeat it for old programs.
  int unicodeSkip = 1;
  String? infoName;

  List<String> get tags => [
    if (bold) 'strong',
    if (italic) 'em',
    if (underline) 'u',
    if (strike) 's',
    if (raised > 0) 'sup',
    if (raised < 0) 'sub',
  ];
}

const _skippedGroups = {
  'colortbl',
  'header',
  'headerl',
  'headerr',
  'headerf',
  'footer',
  'footerl',
  'footerr',
  'footerf',
  'fldinst',
  'object',
  'nonshppict',
  'listtable',
  'listoverridetable',
  'rsidtbl',
  'generator',
  'xe',
  'tc',
  'bkmkstart',
  'bkmkend',
  'themedata',
  'colorschememapping',
  'latentstyles',
  'datastore',
  'filetbl',
  'revtbl',
  'pgdsctbl',
  'annotation',
  'atnid',
  'atnauthor',
};

const _symbols = {
  'emdash': '—',
  'endash': '–',
  'lquote': '‘',
  'rquote': '’',
  'ldblquote': '“',
  'rdblquote': '”',
  'bullet': '•',
  'emspace': ' ',
  'enspace': ' ',
  'tab': ' ',
};

/// Font character sets and the code pages they mean.
const _charsets = {
  0: 1252,
  161: 1253,
  162: 1254,
  163: 1258,
  177: 1255,
  178: 1256,
  186: 1257,
  204: 1251,
  222: 874,
  238: 1250,
};

class _Rtf {
  _Rtf(this._bytes, this._builder);

  final Uint8List _bytes;
  final EpubBuilder _builder;
  final info = <String, StringBuffer>{};

  int _at = 0;
  var _state = _State();
  final _stack = <_State>[];
  int _codePage = 1252;

  final _fontPages = <int, int>{};
  int _font = 0;
  final _styleLevels = <int, int>{};
  int _style = 0;
  final _styleName = StringBuffer();

  final _paragraph = StringBuffer();
  final _plain = StringBuffer();
  List<String> _open = const [];
  int? _level;
  String _align = '';
  bool _inTable = false;
  final _cells = <String>[];
  final _rows = StringBuffer();
  final _picture = BytesBuilder(copy: false);
  int _nibble = -1;
  final _notes = <String>[];

  /// The paragraph a note interrupted.
  (String, String, List<String>)? _outside;
  int _skip = 0;
  int? _highSurrogate;

  void read() {
    while (_at < _bytes.length) {
      final byte = _bytes[_at++];
      switch (byte) {
        case 0x7b: // {
          _stack.add(_state);
          _state = _State.of(_state);
          _skip = 0;
        case 0x7d: // }
          _endGroup();
        case 0x5c: // \
          _control();
        case 10 || 13:
          break;
        default:
          if (_skip > 0) {
            _skip--;
          } else if (_state.place == _Place.picture) {
            _hex(byte);
          } else {
            _byte(byte);
          }
      }
    }
    _endParagraph();
    _endTable();
    if (_notes.isEmpty) return;
    _builder.block('<hr>');
    for (final (index, note) in _notes.indexed) {
      final anchor = 'kuchie-note-${index + 1}';
      _builder
        ..anchor(anchor)
        ..block(
          '<aside epub:type="footnote" id="$anchor">'
          '<p>${index + 1}. $note</p></aside>',
        );
    }
  }

  void _endGroup() {
    if (_stack.isEmpty) return;
    final ended = _state;
    _state = _stack.removeLast();
    _skip = 0;
    if (ended.place == _Place.picture && _state.place != _Place.picture) {
      final address = _builder.picture(_picture.takeBytes());
      _nibble = -1;
      if (address != null && _state.place == _Place.body) {
        _tag(_state.tags);
        _paragraph.write('<img src="$address" alt="">');
      }
    }
    if (ended.place == _Place.styles) {
      final name = _styleName.toString().toLowerCase().trim();
      _styleName.clear();
      final level = name.startsWith('title')
          ? 1
          : int.tryParse(
              RegExp(r'^heading (\d)').firstMatch(name)?.group(1) ?? '',
            );
      if (level != null) _styleLevels[_style] = level.clamp(1, 6);
      _style = 0;
    }
    if (ended.place == _Place.note && _state.place != _Place.note) {
      _tag(const []);
      _notes.add(_paragraph.toString().trim());
      final (html, plain, open) = _outside!;
      _outside = null;
      _paragraph
        ..clear()
        ..write(html);
      _plain
        ..clear()
        ..write(plain);
      _open = open;
      _tag(_state.tags);
      _paragraph.write(
        '<a epub:type="noteref" '
        'href="${EpubBuilder.linkTo('kuchie-note-${_notes.length}')}">'
        '<sup>${_notes.length}</sup></a>',
      );
    }
  }

  void _control() {
    if (_at >= _bytes.length) return;
    final first = _bytes[_at];
    final isWord =
        first >= 0x61 && first <= 0x7a || first >= 0x41 && first <= 0x5a;
    if (!isWord) {
      _at++;
      switch (first) {
        case 0x27: // \'xx
          if (_at + 2 > _bytes.length) return;
          final value = int.tryParse(
            String.fromCharCodes(_bytes, _at, _at + 2),
            radix: 16,
          );
          _at += 2;
          if (_skip > 0) {
            _skip--;
          } else if (value != null) {
            _byte(value);
          }
        case 0x2a: // \*
          // A group old programs may skip; the ones read here say so below.
          _state.place = _state.place == _Place.body
              ? _Place.skipped
              : _state.place;
        case 0x7e:
          _write('\u00a0');
        case 0x5f:
          _write('‑');
        case 10 || 13:
          _endParagraph();
        case 0x5c || 0x7b || 0x7d:
          _write(String.fromCharCode(first));
      }
      return;
    }
    final start = _at;
    while (_at < _bytes.length &&
        (_bytes[_at] >= 0x61 && _bytes[_at] <= 0x7a ||
            _bytes[_at] >= 0x41 && _bytes[_at] <= 0x5a)) {
      _at++;
    }
    final word = String.fromCharCodes(_bytes, start, _at);
    final numberStart = _at;
    if (_at < _bytes.length && _bytes[_at] == 0x2d) _at++;
    while (_at < _bytes.length && _bytes[_at] >= 0x30 && _bytes[_at] <= 0x39) {
      _at++;
    }
    final number = int.tryParse(String.fromCharCodes(_bytes, numberStart, _at));
    if (_at < _bytes.length && _bytes[_at] == 0x20) _at++;
    _word(word, number);
  }

  void _word(String word, int? number) {
    final on = number != 0;
    switch (word) {
      case 'u':
        if (number == null) return;
        _unicode(number < 0 ? number + 65536 : number);
        _skip = _state.unicodeSkip;
      case 'uc':
        _state.unicodeSkip = number ?? 1;
      case 'bin':
        final end = (_at + (number ?? 0)).clamp(0, _bytes.length);
        if (_state.place == _Place.picture) {
          _picture.add(Uint8List.sublistView(_bytes, _at, end));
        }
        _at = end;
      case 'ansicpg':
        _codePage = number ?? 1252;
      case 'fonttbl':
        _state.place = _Place.fonts;
      case 'stylesheet':
        _state.place = _Place.styles;
      case 'info':
        _state.place = _Place.info;
      case 'title' || 'author' when _state.place == _Place.info:
        _state.infoName = word;
      case 'pict':
        // Also reached through \*\shppict, whose \* hid the group.
        if (_state.place != _Place.note) _state.place = _Place.picture;
        _picture.clear();
        _nibble = -1;
      case 'shppict':
        _state.place = _Place.body;
      case 'footnote' when _state.place == _Place.body && _outside == null:
        _tag(const []);
        _outside = (_paragraph.toString(), _plain.toString(), _open);
        _paragraph.clear();
        _plain.clear();
        _open = const [];
        _state.place = _Place.note;
      case _ when _skippedGroups.contains(word):
        _state.place = _Place.skipped;
      case 'f':
        if (_state.place == _Place.fonts) {
          _font = number ?? 0;
        } else {
          _state.codePage = _fontPages[number];
        }
      case 'fcharset' when _state.place == _Place.fonts:
        if (_charsets[number] case final page?) _fontPages[_font] = page;
      case 's':
        if (_state.place == _Place.styles) {
          _style = number ?? 0;
        } else {
          _level = _styleLevels[number];
        }
      case 'outlinelevel' when _state.place != _Place.styles:
        if (number != null && number < 9) _level = (number + 1).clamp(1, 6);
      case 'b':
        _state.bold = on;
      case 'i':
        _state.italic = on;
      case 'ul':
        _state.underline = on;
      case 'ulnone':
        _state.underline = false;
      case 'strike':
        _state.strike = on;
      case 'v':
        _state.hidden = on;
      case 'super':
        _state.raised = on ? 1 : 0;
      case 'sub':
        _state.raised = on ? -1 : 0;
      case 'nosupersub':
        _state.raised = 0;
      case 'plain':
        _state
          ..bold = false
          ..italic = false
          ..underline = false
          ..strike = false
          ..hidden = false
          ..raised = 0;
      case 'pard':
        _level = null;
        _align = '';
        _inTable = false;
      case 'qc':
        _align = 'center';
      case 'qr':
        _align = 'right';
      case 'ql' || 'qj':
        _align = '';
      case 'intbl':
        _inTable = true;
      case 'par' || 'sect' || 'page':
        _endParagraph();
      case 'line':
        if (_state.place == _Place.body || _state.place == _Place.note) {
          _paragraph.write('<br>');
        }
      case 'cell' when _state.place == _Place.body:
        _tag(const []);
        _cells.add(_paragraph.toString());
        _clearParagraph();
      case 'row' when _state.place == _Place.body:
        if (_cells.isNotEmpty) {
          _rows.write('<tr>');
          for (final cell in _cells) {
            _rows.write('<td>$cell</td>');
          }
          _rows.write('</tr>');
          _cells.clear();
        }
      case _ when _symbols.containsKey(word):
        _write(_symbols[word]!);
    }
  }

  void _byte(int byte) {
    if (byte < 0x80) {
      _write(String.fromCharCode(byte));
      return;
    }
    final page = codePages[_state.codePage ?? _codePage] ?? codePages[1252]!;
    _write(page[byte - 0x80]);
  }

  void _unicode(int unit) {
    if (unit >= 0xd800 && unit < 0xdc00) {
      _highSurrogate = unit;
      return;
    }
    final high = _highSurrogate;
    _highSurrogate = null;
    if (unit >= 0xdc00 && unit < 0xe000) {
      if (high != null) _write(String.fromCharCodes([high, unit]));
      return;
    }
    _write(String.fromCharCode(unit));
  }

  void _hex(int byte) {
    final digit = switch (byte) {
      >= 0x30 && <= 0x39 => byte - 0x30,
      >= 0x61 && <= 0x66 => byte - 0x57,
      >= 0x41 && <= 0x46 => byte - 0x37,
      _ => -1,
    };
    if (digit < 0) return;
    if (_nibble < 0) {
      _nibble = digit;
    } else {
      _picture.addByte(_nibble << 4 | digit);
      _nibble = -1;
    }
  }

  void _write(String text) {
    switch (_state.place) {
      case _Place.body || _Place.note:
        if (_state.hidden) return;
        _endTableBefore();
        _tag(_state.tags);
        _paragraph.write(escapeHtml(text));
        _plain.write(text);
      case _Place.styles:
        _styleName.write(text == ';' ? '' : text);
      case _Place.info:
        if (_state.infoName case final name?) {
          (info[name] ??= StringBuffer()).write(text);
        }
      case _Place.fonts || _Place.skipped || _Place.picture:
        break;
    }
  }

  /// Changes the open tags to [tags].
  void _tag(List<String> tags) {
    var same = 0;
    while (same < tags.length &&
        same < _open.length &&
        tags[same] == _open[same]) {
      same++;
    }
    if (same == tags.length && same == _open.length) return;
    for (var i = _open.length - 1; i >= same; i--) {
      _paragraph.write('</${_open[i]}>');
    }
    for (var i = same; i < tags.length; i++) {
      _paragraph.write('<${tags[i]}>');
    }
    _open = tags;
  }

  void _clearParagraph() {
    _paragraph.clear();
    _plain.clear();
    _open = const [];
  }

  void _endParagraph() {
    if (_state.place == _Place.note) {
      _paragraph.write('<br>');
      return;
    }
    if (_state.place != _Place.body) return;
    _tag(const []);
    if (_inTable) {
      // A cell holds several paragraphs.
      if (_paragraph.isNotEmpty) _paragraph.write('<br>');
      return;
    }
    final html = _paragraph.toString();
    final plain = _plain.toString();
    _clearParagraph();
    if (html.trim().isEmpty) return;
    _endTable();
    if (_level case final level? when plain.trim().isNotEmpty) {
      _builder.heading(level, html, title: plain);
    } else {
      _builder.block(
        '<p${_align.isEmpty ? '' : ' style="text-align:$_align"'}>$html</p>',
      );
    }
  }

  /// Text outside a table closes the one before it.
  void _endTableBefore() {
    if (!_inTable && _cells.isEmpty && _paragraph.isEmpty) _endTable();
  }

  void _endTable() {
    if (_rows.isEmpty) return;
    _builder.block('<table>$_rows</table>');
    _rows.clear();
  }
}
