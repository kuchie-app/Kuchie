import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_translate.dart';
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
    bool ai = false,
    DateTime? freeUntil,
    String? googleKey,
    String? keySource,
  }) async {
    FlutterSecureStorage.setMockInitialValues({
      if (ai) 'ai_translate_api_key': 'abc',
      'google_cloud_api_key': ?googleKey,
    });
    SharedPreferences.setMockInitialValues({
      if (keySource != null) ...{
        DBKeys.googleCloudKeySource.name: keySource,
        DBKeys.pageTranslationEngine.name: 'google',
      },
      if (enabled) DBKeys.pageTranslation.name: true,
      if (ai) ...{
        DBKeys.pageTranslationEngine.name: 'ai',
        DBKeys.aiTranslateModel.name: 'gemini-2.5-flash',
      },
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pageTranslationCapabilitiesProvider.overrideWith(
          (ref) async => capabilities,
        ),
        pageTranslationTargetProvider.overrideWithValue('en'),
        kuchieFreeTranslationProvider.overrideWithBuild((ref, _) => freeUntil),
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

  testWidgets('AI Translate, not set up yet, opens its setup', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
    );
    expect(find.text('AI Translate'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('translation-ai')));
    await tester.pumpAndSettle();
    expect(find.byType(AiTranslateScreen), findsOneWidget);
    // Gemini is the first preset: its address and an example model are in.
    expect(find.text('Google Gemini'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('ai-base-url')))
          .controller!
          .text,
      contains('generativelanguage.googleapis.com'),
    );
    // Nothing to save without a key.
    FilledButton save() => tester.widget(find.byKey(const ValueKey('ai-save')));
    expect(save().onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('ai-api-key')), 'abc');
    await tester.pump();
    expect(save().onPressed, isNotNull);
    await tester.ensureVisible(find.byKey(const ValueKey('ai-save')));
    await tester.tap(find.byKey(const ValueKey('ai-save')));
    await tester.pumpAndSettle();

    expect(container.read(pageTranslationEngineProvider), 'ai');
    expect(container.read(aiTranslateModelProvider), 'gemini-2.5-flash');
    expect(await container.read(aiTranslateApiKeyProvider.future), 'abc');
    expect(
      container.read(pageTranslationAiProvider)?.model,
      'gemini-2.5-flash',
    );
    // Back on the page, AI Translate is chosen and names its model.
    expect(find.byType(AiTranslateScreen), findsNothing);
    expect(
      find.textContaining('Google Gemini · gemini-2.5-flash'),
      findsOneWidget,
    );
    // Long explanations sit in the questions at the bottom.
    await tester.tap(find.text('What do AI Translate and Google Cloud send?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('only the text read'), findsOneWidget);

    // Apple Translation can be chosen again.
    await tester.tap(find.byKey(const ValueKey('translation-apple')));
    await tester.pump();
    expect(container.read(pageTranslationAiProvider), isNull);
  });

  testWidgets('Google Cloud takes a key and becomes the translator', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // No reading or translating on this device at all.
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      enabled: true,
    );
    expect(container.read(pageTranslationPossibleProvider), isFalse);
    await tester.tap(find.byKey(const ValueKey('translation-google')));
    await tester.pumpAndSettle();
    expect(find.byType(GoogleCloudScreen), findsOneWidget);
    FilledButton save() =>
        tester.widget(find.byKey(const ValueKey('google-save')));
    expect(save().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('google-api-key')), 'k');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('google-save')));
    await tester.pumpAndSettle();

    expect(container.read(pageTranslationEngineProvider), 'google');
    expect(await container.read(googleCloudApiKeyProvider.future), 'k');
    expect(container.read(pageTranslationGoogleProvider), isNotNull);
    expect(container.read(pageTranslationPossibleProvider), isTrue);
    expect(container.read(pageTranslationActiveProvider), isTrue);
    expect(find.byType(GoogleCloudScreen), findsNothing);
    expect(find.text('Edit'), findsOneWidget);
  });

  testWidgets('Google Cloud with Translation LLM needs the project ID', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      enabled: true,
    );
    await tester.tap(find.byKey(const ValueKey('translation-google')));
    await tester.pumpAndSettle();
    FilledButton save() =>
        tester.widget(find.byKey(const ValueKey('google-save')));
    await tester.enterText(find.byKey(const ValueKey('google-api-key')), 'k');
    expect(find.byKey(const ValueKey('google-project')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('google-translator-llm')));
    await tester.pump();
    // The project is asked for, and Save waits for it.
    expect(find.byKey(const ValueKey('google-project')), findsOneWidget);
    expect(save().onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('google-project')),
      'kuchie-123',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('google-save')));
    await tester.pumpAndSettle();

    expect(container.read(googleCloudTranslatorChoiceProvider), 'llm');
    expect(container.read(googleCloudProjectProvider), 'kuchie-123');
    expect(
      container.read(pageTranslationGoogleProvider)?.llmModel,
      contains('projects/kuchie-123/'),
    );
    // AI Translate is not set up, so it is not used.
    expect(container.read(pageTranslationAiProvider), isNull);
  });

  testWidgets('free from Kuchie needs no key and becomes the translator', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      enabled: true,
      freeUntil: DateTime(2099, 3, 1),
    );
    expect(find.textContaining('Free until'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('translation-google')));
    await tester.pumpAndSettle();
    // A first setup starts on free: no key asked for.
    expect(find.byKey(const ValueKey('google-api-key')), findsNothing);
    expect(find.text('Needs your own key'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('google-save')));
    await tester.pumpAndSettle();

    expect(container.read(googleCloudKeySourceProvider), 'free');
    expect(container.read(pageTranslationGoogleProvider)?.free, isTrue);
    expect(container.read(pageTranslationActiveProvider), isTrue);
    expect(await container.read(googleCloudApiKeyProvider.future), isNull);
    expect(find.textContaining('Free from Kuchie until'), findsOneWidget);
  });

  testWidgets('Translation LLM on free switches to your own key', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      enabled: true,
      freeUntil: DateTime(2099, 3, 1),
    );
    await tester.tap(find.byKey(const ValueKey('translation-google')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('google-translator-llm')));
    await tester.pump();
    expect(find.byKey(const ValueKey('google-api-key')), findsOneWidget);
    expect(find.byKey(const ValueKey('google-project')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('google-api-key')), 'k');
    await tester.enterText(find.byKey(const ValueKey('google-project')), 'p');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('google-save')));
    await tester.pumpAndSettle();
    expect(container.read(googleCloudKeySourceProvider), 'own');
    expect(container.read(pageTranslationGoogleProvider)?.free, isFalse);
  });

  testWidgets('someone with a key keeps it when free starts', (tester) async {
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      freeUntil: DateTime(2099, 3, 1),
      googleKey: 'k',
      keySource: 'own',
    );
    await container.read(googleCloudApiKeyProvider.future);
    expect(container.read(googleCloudConfigProvider)?.apiKey, 'k');
  });

  testWidgets('after the free period a saved key takes over', (tester) async {
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      googleKey: 'k',
      keySource: 'free',
    );
    await container.read(googleCloudApiKeyProvider.future);
    final config = container.read(googleCloudConfigProvider);
    expect(config?.free, isFalse);
    expect(config?.apiKey, 'k');
  });

  testWidgets('after the free period without a key it says to add one', (
    tester,
  ) async {
    final container = await pump(
      tester,
      PageTranslationCapabilities.none,
      keySource: 'free',
    );
    await tester.pump();
    expect(container.read(googleCloudConfigProvider), isNull);
    expect(
      find.text('Free translation has ended. Add your own key.'),
      findsOneWidget,
    );
  });

  testWidgets('iOS 16 and 17: AI Translate makes translation possible', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      enabled: true,
      ai: true,
    );
    expect(container.read(pageTranslationPossibleProvider), isTrue);
    expect(container.read(pageTranslationActiveProvider), isTrue);
    expect(tile(tester).onChanged, isNotNull);
    expect(find.textContaining('needs iOS 18 or later'), findsNothing);
    // Apple Translation is shown but cannot be picked.
    expect(find.text('Needs iOS 18 or later.'), findsOneWidget);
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
