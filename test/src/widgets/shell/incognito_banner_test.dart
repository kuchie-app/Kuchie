import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/settings/presentation/incognito/incognito_mode.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/shell/incognito_banner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpBanner(WidgetTester tester, {required bool insetTop}) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    container.read(incognitoModeProvider.notifier).set(true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            // An iPhone with a Dynamic Island.
            data: const MediaQueryData(padding: EdgeInsets.only(top: 62)),
            child: Scaffold(
              body: Column(
                children: [
                  IncognitoBanner(insetTop: insetTop),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'on top of the screen the banner text clears the Dynamic Island',
    (tester) async {
      await pumpBanner(tester, insetTop: true);
      final label = find.text('Incognito mode');
      expect(label, findsOneWidget);
      expect(tester.getTopLeft(label).dy, greaterThanOrEqualTo(62));
    },
  );

  testWidgets('elsewhere the banner adds no top inset', (tester) async {
    await pumpBanner(tester, insetTop: false);
    expect(tester.getTopLeft(find.text('Incognito mode')).dy, lessThan(62));
  });
}
