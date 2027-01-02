// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A page of a chapter, counted from 0.
typedef ReaderPlace = ({
  int mangaId,
  int chapterId,

  /// The chapter's own number; negative without one.
  double number,
  String scanlatorGroup,
  int page,
});

/// Where the reader was before jumping to a bookmark, and where that led.
typedef ReaderJump = ({ReaderPlace from, int chapterId, int page});

/// The way back after a jump to a bookmark. The reader keeps it while it is
/// open, also as one chapter takes another's place.
class ReaderReturn extends Notifier<ReaderJump?> {
  @override
  ReaderJump? build() => null;

  /// Going from one bookmark straight to the next still leads back to where
  /// the reading stopped.
  void jumped(ReaderPlace from, {required int chapterId, required int page}) {
    if (from.chapterId == chapterId && from.page == page) return;
    final last = state;
    final readOn =
        last == null ||
        last.chapterId != from.chapterId ||
        last.page != from.page;
    state = (from: readOn ? from : last.from, chapterId: chapterId, page: page);
  }

  void clear() => state = null;
}

final readerReturnProvider =
    NotifierProvider.autoDispose<ReaderReturn, ReaderJump?>(ReaderReturn.new);

/// Where the button back leads for a reader at [page] of [chapterId]; null
/// without a jump, or once it is there again.
ReaderPlace? readerWayBack(
  ReaderJump? jump, {
  required int chapterId,
  required int page,
}) {
  if (jump == null || jump.chapterId != chapterId) return null;
  final from = jump.from;
  return from.chapterId == chapterId && from.page == page ? null : from;
}
