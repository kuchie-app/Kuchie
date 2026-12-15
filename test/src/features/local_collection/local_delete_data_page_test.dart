import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/presentation/local_settings.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';

/// Delete data on iOS: a red row on Storage, then a pick of what to remove
/// with check circles, and a red button that waits for a pick.
void main() {
  testWidgets('iOS: check circles, a footer and a red button', (tester) async {
    final directory = Directory.systemTemp.createTempSync('delete-data');
    addTearDown(() => directory.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final services = fakeLocalCollectionServices(directory);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          ...localCollectionOverrides(services),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SettingsGroupCard(
              children: [
                LocalDeleteDataRow(services: services, onDeleted: () {}),
              ],
            ),
          ),
        ),
      ),
    );

    // On Storage: red text and a chevron, no icon before it.
    expect(find.byType(SettingsChevron), findsOneWidget);
    await tester.tap(find.text('Delete data'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byIcon(FluentIcons.circle_24_regular), findsNWidgets(4));
    expect(find.byType(SettingsIconTile), findsNWidgets(4));
    SettingsPillButton button() =>
        tester.widget<SettingsPillButton>(find.byType(SettingsPillButton));
    expect(button().destructive, isTrue);
    expect(button().onPressed, isNull, reason: 'nothing picked yet');

    await tester.tap(find.text('Covers and cache'));
    await tester.pump();
    expect(find.byIcon(FluentIcons.checkmark_circle_24_filled), findsOneWidget);
    expect(button().onPressed, isNotNull);

    await tester.tap(find.text('Covers and cache'));
    await tester.pump();
    expect(button().onPressed, isNull, reason: 'picked off again');
  });
}
