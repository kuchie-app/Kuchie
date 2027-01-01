// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:xml/xml.dart';

import 'book_converter.dart';
import 'book_details.dart';
import 'ebook_details.dart' show resolveHref;
import 'epub_builder.dart';
import 'file_kind.dart';
import 'zip_book.dart';

/// Writes a Word document's text, headings, lists, tables, pictures and
/// notes. Its page layout stays behind.
Converted convertDocx(ZipBook book, EpubBuilder builder) {
  final body = book
      .readXml('word/document.xml')
      ?.rootElement
      .childElements
      .where((e) => e.name.local == 'body')
      .firstOrNull;
  if (body == null) throw const ImportException(ImportProblem.damaged);
  final converter = _Docx(book, builder);
  converter.blocks(body);
  converter.writeNotes();
  final core = book.readXml('docProps/core.xml');
  String? property(String name) {
    final value = core?.descendantElements
        .where((e) => e.name.local == name)
        .firstOrNull
        ?.innerText
        .trim();
    return value == null || value.isEmpty ? null : value;
  }

  return (
    details: BookDetails(
      title: property('title'),
      author: property('creator'),
      description: property('description'),
    ),
    cover: null,
    language: property('language'),
  );
}

extension on XmlElement {
  XmlElement? child(String name) =>
      childElements.where((e) => e.name.local == name).firstOrNull;

  /// The attribute [name] in whatever namespace, `val` most of the time.
  String? attribute([String name = 'val']) =>
      attributes.where((a) => a.name.local == name).firstOrNull?.value;

  /// Whether the switch [name], such as bold, is on.
  bool isOn(String name) {
    final element = child(name);
    if (element == null) return false;
    return !const {'0', 'false', 'none', 'off'}.contains(element.attribute());
  }
}

class _Docx {
  _Docx(this._book, this._builder) {
    for (final style
        in _book.readXml('word/styles.xml')?.descendantElements ??
            const <XmlElement>[]) {
      if (style.name.local != 'style') continue;
      final id = style.attribute('styleId');
      if (id == null) continue;
      final name = style.child('name')?.attribute()?.toLowerCase() ?? '';
      final outline = style.child('pPr')?.child('outlineLvl')?.attribute();
      final heading = RegExp(r'^heading (\d)$').firstMatch(name)?.group(1);
      final level = name == 'title'
          ? 1
          : int.tryParse(heading ?? '') ??
                switch (int.tryParse(outline ?? '')) {
                  final level? when level < 9 => level + 1,
                  _ => null,
                };
      if (level != null) _headings[id] = level.clamp(1, 6);
      if (style.child('basedOn')?.attribute() case final base?) {
        _bases[id] = base;
      }
    }
    for (final relation
        in _book.readXml('word/_rels/document.xml.rels')?.descendantElements ??
            const <XmlElement>[]) {
      if ((relation.attribute('Id'), relation.attribute('Target')) case (
        final id?,
        final target?,
      )) {
        _relations[id] = target;
      }
    }
    _readNumbering();
  }

  final ZipBook _book;
  final EpubBuilder _builder;
  final _headings = <String, int>{};
  final _bases = <String, String>{};
  final _relations = <String, String>{};

  /// By list and level: whether it counts.
  final _numbered = <(String, String), bool>{};
  final _pictures = <String, String?>{};
  final _notes = <(String, String)>[];

  /// The list being written: its open tags, one for each level.
  final _lists = <String>[];
  final _list = StringBuffer();

  void _readNumbering() {
    final numbering = _book.readXml('word/numbering.xml')?.rootElement;
    if (numbering == null) return;
    final kinds = <String, Map<String, bool>>{};
    for (final abstract in numbering.childElements) {
      if (abstract.name.local != 'abstractNum') continue;
      kinds[abstract.attribute('abstractNumId') ?? ''] = {
        for (final level in abstract.childElements)
          if (level.name.local == 'lvl')
            level.attribute('ilvl') ?? '0': !const {
              'bullet',
              'none',
              null,
            }.contains(level.child('numFmt')?.attribute()),
      };
    }
    for (final list in numbering.childElements) {
      if (list.name.local != 'num') continue;
      final kind = kinds[list.child('abstractNumId')?.attribute()];
      for (final MapEntry(:key, :value) in (kind ?? const {}).entries) {
        _numbered[(list.attribute('numId') ?? '', key)] = value;
      }
    }
  }

