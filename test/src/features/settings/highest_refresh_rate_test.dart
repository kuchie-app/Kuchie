// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/refresh_rate/highest_refresh_rate_tile.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/utils/platform/refresh_rate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final asked = <Object?>[];
  var top = 120.0;

  setUp(() {
    asked.clear();
    forgetRefreshRate();
    debugAndroidOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('kuchie/device'), (
          call,
        ) async {
          if (call.method == 'topRefreshRate') return top;
          if (call.method == 'useTopRefreshRate') asked.add(call.arguments);
          return null;
        });
  });
  tearDown(() => debugAndroidOverride = null);

  test('Android is asked only when the choice changes', () async {
    await useHighestRefreshRate(false);
    expect(asked, isEmpty, reason: 'off is what Android does by itself');
    await useHighestRefreshRate(true);
    await useHighestRefreshRate(true);
    await useHighestRefreshRate(false);
    expect(asked, [true, false]);
  });

  test('the setting is only there when the screen can do more', () async {
    for (final (rate, more) in [
      (60.0, false),
      (59.94, false),
      (60.000004, false),
      (90.0, true),
      (120.0, true),
    ]) {
      top = rate;
      await readAndroidRefreshRate();
      expect(canRaiseRefreshRate, more, reason: '$rate Hz');
    }
    debugAndroidOverride = false;
    expect(canRaiseRefreshRate, isFalse);
    await useHighestRefreshRate(true);
    expect(asked, isEmpty, reason: 'an iPhone asks for the most by itself');
  });

  testWidgets('says what this screen can do and keeps the choice', (
    tester,
  ) async {
    top = 119.88;
    await readAndroidRefreshRate();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          locale: Locale('id'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Material(child: HighestRefreshRateTile()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hingga 120 Hz. Lebih boros baterai.'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.text('Laju layar tertinggi'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(prefs.getBool('highestRefreshRate'), isTrue);
  });
}
