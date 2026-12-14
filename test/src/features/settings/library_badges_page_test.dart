import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/library_display/library_display_settings.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:kuchie/src/widgets/manga_cover/widgets/manga_badges.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Badges page's cover is a library cover at its real size, and its
/// badges are the library's own size, so three of them fit as they do on a
/// real cover.
void main() {
  testWidgets('the preview cover and badges are at their real size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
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
    await tester.tap(find.text('Badges'));
    await tester.pumpAndSettle();

    // Unread, Downloaded and Number of sources all show by default.
    final preview = find.byType(MangaBadgePreview);
    expect(preview, findsOneWidget);
    final cover = tester.getSize(
      find.ancestor(of: preview, matching: find.byType(Container)).first,
    );
    expect(cover, const Size(150, 225));
    // Not blown up: as drawn on screen, a strip is the library's 20pt.
    final drawn = tester.getRect(preview);
    expect(drawn.height, 20);
    // Three badges take about half the cover, not its whole top.
    expect(drawn.width, lessThan(cover.width * .7));
  });
}