  int? _headingLevel(XmlElement? properties) {
    final own = int.tryParse(
      properties?.child('outlineLvl')?.attribute() ?? '',
    );
    if (own != null && own < 9) return (own + 1).clamp(1, 6);
    var style = properties?.child('pStyle')?.attribute();
    for (var i = 0; style != null && i < 10; i++) {
      if (_headings[style] case final level?) return level;
      style = _bases[style];
    }
    return null;
  }

  void blocks(XmlElement parent) {
    for (final element in parent.childElements) {
      switch (element.name.local) {
        case 'p':
          _paragraph(element);
        case 'tbl':
          _endList();
          _builder.block(_table(element));
        case 'sdt':
          if (element.child('sdtContent') case final content?) blocks(content);
        case 'ins' || 'customXml' || 'smartTag':
          blocks(element);
      }
    }
    _endList();
  }

  void _paragraph(XmlElement element) {
    final properties = element.child('pPr');
    final html = _inline(element);
    final level = _headingLevel(properties);
    if (level != null && html.trim().isNotEmpty) {
      _endList();
      _builder.heading(level, html, title: _plain(element));
      return;
    }
    final number = properties?.child('numPr');
    final list = number?.child('numId')?.attribute();
    if (list != null && list != '0' && html.trim().isNotEmpty) {
      final depth = number?.child('ilvl')?.attribute() ?? '0';
      _listItem(
        int.tryParse(depth) ?? 0,
        _numbered[(list, depth)] ?? false,
        html,
      );
      return;
    }
    _endList();
    if (html.trim().isEmpty) return;
    _builder.block('<p${_alignment(properties)}>$html</p>');
  }

  String _alignment(XmlElement? properties) =>
      switch (properties?.child('jc')?.attribute()) {
        'center' => ' style="text-align:center"',
        'right' || 'end' => ' style="text-align:right"',
        _ => '',
      };

  void _listItem(int depth, bool numbered, String html) {
    final tag = numbered ? 'ol' : 'ul';
    while (_lists.length > depth + 1) {
      _list.write('</li></${_lists.removeLast()}>');
    }
    if (_lists.length == depth + 1) {
      _list.write('</li>');
    } else {
      while (_lists.length < depth + 1) {
        _list.write(
          _lists.length == depth
              ? '<$tag>'
              : '<$tag><li style="list-style:none">',
        );
        _lists.add(tag);
      }
    }
    _list.write('<li>$html');
  }

  void _endList() {
    if (_lists.isEmpty) return;
    while (_lists.isNotEmpty) {
      _list.write('</li></${_lists.removeLast()}>');
    }
    _builder.block(_list.toString());
    _list.clear();
  }

