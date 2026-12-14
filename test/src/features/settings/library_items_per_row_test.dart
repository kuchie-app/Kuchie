import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/library_display/library_display_settings.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Items per row in the iOS Settings style, on a phone and an iPad: its
/// arrow is the size of the other chevrons and in their column, and − / +
/// are one iOS stepper.
void main() {
  for (final (name, size) in [
    ('iPhone', const Size(390, 844)),
    ('iPad', const Size(820, 1180)),
  ]) {
    testWidgets('$name: the arrow lines up, the stepper works', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.iOS),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) =>
                MotionTierScope(tier: MotionTier.off, child: child!),
            home: Scaffold(
              body: ListView(
                children: [
                  SettingsGroupCard(
                    children: libraryDisplayTiles(DisplayMode.grid),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Same size and column as the Badges row's chevron.
      final arrow = find.byIcon(FluentIcons.chevron_down_16_regular);
      final chevron = find.byIcon(FluentIcons.chevron_right_16_regular).last;
      expect(arrow, findsOneWidget);
      expect(tester.getSize(arrow), tester.getSize(chevron));
      expect(
        tester.getCenter(arrow).dx,
        moreOrLessEquals(tester.getCenter(chevron).dx, epsilon: 1),
      );

      // One iOS stepper, not two round buttons.
      expect(find.byType(IconButton), findsNothing);
      final more = find.byTooltip('Increase');
      final less = find.byTooltip('Decrease');
      expect(more, findsOneWidget);
      // The badges' preview has numbers too: look in this row only.
      Finder inRow(String text) => find.descendant(
        of: find.widgetWithText(ListTile, 'Items per row'),
        matching: find.text(text),
      );
      final before = int.parse(
        tester
            .widgetList<Text>(
              find.descendant(
                of: find.widgetWithText(ListTile, 'Items per row'),
                matching: find.textContaining(RegExp(r'^\d+$')),
              ),
            )
            .first
            .data!,
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(inRow('${before + 1}'), findsOneWidget);
      await tester.tap(less);
      await tester.pumpAndSettle();
      expect(inRow('$before'), findsOneWidget);

      // The arrow still opens Portrait and Landscape, each with a stepper.
      await tester.tap(find.text('Items per row'));
      await tester.pumpAndSettle();
      expect(find.text('Portrait'), findsOneWidget);
      expect(find.text('Landscape'), findsOneWidget);
      expect(find.byTooltip('Increase'), findsNWidgets(2));
    });
  }
}
