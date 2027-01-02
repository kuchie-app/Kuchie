// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'book_details.dart';

/// Reads the ComicInfo.xml comic apps leave in an archive; null when there
/// is nothing usable in it.
BookDetails? parseComicInfo(Uint8List bytes) {
  final XmlElement root;
  try {
    root = XmlDocument.parse(
      utf8.decode(bytes, allowMalformed: true).replaceFirst('\ufeff', ''),
    ).rootElement;
  } on XmlException {
    return null;
  }
  if (root.name.local != 'ComicInfo') return null;
  String? text(String name) {
    for (final element in root.childElements) {
      if (element.name.local != name) continue;
      final value = element.innerText.trim();
      return value.isEmpty ? null : value;
    }
    return null;
  }

  return BookDetails(
    series: text('Series'),
    title: text('Title'),
    author: text('Writer'),
    artist: text('Penciller'),
    description: text('Summary'),
    rightToLeft: switch (text('Manga')) {
      'YesAndRightToLeft' => true,
      'No' => false,
      _ => null,
    },
  );
}
