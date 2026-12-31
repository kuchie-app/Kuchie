// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';
import 'dart:typed_data';

import 'package:markdown/markdown.dart' as md;

import 'book_details.dart';
import 'docx_converter.dart';
import 'ebook_details.dart';
import 'epub_builder.dart';
import 'fb2_converter.dart';
import 'file_kind.dart';
import 'odt_converter.dart';
import 'rtf_converter.dart';
import 'zip_book.dart';

/// Text files hold no pictures, so this is a very long book.
const maxTextBytes = 64 * 1024 * 1024;

extension TextKind on FileKind {
  /// Read as text in whatever encoding the file has. RTF and the ZIP
  /// formats say theirs themselves.
  bool get needsText => switch (this) {
    FileKind.text ||
    FileKind.markdown ||
    FileKind.html ||
    FileKind.fb2 ||
    FileKind.fb2Zip => true,
    _ => false,
  };
}

Uint8List readZippedFb2(String path) {
  final book = ZipBook.openSync(path);
  final name = book.names.firstWhere(
    (name) => name.toLowerCase().endsWith('.fb2'),
    orElse: () => throw const ImportException(ImportProblem.damaged),
  );
  return book.read(name, max: maxTextBytes) ??
      (throw const ImportException(ImportProblem.tooLarge));
}

/// Writes the document at [source] as an EPUB at [target]. [text] is its
/// content for the kinds that need it. Blocks, so it runs off the UI
/// isolate.
EbookInfo convertToEpub(
  FileKind kind, {
  required String source,
  required String target,
  required String name,
  String? text,
}) {
  final builder = EpubBuilder(target);
  var finished = false;
  try {
    final converted = switch (kind) {
      FileKind.text => _convertText(text!, builder),
      FileKind.markdown => _convertMarkdown(text!, builder),
      FileKind.html => _convertHtml(text!, builder),
      FileKind.fb2 || FileKind.fb2Zip => convertFb2(text!, builder),
      FileKind.docx => convertDocx(ZipBook.openSync(source), builder),
      FileKind.odt => convertOdt(ZipBook.openSync(source), builder),
      FileKind.rtf => convertRtf(File(source).readAsBytesSync(), builder),
      _ => throw ArgumentError.value(kind),
    };
    if (builder.isEmpty) throw const ImportException(ImportProblem.noPages);
    builder.finish(converted.details, name: name, language: converted.language);
    finished = true;
    return (details: converted.details, cover: converted.cover);
  } finally {
    if (!finished) builder.abandon();
  }
}

/// What a converter learned besides the text it wrote.
typedef Converted = ({BookDetails details, Uint8List? cover, String? language});

const Converted _nothingKnown = (
  details: BookDetails(),
  cover: null,
  language: null,
);

/// "Chapter 3", "Bab 3", "Глава 3", "第三章" and the like, alone on a line.
final _chapterLine = RegExp(
  r'^\s*(?:(?:chapter|part|book|volume|bab|bagian|cap[ií]tulo|chapitre|kapitel|capitolo|глава|часть|том)\s+[\divxlcdm]+\b.{0,60}'
  r'|(?:prologue|epilogue|prolog|epilog|пролог|эпилог|序章|終章|终章|プロローグ|エピローグ|楔子|尾声)\s*'
  r'|第[\s\d０-９一二三四五六七八九十百千零〇两]{1,9}[章回話话节節卷部集].{0,40}'
  r'|제\s*\d+\s*[장화권부].{0,40})$',
  caseSensitive: false,
);

