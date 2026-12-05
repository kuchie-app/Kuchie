// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/date_format/app_date_format.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late BuildContext context;

  Future<void> pump(
    WidgetTester tester, [
    Map<String, Object> prefs = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(prefs);
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AppDateFormatScope(
            child: Builder(
              builder: (ctx) {
                context = ctx;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('convertToDaysAgo', () {
    testWidgets('counts calendar days, not elapsed hours', (tester) async {
      await pump(tester);
      final now = DateTime.now();
      final earlyToday = DateTime(now.year, now.month, now.day, 0, 0, 1);
      expect(now.convertToDaysAgo(context), 'Today');
      expect(earlyToday.convertToDaysAgo(context), 'Today');

      // Calendar-day counting, not a rolling 24h count: from 23:59:59
      // yesterday, elapsed time stays under 24h for almost all of today.
      final lateYesterday = DateTime(
        now.year,
        now.month,
        now.day - 1,
        23,
        59,
        59,
      );
      expect(lateYesterday.convertToDaysAgo(context), 'Yesterday');

      final lateTwoDaysAgo = DateTime(
        now.year,
        now.month,
        now.day - 2,
        23,
        59,
        59,
      );
      expect(lateTwoDaysAgo.convertToDaysAgo(context), '2 days ago');
      expect(lateTwoDaysAgo.convertToTimeAgo(context), '2 days ago');
    });
  });

  group('date settings', () {
    final old = DateTime(2024, 3, 7, 9, 5);

    testWidgets('older dates follow the chosen pattern', (tester) async {
      await pump(tester, {DBKeys.dateFormat.name: 'yyyy-MM-dd'});
      expect(old.convertToDaysAgo(context), '2024-03-07');
    });

    testWidgets('the language default is the medium date', (tester) async {
      await pump(tester);
      expect(old.convertToDaysAgo(context), 'Mar 7, 2024');
    });

    testWidgets('relative off writes even today as a date', (tester) async {
      await pump(tester, {
        DBKeys.dateFormat.name: 'dd/MM/yy',
        DBKeys.relativeTimestamps.name: false,
      });
      final now = DateTime.now();
      final today = AppDateFormat(pattern: 'dd/MM/yy').format(now, 'en');
      expect(now.convertToDaysAgo(context), today);
      expect(now.convertToTimeAgo(context), startsWith('$today '));
    });

    testWidgets('a pattern no longer offered falls back', (tester) async {
      await pump(tester, {DBKeys.dateFormat.name: 'nonsense'});
      expect(old.convertToDaysAgo(context), 'Mar 7, 2024');
    });
  });
}
