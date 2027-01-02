// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart' show listEquals;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../domain/chapter/chapter_model.dart';
import '../../../domain/next_update/next_update_predictor.dart';
import 'manga_details_controller.dart';

part 'next_update_controller.g.dart';

/// Null when no chapters are available for a release prediction.
@riverpod
NextUpdatePrediction? mangaNextUpdate(Ref ref, {required int mangaId}) {
  // Only the dates, so that marking chapters as read predicts nothing anew.
  final dates = ref.watch(
    mangaChapterListProvider(mangaId: mangaId).select(
      (chapters) => _Dates([
        for (final c in chapters.value ?? const <ChapterDto>[])
          (
            uploadMs: int.tryParse(c.uploadDate) ?? 0,
            fetchMs: int.tryParse(c.fetchedAt) ?? 0,
          ),
      ]),
    ),
  );
  return dates.releases.isEmpty ? null : predictNextUpdate(dates.releases);
}

class _Dates {
  const _Dates(this.releases);

  final List<ChapterRelease> releases;

  @override
  bool operator ==(Object other) =>
      other is _Dates && listEquals(releases, other.releases);

  @override
  int get hashCode => Object.hash(releases.length, releases.firstOrNull);
}