Converted _convertText(String text, EpubBuilder builder) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp('[\u0000-\u0008\u000b\u000e-\u001f]'), '')
      .split('\n');
  // A file wrapped at a fixed width has its paragraphs between empty
  // lines; in any other each line is a paragraph.
  var filled = 0;
  var empty = 0;
  var wide = 0;
  for (final line in lines) {
    final length = line.trimRight().length;
    if (length == 0) {
      empty++;
    } else {
      filled++;
      if (length > 90) wide++;
    }
  }
  final wrapped = filled > 20 && wide * 50 < filled && empty * 25 > filled;
  final paragraph = StringBuffer();
  void end() {
    if (paragraph.isEmpty) return;
    builder.block('<p>${escapeHtml(paragraph.toString())}</p>');
    paragraph.clear();
  }

  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      end();
      continue;
    }
    if (_chapterLine.hasMatch(trimmed) && paragraph.isEmpty) {
      builder.heading(2, escapeHtml(trimmed), title: trimmed);
      continue;
    }
    if (paragraph.isNotEmpty) paragraph.write(' ');
    paragraph.write(trimmed);
    if (!wrapped) end();
  }
  end();
  return _nothingKnown;
}

Converted _convertMarkdown(String text, EpubBuilder builder) {
  final document = md.Document(extensionSet: md.ExtensionSet.gitHubWeb);
  String? title;
  for (final node in document.parse(text)) {
    final level = node is md.Element
        ? int.tryParse(node.tag.replaceFirst('h', ''))
        : null;
    if (level != null) {
      final heading = node.textContent;
      if (level == 1) title ??= heading.trim();
      builder.heading(
        level,
        md.renderToHtml((node as md.Element).children ?? const []),
        title: heading,
      );
    } else {
      final html = md.renderToHtml([node]);
      if (html.trim().isNotEmpty) builder.block(html);
    }
  }
  return (
    details: BookDetails(title: title == null || title.isEmpty ? null : title),
    cover: null,
    language: null,
  );
}

/// A web page is kept as it is but for what the reader doesn't show: its
/// scripts, styles from elsewhere and embedded pages.
Converted _convertHtml(String text, EpubBuilder builder) {
  String? found(String pattern) {
    final value = RegExp(
      pattern,
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text)?.group(1);
    final plain = value == null
        ? ''
        : plainText(value).replaceAll(RegExp(r'\s+'), ' ');
    return plain.isEmpty ? null : plain;
  }

  final title = found(r'<title[^>]*>(.*?)</title>');
  final language = found(r'''<html[^>]*\slang\s*=\s*["']([\w-]+)''');
  var body =
      RegExp(
        r'<body[^>]*>(.*?)(?:</body>|$)',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(text)?.group(1) ??
      text;
  body = body.replaceAll(
    RegExp(
      r'<!--.*?-->|<(script|style|iframe|object|noscript|svg|form|nav)\b.*?</\1\s*>|<(?:link|meta|base|embed)\b[^>]*>',
      caseSensitive: false,
      dotAll: true,
    ),
    '',
  );
  if (body.trim().isEmpty) throw const ImportException(ImportProblem.noPages);
  // Headings divide it; the text between them goes over untouched.
  final headings = RegExp(
    r'<h([1-6])\b[^>]*>(.*?)</h\1\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  final nested = RegExp(
    r'<(?:table|blockquote|ul|ol|div|section|article|main)\b',
    caseSensitive: false,
  );
  // A part that ended inside an element would leave it open.
  builder.undivided = nested.hasMatch(body);
  var at = 0;
  for (final match in headings.allMatches(body)) {
    final before = body.substring(at, match.start);
    if (before.trim().isNotEmpty) builder.block(before);
    builder.heading(
      int.parse(match.group(1)!),
      match.group(2)!,
      title: plainText(match.group(2)!),
    );
    at = match.end;
  }
  final rest = body.substring(at);
  if (rest.trim().isNotEmpty) builder.block(rest);
  return (
    details: BookDetails(title: title, author: _metaAuthor(text)),
    cover: null,
    language: language,
  );
}

String? _metaAuthor(String html) {
  final value = RegExp(
    r'''<meta[^>]*name\s*=\s*["']author["'][^>]*content\s*=\s*["']([^"']+)''',
    caseSensitive: false,
  ).firstMatch(html)?.group(1)?.trim();
  return value == null || value.isEmpty ? null : plainText(value);
}
