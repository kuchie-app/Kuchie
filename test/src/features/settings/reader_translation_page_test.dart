import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_service.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_settings.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_translation/reader_translation_page.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/compact_switch.dart';
import 'package:material_ui/material_ui.dart';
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
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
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

  testWidgets('AI Translate is shown as coming soon and only explains itself', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
    );
    expect(find.text('AI Translate'), findsOneWidget);
    expect(find.text('Coming soon'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('translation-ai')));
    await tester.pumpAndSettle();
    // A preview, with nothing to fill in yet.
    expect(find.textContaining('your own API key'), findsWidgets);
    expect(find.byType(TextField), findsNothing);
    expect(container.read(pageTranslationEnabledProvider), isNot(isTrue));
  });

  testWidgets('the page language can be chosen and set back to detect', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
    );
    expect(find.text('Detect automatically'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('translation-from')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();
    expect(container.read(pageTranslationSourceProvider), 'de');
    expect(find.text('Deutsch'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('translation-from')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detect automatically').last);
    await tester.pumpAndSettle();
    expect(container.read(pageTranslationSourceProvider), isNull);
  });

  testWidgets('closing the language list changes nothing', (tester) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
    );
    container.read(pageTranslationTargetChoiceProvider.notifier).update('id');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('translation-to')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(container.read(pageTranslationTargetChoiceProvider), 'id');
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
