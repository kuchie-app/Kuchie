import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_service.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_translation/reader_translation_page.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/widgets/compact_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester,
    PageTranslationCapabilities capabilities, {
    bool enabled = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (enabled) DBKeys.pageTranslation.name: true,
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pageTranslationCapabilitiesProvider.overrideWith(
          (ref) async => capabilities,
        ),
        pageTranslationTargetProvider.overrideWithValue('en'),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ReaderTranslationPage()),
          ),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  CompactSwitchListTile tile(WidgetTester tester) =>
      tester.widget(find.byType(CompactSwitchListTile));

  testWidgets('iOS 16 and 17: the switch is off and says iOS 18 is needed', (
    tester,
  ) async {
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      enabled: true,
    );
    expect(tile(tester).onChanged, isNull);
    expect(tile(tester).value, isFalse);
    expect(find.textContaining('needs iOS 18 or later'), findsOneWidget);
    expect(container.read(pageTranslationActiveProvider), isFalse);
  });

  testWidgets('iOS 18: the switch works and no note is shown', (tester) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
    );
    expect(tile(tester).onChanged, isNotNull);
    expect(find.textContaining('needs iOS 18'), findsNothing);

    tile(tester).onChanged!(true);
    await tester.pump();
    expect(container.read(pageTranslationEnabledProvider), isTrue);
    expect(container.read(pageTranslationActiveProvider), isTrue);
  });
}
