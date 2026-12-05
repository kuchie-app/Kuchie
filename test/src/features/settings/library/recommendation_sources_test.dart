import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/data/recommendations/recommendation_repository.dart';
import 'package:kuchie/src/features/settings/presentation/appearance/widgets/show_recommendations/show_recommendations_tile.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/series_page/series_page_settings.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Each recommendation source has its own switch, on until turned off.
void main() {
  testWidgets('series page settings list every source, all on', (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: SeriesPageSettings()),
          ),
        ),
      ),
    );
    expect(find.text('Recommendation sources'), findsOneWidget);
    final tiles = find.descendant(
      of: find.byType(RecommendationSourceTiles),
      matching: find.byType(Switch),
    );
    expect(tiles, findsNWidgets(recommendationSources.length));
    for (final element in tiles.evaluate()) {
      expect((element.widget as Switch).value, isTrue);
    }

    final anilist = recommendationSources.first;
    await tester.tap(tiles.first);
    await tester.pump();
    expect(container.read(disabledRecommendationSourcesProvider), [
      anilist.key,
    ]);
    expect((tiles.evaluate().first.widget as Switch).value, isFalse);

    // Hiding recommendations hides their sources too.
    container.read(showRecommendationsProvider.notifier).update(false);
    await tester.pump();
    expect(find.text('Recommendation sources'), findsNothing);
  });
}
