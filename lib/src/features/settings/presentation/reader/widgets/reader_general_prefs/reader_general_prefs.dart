// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../../constants/db_keys.dart';
import '../../../../../../constants/enum.dart';
import '../../../../../../utils/mixin/shared_preferences_client_mixin.dart';

part 'reader_general_prefs.g.dart';

/// flashDuration slider ticks → milliseconds.
const kFlashMsPerTick = 100;

@riverpod
class ReaderBackgroundColorKey extends _$ReaderBackgroundColorKey
    with SharedPreferenceEnumClientMixin<ReaderBackgroundColor> {
  @override
  ReaderBackgroundColor? build() => initialize(
    DBKeys.readerBackgroundColor,
    enumList: ReaderBackgroundColor.values,
  );
}

@riverpod
class PageSharpenKey extends _$PageSharpenKey
    with SharedPreferenceEnumClientMixin<PageSharpen> {
  @override
  PageSharpen? build() =>
      initialize(DBKeys.pageSharpen, enumList: PageSharpen.values);
}

@riverpod
class ShowPageNumber extends _$ShowPageNumber
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.showPageNumber);
}

@riverpod
class LandscapeVerticalSeekbar extends _$LandscapeVerticalSeekbar
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.landscapeVerticalSeekbar);
}

@riverpod
class ReaderFullscreen extends _$ReaderFullscreen
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.readerFullscreen);
}

@riverpod
class DrawUnderCutout extends _$DrawUnderCutout
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.drawUnderCutout);
}

@riverpod
class ReadWithLongTap extends _$ReadWithLongTap
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.readWithLongTap);
}

/// OFF minimizes the between-chapter transition in the continuous paged viewer.
@riverpod
class AlwaysShowChapterTransition extends _$AlwaysShowChapterTransition
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.alwaysShowChapterTransition);
}

/// Suggests what to read next after a series' last available chapter.
@riverpod
class RecommendAfterLastChapter extends _$RecommendAfterLastChapter
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.recommendAfterLastChapter);
}

@riverpod
class FlashOnPageChange extends _$FlashOnPageChange
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.flashOnPageChange);
}

/// Slider ticks 1..15, each 100 ms of flash.
@riverpod
class FlashDuration extends _$FlashDuration
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.flashDuration);
}

/// Flash every Nth page change, 1..10.
@riverpod
class FlashPageInterval extends _$FlashPageInterval
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.flashPageInterval);
}

/// Pages after the one on screen loaded ahead, and translated when
/// translation is on: 1..15.
@riverpod
class ReaderPagesAhead extends _$ReaderPagesAhead
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.readerPagesAhead);
}

@riverpod
class FlashColorKey extends _$FlashColorKey
    with SharedPreferenceEnumClientMixin<FlashColor> {
  @override
  FlashColor? build() =>
      initialize(DBKeys.flashColor, enumList: FlashColor.values);
}

/// Holding a finger on a webtoon scrolls it; replaces the long-tap menu there.
@riverpod
class HoldToScroll extends _$HoldToScroll
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.holdToScroll);
}

@riverpod
class ScrollIndicator extends _$ScrollIndicator
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.scrollIndicator);
}

/// Off reads every release of a chapter instead of one per chapter.
@riverpod
class SkipDuplicateChapters extends _$SkipDuplicateChapters
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.skipDuplicateChapters);
}

@riverpod
class FloatingStartButton extends _$FloatingStartButton
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.floatingStartButton);
}

@riverpod
class PageTurnAnimationKey extends _$PageTurnAnimationKey
    with SharedPreferenceEnumClientMixin<PageTurnAnimation> {
  @override
  PageTurnAnimation? build() =>
      initialize(DBKeys.pageTurnAnimation, enumList: PageTurnAnimation.values);
}

@riverpod
class ReaderSwipeBackKey extends _$ReaderSwipeBackKey
    with SharedPreferenceEnumClientMixin<ReaderSwipeBack> {
  @override
  ReaderSwipeBack? build() =>
      initialize(DBKeys.readerSwipeBack, enumList: ReaderSwipeBack.values);
}
