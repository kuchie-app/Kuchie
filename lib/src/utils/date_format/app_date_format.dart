// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../constants/db_keys.dart';
import '../mixin/shared_preferences_client_mixin.dart';

part 'app_date_format.g.dart';

/// Date patterns offered in Appearance. '' follows the app language.
const kAppDatePatterns = [
  '',
  'dd/MM/yy',
  'MM/dd/yy',
  'yyyy-MM-dd',
  'dd MMM yyyy',
  'MMM dd, yyyy',
];

@riverpod
class AppDatePattern extends _$AppDatePattern
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.dateFormat);
}

@riverpod
class AppRelativeTimestamps extends _$AppRelativeTimestamps
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.relativeTimestamps);
}

/// How the app writes dates: chapter uploads, updates, history.
@immutable
class AppDateFormat {
  const AppDateFormat({this.pattern = '', this.relative = true});

  final String pattern;

  /// Recent dates read as Today / Yesterday / N days ago.
  final bool relative;

  /// [date] in the chosen pattern, or the language's medium date. A pattern
  /// no longer offered falls back too.
  String format(DateTime date, String locale) {
    final known = kAppDatePatterns.contains(pattern) ? pattern : '';
    final formatter = known.isEmpty
        ? DateFormat.yMMMd(locale)
        : DateFormat(known, locale);
    return formatter.format(date);
  }

  @override
  bool operator ==(Object other) =>
      other is AppDateFormat &&
      other.pattern == pattern &&
      other.relative == relative;

  @override
  int get hashCode => Object.hash(pattern, relative);
}

/// Hands the date settings to every date below, which redraws when they
/// change. Always mounted, so changing them never remounts the app.
class AppDateFormatScope extends ConsumerWidget {
  const AppDateFormatScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _AppDateFormatData(
    format: AppDateFormat(
      pattern: ref.watch(appDatePatternProvider) ?? '',
      relative: ref.watch(appRelativeTimestampsProvider) ?? true,
    ),
    child: child,
  );
}

class _AppDateFormatData extends InheritedWidget {
  const _AppDateFormatData({required this.format, required super.child});

  final AppDateFormat format;

  @override
  bool updateShouldNotify(_AppDateFormatData old) => format != old.format;
}

extension AppDateFormatContext on BuildContext {
  /// The date settings; defaults outside the app (tests, overlays).
  AppDateFormat get appDateFormat =>
      dependOnInheritedWidgetOfExactType<_AppDateFormatData>()?.format ??
      const AppDateFormat();
}
