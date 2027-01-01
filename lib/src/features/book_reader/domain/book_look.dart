// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../constants/enum.dart';

/// How a book's text looks.
@immutable
class BookLook {
  const BookLook({
    required this.fontSize,
    required this.font,
    required this.spacing,
    required this.paper,
    required this.scroll,
    required this.animated,
  });

  static const minFontSize = 12;
  static const maxFontSize = 40;

  final int fontSize;
  final BookFont font;
  final BookSpacing spacing;
  final BookPaper paper;

  /// Scrolls through a chapter instead of turning pages.
  final bool scroll;

  /// Pages slide when they turn.
  final bool animated;

  /// As the book's page takes it.
  Map<String, Object> toJson() => {
    'fontSize': fontSize,
    'font': font.name,
    'lineHeight': spacing.lineHeight,
    'colors': {
      'background': _css(paper.background),
      'text': _css(paper.text),
      'link': _css(paper.link),
      // On white paper a book keeps the colours it came with.
      'own': paper == BookPaper.white,
      'dark': paper.isDark,
    },
    'scroll': scroll,
    'animated': animated,
  };

  static String _css(Color color) =>
      '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  @override
  bool operator ==(Object other) =>
      other is BookLook &&
      other.fontSize == fontSize &&
      other.font == font &&
      other.spacing == spacing &&
      other.paper == paper &&
      other.scroll == scroll &&
      other.animated == animated;

  @override
  int get hashCode =>
      Object.hash(fontSize, font, spacing, paper, scroll, animated);
}
