// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

part of '../custom_extensions.dart';

extension StringExtensions on String? {
  bool get isNull => this == null;

  bool get isBlank => isNull || this!.isEmpty;

  bool get isNotBlank => !isBlank;

  String ifNull([String value = '']) => isNull ? value : this!;

  String ifBlank([String value = '']) => isBlank ? value : this!;

  String? wrap({String? prefix = " (", String? suffix = ")"}) {
    if (isBlank) return null;
    return "${prefix.ifNull()}$this${suffix.ifNull()}";
  }

  bool hasMatch(String pattern) =>
      (isNull) ? false : RegExp(pattern).hasMatch(this!);

  bool query([String? query]) {
    if (isNull) return false;
    if (query.isBlank) return true;
    // Keyboards leave a space behind a word they completed.
    return this!.toLowerCase().contains(query!.trim().toLowerCase());
  }

  String? get toWebSocket {
    if (isBlank) return null;
    // Anchor the scheme replacement so paths containing http remain intact.
    return this!.replaceFirst(RegExp('^http', caseSensitive: false), 'ws');
  }

  TimeOfDay? get toTimeOfDay {
    if (isBlank) return null;
    final timeList = this!.split(':').map(int.tryParse).filterOutNulls!;
    if (timeList.length != 2) {
      return null;
    }
    return TimeOfDay(hour: timeList.first!, minute: timeList.last!);
  }

  String get toDateString {
    if (isBlank) return "";
    return DateTime.fromMillisecondsSinceEpoch(
      (int.tryParse(this!).getValueOnNullOrNegative()) * 1000,
    ).toDateString;
  }

  static const _year1990 = 631152000000;

  /// Accept epoch milliseconds or seconds; return null for blank, invalid, or unparseable input.
  DateTime? get parseTimestamp {
    if (isBlank) return null;
    final milliseconds = int.tryParse(this!);
    if (milliseconds == null || milliseconds <= 0) return null;

    // Dates before 1990 indicate seconds rather than milliseconds. Compared
    // as numbers: the year of each would look up the time zone.
    final time = milliseconds < _year1990 ? milliseconds * 1000 : milliseconds;
    return time < _year1990 ? null : DateTime.fromMillisecondsSinceEpoch(time);
  }

  int getValueOnNullOrNegative([int i = 0]) =>
      int.tryParse(this ?? '')?.getValueOnNullOrNegative(i) ?? i;
}
