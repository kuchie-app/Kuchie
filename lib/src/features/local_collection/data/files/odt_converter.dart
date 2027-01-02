// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:xml/xml.dart';

import 'book_converter.dart';
import 'book_details.dart';
import 'epub_builder.dart';
import 'file_kind.dart';
import 'zip_book.dart';

/// Writes an OpenDocument text's words, headings, lists, tables, pictures
/// and notes. Its page layout stays behind.
Converted convertOdt(ZipBook book, EpubBuilder builder) {
  if (book
          .readXml('META-INF/manifest.xml')
          ?.descendantElements
          .any((e) => e.name.local == 'encryption-data') ??
      false) {
    throw const ImportException(ImportProblem.locked);
  }
  final content = book.readXml('content.xml');
  final body = content?.descendantElements
      .where((e) => e.name.qualified == 'office:text')
      .firstOrNull;
  if (content == null || body == null) {
    throw const ImportException(ImportProblem.damaged);
  }
  _Odt(book, builder, content).blocks(body);
  final meta = book.readXml('meta.xml');
  String? property(String name) {
    final value = meta?.descendantElements
        .where((e) => e.name.qualified == name)
        .firstOrNull
        ?.innerText
        .trim();
    return value == null || value.isEmpty ? null : value;
  }

  return (
    details: BookDetails(
      title: property('dc:title'),
      author: property('meta:initial-creator') ?? property('dc:creator'),
      description: property('dc:description'),
    ),
    cover: null,
    language: property('dc:language'),
  );
}

class _Odt {
  _Odt(this._book, this._builder, XmlDocument content) {
    for (final source in [content, ?_book.readXml('styles.xml')]) {
      for (final style in source.descendantElements) {
        final name = style.getAttribute('style:name');
        if (name == null) continue;
        if (style.name.qualified == 'text:list-style') {
          _numbered[name] = style.childElements.any(
            (e) =>
                e.name.local == 'list-level-style-number' &&
                e.getAttribute('text:level') == '1',
          );
        }
        if (style.name.qualified != 'style:style') continue;
        if (style.getAttribute('style:parent-style-name') case final parent?) {
          _parents[name] = parent;
        }
        for (final part in style.childElements) {
          final weight = part.getAttribute('fo:font-weight');
          final position = part.getAttribute('style:text-position') ?? '';
          final underline = part.getAttribute('style:text-underline-style');
          final strike = part.getAttribute('style:text-line-through-style');
          (_tags[name] ??= []).addAll([
            if (weight == 'bold' || (int.tryParse(weight ?? '') ?? 0) >= 600)
              'strong',
            if (part.getAttribute('fo:font-style') == 'italic') 'em',
            if (underline != null && underline != 'none') 'u',
            if (strike != null && strike != 'none') 's',
            if (position.startsWith('super')) 'sup',
            if (position.startsWith('sub')) 'sub',
          ]);
          if (part.getAttribute('fo:text-align') case final align?) {
            _alignments[name] = align;
          }
        }
      }
    }
  }

  final ZipBook _book;
  final EpubBuilder _builder;
  final _tags = <String, List<String>>{};
  final _parents = <String, String>{};
  final _alignments = <String, String>{};
  final _numbered = <String, bool>{};
  final _pictures = <String, String?>{};
  final _notes = <String>[];

  void blocks(XmlElement parent) {
    _write(parent, _builder.block);
    if (_notes.isEmpty) return;
    _builder.block('<hr>');
    for (final (index, text) in List.of(_notes).indexed) {
      final anchor = 'kuchie-note-${index + 1}';
      _builder
        ..anchor(anchor)
        ..block(
          '<aside epub:type="footnote" id="$anchor">'
          '<p>${index + 1}. $text</p></aside>',
        );
    }
  }

  void _write(XmlElement parent, void Function(String html) write) {
    for (final element in parent.childElements) {
      switch (element.name.qualified) {
        case 'text:h':
          final html = _inline(element);
          if (html.trim().isEmpty) break;
          final level =
              int.tryParse(element.getAttribute('text:outline-level') ?? '') ??
              1;
          if (identical(parent.name.local, 'text') ||
              parent.name.qualified == 'office:text' ||
              parent.name.qualified == 'text:section') {
            _builder.heading(level.clamp(1, 6), html, title: element.innerText);
          } else {
            write('<p><strong>$html</strong></p>');
          }
        case 'text:p':
          final html = _inline(element);
          if (html.trim().isEmpty) break;
          final style = element.getAttribute('text:style-name');
          final align = switch (_inherited(style, _alignments)) {
            'center' => ' style="text-align:center"',
            'end' || 'right' => ' style="text-align:right"',
            _ => '',
          };
          write('<p$align>$html</p>');
        case 'text:list':
          write(_list(element, null));
        case 'table:table':
          write(_table(element));
        case 'draw:frame':
          final html = _frame(element);
          if (html.isNotEmpty) write('<p>$html</p>');
        case 'text:section' ||
            'text:table-of-content' ||
            'text:index-body' ||
            'table:table-header-rows' ||
            'text:soft-page-break':
          // A written-out table of contents repeats the reader's own.
          if (element.name.local != 'table-of-content') {
            _write(element, write);
          }
      }
    }
  }

