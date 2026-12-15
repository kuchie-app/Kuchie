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
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The translator setup pages in the iOS Settings style: the same fields and
/// actions, as rows of groups.
void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool google = false,
    bool ai = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({
      if (google) 'google_cloud_api_key': 'k',
      if (ai) 'ai_translate_api_key': 'abc',
    });
    SharedPreferences.setMockInitialValues({
      DBKeys.pageTranslation.name: true,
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
          // Clean translation needs text read on the device.
          (ref) async => ai
              ? const PageTranslationCapabilities(ocr: 'text', translate: false)
              : PageTranslationCapabilities.none,
        ),
        pageTranslationTargetProvider.overrideWithValue('en'),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          // Still, so the page's picture does not keep the test waiting.
          builder: (context, child) =>
              MotionTierScope(tier: MotionTier.off, child: child!),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(child: ReaderTranslationPage()),
          ),
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  FilledButton pill(WidgetTester tester, String key) => tester.widget(
    find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(FilledButton),
    ),
  );

  void expectGrouped() {
    // Rows of groups: no boxed fields, no outlined buttons.
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(SettingsTextFieldRow), findsWidgets);
    for (final field
        in find
            .byType(TextField)
            .evaluate()
            .map((e) => e.widget as TextField)) {
      expect(field.decoration?.border, InputBorder.none);
    }
  }

  testWidgets('Google Cloud: key, Translation LLM and project as rows', (
    tester,
  ) async {
    final container = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('translation-google')));
    await tester.pumpAndSettle();
    expect(find.byType(GoogleCloudScreen), findsOneWidget);
    expectGrouped();
    expect(find.byType(SettingsCheckRow), findsNWidgets(3));
    expect(pill(tester, 'google-save').onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('google-api-key')), 'k');
    await tester.pump();
    expect(find.byKey(const ValueKey('google-project')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('google-translator-llm')));
    await tester.pump();
    // The project joins the group, and Save waits for it.
    expect(find.byKey(const ValueKey('google-project')), findsOneWidget);
    expect(pill(tester, 'google-save').onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('google-project')),
      'kuchie-123',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('google-save')));
    await tester.tap(find.byKey(const ValueKey('google-save')));
    await tester.pumpAndSettle();

    expect(find.byType(GoogleCloudScreen), findsNothing);
    expect(container.read(pageTranslationEngineProvider), 'google');
    expect(await container.read(googleCloudApiKeyProvider.future), 'k');
    expect(container.read(googleCloudTranslatorChoiceProvider), 'llm');
    expect(container.read(googleCloudProjectProvider), 'kuchie-123');
  });

  testWidgets('Google Cloud: a saved key can be removed from its row', (
    tester,
  ) async {
    final container = await pump(tester, google: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('translation-google')));
    await tester.pumpAndSettle();
    if (find.byType(GoogleCloudScreen).evaluate().isEmpty) {
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }
    final remove = find.byKey(const ValueKey('google-remove'));
    expect(remove, findsOneWidget);
    expect(tester.widget<SettingsActionRow>(remove).destructive, isTrue);
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(await container.read(googleCloudApiKeyProvider.future), isNull);
  });

  testWidgets('AI Translate: service, fields and Save as rows', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('translation-ai')));
    await tester.pumpAndSettle();
    expect(find.byType(AiTranslateScreen), findsOneWidget);
    expectGrouped();
    // The service is a row with its value, and opens the list.
    expect(
      tester
          .widget<SettingsChoiceTile>(find.byKey(const ValueKey('ai-provider')))
          .value,
      'Google Gemini',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('ai-base-url')))
          .controller!
          .text,
      contains('generativelanguage.googleapis.com'),
    );
    expect(pill(tester, 'ai-save').onPressed, isNull);
    // Test waits for a key too.
    expect(
      tester
          .widget<SettingsActionRow>(find.byKey(const ValueKey('ai-test')))
          .onTap,
      isNull,
    );

    await tester.enterText(find.byKey(const ValueKey('ai-api-key')), 'abc');
    await tester.pump();
    expect(pill(tester, 'ai-save').onPressed, isNotNull);
    expect(
      tester
          .widget<SettingsActionRow>(find.byKey(const ValueKey('ai-test')))
          .onTap,
      isNotNull,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('ai-save')));
    await tester.tap(find.byKey(const ValueKey('ai-save')));
    await tester.pumpAndSettle();

    expect(find.byType(AiTranslateScreen), findsNothing);
    expect(container.read(pageTranslationEngineProvider), 'ai');
    expect(await container.read(aiTranslateApiKeyProvider.future), 'abc');
  });

  testWidgets('Text over art: the note under the group, a round button', (
    tester,
  ) async {
    await pump(tester, ai: true);
    await tester.pumpAndSettle();
    final clean = find.byKey(const ValueKey('translation-clean'));
    await tester.ensureVisible(clean);
    await tester.tap(clean);
    await tester.pumpAndSettle();
    expect(find.text('Text over art'), findsOneWidget);
    expect(
      find.widgetWithText(
        SettingsGroupFooter,
        'Models run on this device '
        'and can be deleted here or under Lettering.',
      ),
      findsOneWidget,
    );
    final use = tester.widget<FilledButton>(
      find.byKey(const ValueKey('clean-choice-use')),
    );
    expect(use.style?.shape?.resolve({}), isA<StadiumBorder>());
    expect(use.style?.elevation?.resolve({}), 0);
  });
}
