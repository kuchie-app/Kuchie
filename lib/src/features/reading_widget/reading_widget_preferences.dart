// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../constants/db_keys.dart';
import '../../constants/enum.dart';
import '../../utils/mixin/shared_preferences_client_mixin.dart';

part 'reading_widget_preferences.g.dart';

/// How the medium and large widgets look.
@riverpod
class ReadingWidgetStyleKey extends _$ReadingWidgetStyleKey
    with SharedPreferenceEnumClientMixin<ReadingWidgetStyle> {
  @override
  ReadingWidgetStyle? build() => initialize(
    DBKeys.readingWidgetStyle,
    enumList: ReadingWidgetStyle.values,
  );
}

/// A finished chapter offers the next one on the widget.
@riverpod
class ReadingWidgetNextChapter extends _$ReadingWidgetNextChapter
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.readingWidgetNextChapter);
}
