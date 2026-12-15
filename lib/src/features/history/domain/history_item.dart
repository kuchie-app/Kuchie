// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../../../utils/extensions/custom_extensions.dart';
import '../../manga_book/domain/manga/manga_model.dart';
import '../data/graphql/__generated__/query.graphql.dart';

typedef HistoryItemDto = Fragment$HistoryChapterDto;

extension HistoryMangaCover on Fragment$HistoryChapterDto$manga {
  String get displayTitle => resolveDisplayTitle(
    title: title,
    meta: meta.map((m) => (key: m.key, value: m.value)),
  );

  String get displayCoverUrl => resolveDisplayCover(
    thumbnailUrl: thumbnailUrl,
    meta: meta.map((m) => (key: m.key, value: m.value)),
  );

  String? get coverVersion =>
      displayCoverUrl == thumbnailUrl ? thumbnailUrlLastFetched : null;
}

extension HistoryItemExtension on HistoryItemDto {
  DateTime? get readAt => user.lastReadAt.parseTimestamp;

  String get readDateGroupKey {
    final readDate = readAt;
    if (readDate == null) {
      return DateGroupKeys.recentlyRead.value;
    }

    return readDate.dateGroupKey;
  }
}