  T? _inherited<T>(String? style, Map<String, T> values) {
    var name = style;
    for (var i = 0; name != null && i < 10; i++) {
      if (values[name] case final value?) return value;
      name = _parents[name];
    }
    return null;
  }

  String _list(XmlElement list, String? inheritedStyle) {
    final style = list.getAttribute('text:style-name') ?? inheritedStyle;
    final tag = _numbered[style] ?? false ? 'ol' : 'ul';
    final output = StringBuffer('<$tag>');
    for (final item in list.childElements) {
      output.write('<li>');
      for (final part in item.childElements) {
        switch (part.name.qualified) {
          case 'text:p' || 'text:h':
            output.write('<p>${_inline(part)}</p>');
          case 'text:list':
            output.write(_list(part, style));
        }
      }
      output.write('</li>');
    }
    output.write('</$tag>');
    return output.toString();
  }

  String _table(XmlElement table) {
    final output = StringBuffer('<table>');
    for (final row in table.descendantElements.where(
      (e) =>
          e.name.qualified == 'table:table-row' &&
          e.ancestorElements
                  .where((a) => a.name.qualified == 'table:table')
                  .first ==
              table,
    )) {
      output.write('<tr>');
      for (final cell in row.childElements) {
        if (cell.name.qualified != 'table:table-cell') continue;
        final span = cell.getAttribute('table:number-columns-spanned');
        output.write(
          '<td${span == null ? '' : ' colspan="${escapeHtml(span)}"'}>',
        );
        _write(cell, output.write);
        output.write('</td>');
      }
      output.write('</tr>');
    }
    output.write('</table>');
    return output.toString();
  }

  String _inline(XmlElement parent) {
    final output = StringBuffer();
    for (final node in parent.children) {
      if (node is XmlText || node is XmlCDATA) {
        output.write(escapeHtml(node.value ?? ''));
        continue;
      }
      if (node is! XmlElement) continue;
      switch (node.name.qualified) {
        case 'text:span':
          final tags =
              _inherited(node.getAttribute('text:style-name'), _tags) ??
              const <String>[];
          final html = _inline(node);
          output.write(
            html.trim().isEmpty
                ? html
                : '${tags.map((tag) => '<$tag>').join()}$html'
                      '${tags.reversed.map((tag) => '</$tag>').join()}',
          );
        case 'text:s':
          final count = int.tryParse(node.getAttribute('text:c') ?? '') ?? 1;
          output.write('&#160;' * count.clamp(1, 80));
        case 'text:tab':
          output.write(' ');
        case 'text:line-break':
          output.write('<br>');
        case 'text:a':
          final href = node.getAttribute('xlink:href') ?? '';
          final html = _inline(node);
          output.write(
            href.isEmpty
                ? html
                : '<a href="${href.startsWith('#') ? EpubBuilder.linkTo(href.substring(1)) : escapeHtml(href)}">$html</a>',
          );
        case 'text:bookmark' || 'text:bookmark-start':
          if (node.getAttribute('text:name') case final name?) {
            _builder.anchor(name);
            output.write('<a id="${escapeHtml(name)}"></a>');
          }
        case 'text:note':
          final body = node.childElements
              .where((e) => e.name.local == 'note-body')
              .firstOrNull;
          _notes.add('');
          final number = _notes.length;
          _notes[number - 1] = [
            for (final part in body?.childElements ?? const <XmlElement>[])
              _inline(part),
          ].join('<br>');
          output.write(
            '<a epub:type="noteref" '
            'href="${EpubBuilder.linkTo('kuchie-note-$number')}">'
            '<sup>$number</sup></a>',
          );
        case 'text:ruby':
          final parts = {
            for (final part in node.childElements)
              part.name.local: _inline(part),
          };
          output.write(
            '<ruby>${parts['ruby-base'] ?? ''}'
            '<rt>${parts['ruby-text'] ?? ''}</rt></ruby>',
          );
        case 'draw:frame':
          output.write(_frame(node));
        case 'office:annotation' || 'office:annotation-end':
          break;
        case _:
          output.write(_inline(node));
      }
    }
    return output.toString();
  }

  String _frame(XmlElement frame) {
    for (final picture in frame.childElements) {
      if (picture.name.qualified == 'draw:text-box') {
        final output = StringBuffer();
        _write(picture, output.write);
        // Inside a paragraph, so its own become lines.
        return output
            .toString()
            .replaceAll(RegExp('<p[^>]*>'), '')
            .replaceAll('</p>', '<br>');
      }
      if (picture.name.qualified != 'draw:image') continue;
      final name = picture.getAttribute('xlink:href');
      if (name == null) continue;
      final address = _pictures.putIfAbsent(name, () {
        final bytes = _book.read(name.replaceFirst('./', ''));
        return bytes == null ? null : _builder.picture(bytes);
      });
      if (address != null) return '<img src="$address" alt="">';
    }
    return '';
  }
}