  String _table(XmlElement table) {
    final output = StringBuffer('<table>');
    for (final row in table.childElements.where((e) => e.name.local == 'tr')) {
      output.write('<tr>');
      for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
        final properties = cell.child('tcPr');
        final merge = properties?.child('vMerge');
        // A cell joined to the one above it.
        final joined = merge != null && merge.attribute() != 'restart';
        final span = int.tryParse(
          properties?.child('gridSpan')?.attribute() ?? '',
        );
        output.write(
          '<td${span == null || span < 2 ? '' : ' colspan="$span"'}>',
        );
        if (!joined) {
          for (final block in cell.childElements) {
            if (block.name.local == 'p') {
              final html = _inline(block);
              if (html.trim().isNotEmpty) output.write('<p>$html</p>');
            } else if (block.name.local == 'tbl') {
              output.write(_table(block));
            }
          }
        }
        output.write('</td>');
      }
      output.write('</tr>');
    }
    output.write('</table>');
    return output.toString();
  }

  String _plain(XmlElement element) => element.descendantElements
      .where((e) => e.name.local == 't')
      .map((e) => e.innerText)
      .join();

  String _inline(XmlElement parent) {
    final output = StringBuffer();
    for (final element in parent.childElements) {
      switch (element.name.local) {
        case 'r':
          output.write(_run(element));
        case 'hyperlink':
          final html = _inline(element);
          final outside = _relations[element.attribute('id')];
          final inside = element.attribute('anchor');
          output.write(
            outside != null
                ? '<a href="${escapeHtml(outside)}">$html</a>'
                : inside != null
                ? '<a href="${EpubBuilder.linkTo(inside)}">$html</a>'
                : html,
          );
        case 'bookmarkStart':
          final name = element.attribute('name');
          if (name != null && !name.startsWith('_GoBack')) {
            _builder.anchor(name);
            output.write('<a id="${escapeHtml(name)}"></a>');
          }
        case 'ins' || 'smartTag' || 'customXml' || 'fldSimple' || 'dir':
          output.write(_inline(element));
        case 'sdt':
          if (element.child('sdtContent') case final content?) {
            output.write(_inline(content));
          }
        case 'oMath' || 'oMathPara':
          output.write(escapeHtml(_plain(element)));
      }
    }
    return output.toString();
  }

  String _run(XmlElement run) {
    final output = StringBuffer();
    for (final element in run.childElements) {
      switch (element.name.local) {
        case 't':
          output.write(escapeHtml(element.innerText));
        case 'tab':
          output.write(' ');
        case 'br' || 'cr':
          if (element.attribute('type') != 'page') output.write('<br>');
        case 'noBreakHyphen':
          output.write('‑');
        case 'ruby':
          final base = element.child('rubyBase');
          final reading = element.child('rt');
          if (base != null) {
            output.write(
              '<ruby>${_inline(base)}<rt>'
              '${reading == null ? '' : _inline(reading)}</rt></ruby>',
            );
          }
        case 'footnoteReference' || 'endnoteReference':
          final id = element.attribute('id');
          if (id == null) break;
          final kind = element.name.local.replaceAll('Reference', '');
          _notes.add((kind, id));
          output.write(
            '<a epub:type="noteref" '
            'href="${EpubBuilder.linkTo('kuchie-$kind-$id')}">'
            '<sup>${_notes.length}</sup></a>',
          );
        case 'drawing' || 'pict' || 'object':
          output.write(_picture(element));
        case 'AlternateContent':
          // The same thing twice, for new and old versions of Word.
          final choice = element.child('Choice');
          if (choice != null) output.write(_picture(choice));
      }
    }
    if (output.isEmpty) return '';
    final style = run.child('rPr');
    if (style == null || output.toString().trim().isEmpty) {
      return output.toString();
    }
    if (style.isOn('vanish')) return '';
    final tags = [
      if (style.isOn('b')) 'strong',
      if (style.isOn('i')) 'em',
      if (style.isOn('u')) 'u',
      if (style.isOn('strike') || style.isOn('dstrike')) 's',
      ...switch (style.child('vertAlign')?.attribute()) {
        'superscript' => ['sup'],
        'subscript' => ['sub'],
        _ => const <String>[],
      },
    ];
    return '${tags.map((tag) => '<$tag>').join()}$output'
        '${tags.reversed.map((tag) => '</$tag>').join()}';
  }

  String _picture(XmlElement element) {
    final output = StringBuffer();
    for (final part in element.descendantElements) {
      final id = switch (part.name.local) {
        'blip' => part.attribute('embed'),
        'imagedata' => part.attribute('id'),
        _ => null,
      };
      final target = _relations[id];
      if (target == null) continue;
      final name = resolveHref('word/document.xml', target);
      final address = _pictures.putIfAbsent(name, () {
        final bytes = _book.read(name);
        return bytes == null ? null : _builder.picture(bytes);
      });
      if (address != null) output.write('<img src="$address" alt="">');
    }
    // Text boxes are drawings too.
    if (output.isEmpty) {
      for (final box in element.descendantElements.where(
        (e) => e.name.local == 'txbxContent',
      )) {
        for (final paragraph in box.childElements) {
          if (paragraph.name.local == 'p') {
            output.write('${_inline(paragraph)}<br>');
          }
        }
        break;
      }
    }
    return output.toString();
  }

  void writeNotes() {
    if (_notes.isEmpty) return;
    final texts = <(String, String), XmlElement>{
      for (final kind in const ['footnote', 'endnote'])
        for (final note
            in _book.readXml('word/${kind}s.xml')?.rootElement.childElements ??
                const <XmlElement>[])
          (kind, note.attribute('id') ?? ''): note,
    };
    _builder.block('<hr>');
    for (final (index, note) in List.of(_notes).indexed) {
      final (kind, id) = note;
      final anchor = 'kuchie-$kind-$id';
      final text = [
        for (final paragraph
            in texts[note]?.childElements ?? const <XmlElement>[])
          if (paragraph.name.local == 'p') _inline(paragraph),
      ].join('<br>');
      _builder
        ..anchor(anchor)
        ..block(
          '<aside epub:type="footnote" id="$anchor"><p>'
          '${index + 1}. $text</p></aside>',
        );
    }
  }
}
