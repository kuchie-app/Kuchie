// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:intl/intl.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import 'graphql/__generated__/fragment.graphql.dart';

typedef ChapterDto = Fragment$ChapterDto;

/// Marks a row of a list made of several sources, which only lives in memory.
const mergedChapterMetaKey = 'kuchie_merged';

/// Its value while one of the sources has the chapter itself bookmarked.
const mergedChapterBookmarked = 'bookmarked';

/// Marks a chapter whose source gives no number; its number only says where
/// it stands in the list. Never stored.
const unnumberedChapterMetaKey = 'kuchie_unnumbered';

/// Marks a book of flowing text, whose page number is the percentage read.
const bookChapterMetaKey = 'kuchie_book';

final _chapterNumberFormat = NumberFormat('#.###', 'en_US');

typedef ChapterWithMangaDto = Fragment$ChapterWithMangaDto;

extension ChapterExtension on Fragment$ChapterDto {
  /// A book of flowing text, read by percentage rather than by page.
  bool get isBook => meta.any((entry) => entry.key == bookChapterMetaKey);

  bool query([String? query]) {
    return name.query(query) || index == int.tryParse(query ?? '');
  }

  int get index => sourceOrder;

  String get formattedChapterNumber =>
      _chapterNumberFormat.format(chapterNumber);

  /// Whether this row is of a list several sources share, numbered by its
  /// place in that list.
  bool get isMerged => meta.any((meta) => meta.key == mergedChapterMetaKey);

  bool get hasReadingProgress =>
      user.isRead || user.lastPageRead > 0 || user.lastReadAt != '0';

  Map<String, String> get metaData => {
    for (final metaItem in meta) metaItem.key: metaItem.value,
  };
}
