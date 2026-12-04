// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

part of '../custom_extensions.dart';

enum DateGroupKeys implements LocaleEnum {
  today("Today"),
  yesterday("Yesterday"),
  recentlyRead("Recently Read");

  const DateGroupKeys(this.value);

  @override
  final String value;

  static DateGroupKeys? fromValue(String value) {
    return DateGroupKeys.values.where((key) => key.value == value).firstOrNull;
  }

  @override
  String toLocale(BuildContext context) {
    switch (this) {
      case today:
        return context.l10n.today;
      case yesterday:
        return context.l10n.yesterday;
      case recentlyRead:
        return context.l10n.recentlyRead;
    }
  }
}

/// Calendar-day gap: UTC-anchored local dates avoid both rolling-24-hour and DST errors.
int _calendarDaysAgo(DateTime date) {
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  final then = DateTime.utc(date.year, date.month, date.day);
  return today.difference(then).inDays;
}

extension DateTimeExtensions on DateTime {
  String get toDateString => DateFormat.yMMMd().format(this);
  DateTime copyWith({
    int? year,
    int? month,
    int? day,
    int? hour,
    int? minute,
    int? second,
    int? millisecond,
    int? microsecond,
  }) => DateTime(
    year ?? this.year,
    month ?? this.month,
    day ?? this.day,
    hour ?? this.hour,
    minute ?? this.minute,
    second ?? this.second,
    millisecond ?? this.millisecond,
    microsecond ?? this.microsecond,
  );

  DateTime get startOfDay => DateTime(year, month, day);

  bool isSameDay(DateTime date) =>
      day == date.day && month == date.month && year == date.year;

  static DateTime max(DateTime a, DateTime b) => a.compareTo(b) > 0 ? a : b;

  /// Recent days as words, then the date, as set in Appearance.
  String convertToDaysAgo(BuildContext context) {
    final format = context.appDateFormat;
    final locale = context.currentLocale.toLanguageTag();
    if (!format.relative) return format.format(this, locale);
    final daysAgo = _calendarDaysAgo(this);

    if (daysAgo <= 0) {
      return context.l10n.today;
    } else if (daysAgo == 1) {
      return context.l10n.yesterday;
    } else if (daysAgo < 10) {
      return context.l10n.daysAgo(daysAgo);
    } else {
      return format.format(this, locale);
    }
  }

  /// Relative time in minutes/hours, then days; without relative dates, the
  /// date and the clock time.
  String convertToTimeAgo(BuildContext context) {
    final format = context.appDateFormat;
    final locale = context.currentLocale.toLanguageTag();
    if (!format.relative) {
      final time = TimeOfDay.fromDateTime(this).format(context);
      return '${format.format(this, locale)} $time';
    }
    final diff = DateTime.now().difference(this);
    if (diff.inMinutes < 1) {
      return context.l10n.justNow;
    } else if (diff.inMinutes < 60) {
      return context.l10n.minutesAgo(diff.inMinutes);
    } else if (diff.inHours < 24) {
      return context.l10n.hoursAgo(diff.inHours);
    }
    final daysAgo = _calendarDaysAgo(this);
    if (daysAgo <= 1) {
      return context.l10n.yesterday;
    } else if (daysAgo < 10) {
      return context.l10n.daysAgo(daysAgo);
    } else {
      return format.format(this, locale);
    }
  }

  bool get isToday {
    final now = DateTime.now();
    return isSameDay(now);
  }

  bool get isYesterday {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    return isSameDay(yesterday);
  }

  int get daysSinceNow => DateTime.now().difference(this).inDays;

  bool get isWithinPastWeek {
    final days = daysSinceNow;
    return days >= 2 && days < 7;
  }

  /// Non-localized keys for grouping; weekday keys are localized by the UI.
  String get dateGroupKey {
    if (isToday) return DateGroupKeys.today.value;
    if (isYesterday) return DateGroupKeys.yesterday.value;

    if (daysSinceNow < 0) {
      return DateGroupKeys.recentlyRead.value;
    } else if (isWithinPastWeek) {
      return 'week_$weekday';
    } else {
      return toDateString;
    }
  }
}

extension TimeOfDayE on TimeOfDay {
  String _addLeadingZeroIfNeeded(int value) {
    if (value < 10) {
      return '0$value';
    }
    return value.toString();
  }

  String get hhmm {
    return "${_addLeadingZeroIfNeeded(hour)}:${_addLeadingZeroIfNeeded(minute)}";
  }
}
