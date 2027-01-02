// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml_events.dart';

import 'book_converter.dart';
import 'book_details.dart';
import 'epub_builder.dart';
import 'file_kind.dart';

const _inline = {
  'strong': 'strong',
  'emphasis': 'em',
  'strikethrough': 's',
  'sub': 'sub',
  'sup': 'sup',
  'code': 'code',
};

/// Containers whose start and end tags become these.
const _blocks = {
  'epigraph': ('<blockquote>', '</blockquote>'),
  'cite': ('<blockquote>', '</blockquote>'),
  'annotation': ('<div>', '</div>'),
  'poem': ('<blockquote class="poem">', '</blockquote>'),
  'stanza': ('<div style="margin:1em 0">', '</div>'),
  'table': ('<table>', '</table>'),
};

/// Reads the FictionBook [text] event by event: with its pictures inside,
/// one can be tens of megabytes, and a tree of it several times that.
Converted convertFb2(String text, EpubBuilder builder) {
  final pictures = _readPictures(text);
  final addresses = <String, String?>{};
  String? pictureTag(XmlStartElementEvent event) {
    final id = _href(event);
    if (id == null) return null;
    final address = addresses.putIfAbsent(id, () {
      final bytes = pictures(id);
      return bytes == null ? null : builder.picture(bytes);
    });
    return address == null ? null : '<img src="$address" alt="">';
  }

  final path = <String>[];
  String? bookTitle;
  String? language;
  String? coverId;
  final authors = <String>[];
  final author = <String>[];
  final description = StringBuffer();
  final value = StringBuffer();

  // Whole blocks are handed to the builder once their outermost element
  // closes, so a part never ends inside one.
  final block = StringBuffer();
  final open = <String>[];
  final heading = StringBuffer();
  final headingText = StringBuffer();
  var titleDepth = 0;
  var sections = 0;
  void flush() {
    if (block.isEmpty) return;
    builder.block(block.toString());
    block.clear();
  }

  var seenBook = false;
  try {
    for (final event in parseEvents(text)) {
      switch (event) {
        case XmlStartElementEvent():
          final name = event.localName;
          if (name == 'FictionBook') seenBook = true;
          if (name == 'binary') {
            if (!event.isSelfClosing) path.add(name);
            continue;
          }
          final inBody = path.contains('body');
          if (!inBody) {
            if (name == 'image' && path.contains('coverpage')) {
              coverId ??= _href(event);
            }
            value.clear();
            if (!event.isSelfClosing) path.add(name);
            if (name == 'author') author.clear();
            continue;
          }
          final id = event.attributes
              .where((attribute) => attribute.localName == 'id')
              .firstOrNull
              ?.value;
          var mark = '';
          if (id != null) {
            if (name == 'section') flush();
            builder.anchor(id);
            mark = ' id="${escapeHtml(id)}"';
          }
          final target = titleDepth > 0 ? heading : block;
          switch (name) {
            case 'section':
              flush();
              sections++;
              if (mark.isNotEmpty) block.write('<a$mark></a>');
            case 'title':
              flush();
              titleDepth++;
              heading.clear();
              headingText.clear();
            case 'p' || 'v' || 'text-author' || 'subtitle' when titleDepth > 0:
              if (heading.isNotEmpty) {
                heading.write('<br>');
                headingText.write(' ');
              }
            case 'p' || 'v':
              target.write('<p$mark>');
            case 'text-author':
              target.write('<p$mark style="text-align:right">');
            case 'subtitle':
              target.write('<h4$mark>');
            case 'empty-line':
              target.write('<br>');
            case 'image':
              if (pictureTag(event) case final tag?) {
                target.write(
                  open.any(const {'p', 'v', 'td', 'th'}.contains)
                      ? tag
                      : '<p style="text-align:center">$tag</p>',
                );
              }
            case 'a':
              final to = _href(event);
              target.write(
                to == null
                    ? '<a>'
                    : '<a href="${EpubBuilder.linkTo(to)}"'
                          '${event.attributes.any((a) => a.value == 'note') ? ' epub:type="noteref"' : ''}>',
              );
            case 'tr' || 'td' || 'th':
              target.write('<$name>');
            case _ when _inline.containsKey(name):
              target.write('<${_inline[name]}>');
            case _ when _blocks.containsKey(name):
              target.write(_blocks[name]!.$1);
          }
          if (event.isSelfClosing) {
            if (name != 'image' && name != 'empty-line') {
              _close(name, titleDepth > 0, target);
            }
            if (name == 'title') titleDepth--;
            if (name == 'section') sections--;
          } else {
            path.add(name);
            open.add(name);
          }
        case XmlEndElementEvent():
          final name = event.localName;
          if (path.isNotEmpty) path.removeLast();
          if (name == 'body') {
            flush();
            continue;
          }
          if (!path.contains('body')) {
            final read = value
                .toString()
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            if (path.contains('title-info')) {
              switch (name) {
                case 'book-title':
                  bookTitle = read;
                case 'lang':
                  language = read;
                case 'first-name' || 'middle-name' || 'last-name' || 'nickname'
                    when path.last == 'author' && read.isNotEmpty:
                  author.add(read);
                case 'author':
                  if (author.isNotEmpty) authors.add(author.join(' '));
                case 'p' when path.contains('annotation'):
                  if (description.isNotEmpty) description.write('\n');
                  description.write(read);
              }
            }
            if (!const {'strong', 'emphasis', 'a'}.contains(name)) {
              value.clear();
            }
            continue;
          }
          if (open.isNotEmpty) open.removeLast();
          switch (name) {
            case 'title':
              titleDepth--;
              if (heading.isNotEmpty) {
                builder.heading(
                  sections.clamp(1, 6),
                  heading.toString(),
                  title: headingText.toString(),
                );
              }
            case 'section':
              sections--;
              flush();
            case _:
              _close(name, titleDepth > 0, titleDepth > 0 ? heading : block);
              // Directly in a section or body: a whole block is done.
              if (titleDepth == 0 && (open.isEmpty || open.last == 'section')) {
                flush();
              }
          }
        case XmlTextEvent(value: final words) ||
                XmlCDATAEvent(value: final words)
            when path.isNotEmpty && path.last != 'binary':
          if (!path.contains('body')) {
            value.write(words);
          } else if (titleDepth > 0) {
            if (words.trim().isEmpty && open.last == 'title') continue;
            heading.write(escapeHtml(words));
            headingText.write(words);
          } else if (words.trim().isNotEmpty ||
              open.isNotEmpty && open.last != 'section') {
            block.write(escapeHtml(words));
          }
        default:
      }
    }
  } on FormatException {
    // Cut short: what came before still reads.
    if (!seenBook || builder.isEmpty) {
      throw const ImportException(ImportProblem.damaged);
    }
  }
  flush();
  return (
    details: BookDetails(
      title: bookTitle == null || bookTitle.isEmpty ? null : bookTitle,
      author: authors.isEmpty ? null : authors.toSet().join(', '),
      description: description.isEmpty ? null : description.toString(),
    ),
    cover: coverId == null ? null : pictures(coverId),
    language: language == null || language.isEmpty ? null : language,
  );
}

