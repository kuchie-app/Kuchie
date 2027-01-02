// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';

import '../../local_collection/data/files/local_document.dart';

/// What the screen shows of a book.
@immutable
class BookSpot {
  const BookSpot({
    required this.place,
    required this.percent,
    this.chapter = '',
    this.href,
    this.text = '',
    this.mark,
  });

  factory BookSpot.fromJson(Map<dynamic, dynamic> json) => BookSpot(
    place: json['place'] as String? ?? '',
    percent: ((json['percent'] as num?) ?? 0).toInt().clamp(0, bookProgressEnd),
    chapter: json['chapter'] as String? ?? '',
    href: json['href'] as String?,
    text: json['text'] as String? ?? '',
    mark: json['mark'] as String?,
  );

  /// Where it is, as the book's page finds it again.
  final String place;
  final int percent;

  /// The chapter it is in, as the contents list calls it, and where that is.
  final String chapter;
  final String? href;

  /// The first words on it.
  final String text;

  /// The bookmark on it, if there is one.
  final String? mark;

  /// The last page of a long book can end just short of 100%.
  bool get finished => percent >= bookProgressEnd - 1;

  BookSpot copyWith({int? percent, String? Function()? mark}) => BookSpot(
    place: place,
    percent: percent ?? this.percent,
    chapter: chapter,
    href: href,
    text: text,
    mark: mark == null ? this.mark : mark(),
  );
}

/// A line of a book's contents, [depth] levels in.
typedef BookChapter = ({String label, String? href, int depth});

/// The contents as the book's page sends them, one line after the other.
List<BookChapter> bookChaptersFrom(Object? json, [int depth = 0]) => [
  if (json is List)
    for (final item in json)
      if (item is Map) ...[
        if (item['label'] case final String label when label.isNotEmpty)
          (label: label, href: item['href'] as String?, depth: depth),
        if (depth < 8) ...bookChaptersFrom(item['items'], depth + 1),
      ],
];