void _close(String name, bool inTitle, StringBuffer target) {
  switch (name) {
    case 'p' || 'v' || 'text-author':
      if (!inTitle) target.write('</p>');
    case 'subtitle':
      if (!inTitle) target.write('</h4>');
    case 'a' || 'tr' || 'td' || 'th':
      target.write('</$name>');
    case _ when _inline.containsKey(name):
      target.write('</${_inline[name]}>');
    case _ when _blocks.containsKey(name):
      target.write(_blocks[name]!.$2);
  }
}

String? _href(XmlStartElementEvent event) {
  for (final attribute in event.attributes) {
    if (attribute.localName == 'href' && attribute.value.startsWith('#')) {
      return attribute.value.substring(1);
    }
  }
  return null;
}

/// Finds the pictures at the end of the file, decoding one only when it is
/// asked for.
Uint8List? Function(String id) _readPictures(String text) {
  final places = <String, (int, int)>{};
  final start = RegExp(r'<(?:\w+:)?binary\b([^>]*)>');
  final id = RegExp(r'''\bid\s*=\s*["']([^"']+)["']''');
  var at = 0;
  while (true) {
    final match = start.allMatches(text, at).firstOrNull;
    if (match == null) break;
    final end = text.indexOf('<', match.end);
    if (end < 0) break;
    if (id.firstMatch(match.group(1)!) case final name?) {
      places[name.group(1)!] = (match.end, end);
    }
    at = end;
  }
  return (name) {
    final place = places[name];
    if (place == null) return null;
    try {
      return base64.decode(
        base64.normalize(
          text.substring(place.$1, place.$2).replaceAll(RegExp(r'\s+'), ''),
        ),
      );
    } on FormatException {
      return null;
    }
  };
}
