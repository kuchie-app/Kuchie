import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/ai_translate_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/google_cloud_translate.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_clean.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/translation/page_translation_options.dart';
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
    PageCleanModel Function()? model,
  }) async {
    FlutterSecureStorage.setMockInitialValues({
      if (ai) 'ai_translate_api_key': 'abc',
    });
    SharedPreferences.setMockInitialValues({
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
        if (model != null) pageCleanModelProvider.overrideWith(model),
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
      tester.widget(find.byType(CompactSwitchListTile).first);

  CompactSwitchListTile cleanTile(WidgetTester tester) =>
      tester.widget(find.byKey(const ValueKey('translation-clean')));

  testWidgets('clean translation needs Google Cloud or AI Translate', (
    tester,
  ) async {
    await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
      enabled: true,
    );
    expect(cleanTile(tester).onChanged, isNull);
    expect(find.text('Needs Google Cloud or AI Translate'), findsOneWidget);
  });

  Future<void> turnCleanOn(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const ValueKey('translation-clean')));
    await tester.tap(find.byKey(const ValueKey('translation-clean')));
    await tester.pumpAndSettle();
  }

  testWidgets('turning clean translation on asks first, with a choice', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      enabled: true,
      ai: true,
    );
    await tester.pumpAndSettle();
    expect(cleanTile(tester).value, isFalse);
    // Nothing downloaded and no model row while it is off.
    expect(container.read(pageCleanModelProvider), CleanModelState.missing);
    expect(find.byKey(const ValueKey('clean-model')), findsNothing);

    // Cancel leaves it off.
    await turnCleanOn(tester);
    // Each choice comes with the same sample, cleaned its way.
    expect(find.text('LaMa · neatest'), findsOneWidget);
    expect(find.text('MI-GAN · light'), findsOneWidget);
    expect(find.text('No model'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(4));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(pageCleanEnabledProvider), isNot(isTrue));

    // Without it: on, nothing downloaded, a way to download later.
    await turnCleanOn(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('clean-choice-plain')),
    );
    await tester.tap(find.byKey(const ValueKey('clean-choice-plain')));
    await tester.pumpAndSettle();
    expect(container.read(pageCleanActiveProvider), isTrue);
    expect(container.read(pageCleanModelProvider), CleanModelState.missing);
    expect(find.text('Download 14 MB'), findsOneWidget);

    // Downloading from the row; off iOS it fails and offers to try again.
    await tester.tap(find.text('Download 14 MB'));
    await tester.pumpAndSettle();
    expect(container.read(pageCleanModelProvider), CleanModelState.failed);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the chosen model is kept and downloaded', (tester) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      enabled: true,
      ai: true,
    );
    await tester.pumpAndSettle();
    await turnCleanOn(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('clean-choice-lama')));
    await tester.tap(find.byKey(const ValueKey('clean-choice-lama')));
    await tester.pumpAndSettle();
    expect(container.read(pageCleanActiveProvider), isTrue);
    final model = container.read(pageCleanModelProvider.notifier);
    expect(model.kind, CleanModel.lama);
    expect(
      container
          .read(sharedPreferencesProvider)
          .getString(DBKeys.pageTranslationCleanModel.name),
      'lama',
    );
    // Off iOS the model cannot be fetched.
    expect(container.read(pageCleanModelProvider), CleanModelState.failed);
    expect(find.text('Drawing model · LaMa'), findsOneWidget);

    // The row changes it; MI-GAN is then the one in use.
    await tester.tap(find.text('Drawing model · LaMa'));
    await tester.pumpAndSettle();
    expect(find.text('No model'), findsNothing);
    expect(find.text('In use'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('clean-choice-migan')),
    );
    await tester.tap(find.byKey(const ValueKey('clean-choice-migan')));
    await tester.pumpAndSettle();
    expect(model.kind, CleanModel.migan);
    expect(PageCleanChannel.inUse, CleanModel.migan);
    expect(find.text('Drawing model · MI-GAN'), findsOneWidget);
  });

  testWidgets('a downloaded model can be deleted, after a question', (
    tester,
  ) async {
    // Translation itself is off: the model row is still there.
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      ai: true,
      model: _ReadyModel.new,
    );
    await tester.pumpAndSettle();
    // It is here: turning clean on asks nothing.
    await turnCleanOn(tester);
    expect(find.text('No model'), findsNothing);
    expect(container.read(pageCleanEnabledProvider), isTrue);
    expect(find.textContaining('14 MB on this device'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('clean-model-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Delete the drawing model?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(pageCleanModelProvider), CleanModelState.ready);

    await tester.tap(find.byKey(const ValueKey('clean-model-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('clean-model-delete-confirm')));
    await tester.pumpAndSettle();
    expect(container.read(pageCleanModelProvider), CleanModelState.missing);
    // Clean translation stays on; the model can come back.
    expect(container.read(pageCleanEnabledProvider), isTrue);
    expect(find.text('Download 14 MB'), findsOneWidget);
  });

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

  testWidgets('the reader shows the model row only until it is ready', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'ai_translate_api_key': 'abc'});
    SharedPreferences.setMockInitialValues({
      DBKeys.pageTranslation.name: true,
      DBKeys.pageTranslationClean.name: true,
      DBKeys.pageTranslationEngine.name: 'ai',
      DBKeys.aiTranslateModel.name: 'gemini-2.5-flash',
    });
    final prefs = await SharedPreferences.getInstance();
    Future<void> show(PageCleanModel Function() model) async {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          pageTranslationCapabilitiesProvider.overrideWith(
            (ref) async => const PageTranslationCapabilities(
              ocr: 'text',
              translate: false,
            ),
          ),
          pageTranslationTargetProvider.overrideWithValue('en'),
          pageCleanModelProvider.overrideWith(model),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: PageCleanModelTile(onlyWhenMissing: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(_MissingModel.new);
    expect(find.text('Download 14 MB'), findsOneWidget);
    await show(_ReadyModel.new);
    expect(find.byKey(const ValueKey('clean-model')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('translation is no longer marked beta', (tester) async {
    await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: true),
    );
    expect(find.textContaining('beta'), findsNothing);
    expect(find.text('Beta'), findsNothing);
    final question = find.text('What if a translation looks wrong?');
    await tester.ensureVisible(question);
    await tester.tap(question);
    await tester.pumpAndSettle();
    expect(find.textContaining('Long press the page'), findsOneWidget);
  });

  test('pages wait for a chosen key still in the keychain', () async {
    SharedPreferences.setMockInitialValues({
      DBKeys.pageTranslation.name: true,
      DBKeys.pageTranslationEngine.name: 'google',
    });
    final prefs = await SharedPreferences.getInstance();
    final key = Completer<String?>();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // iOS 18: Apple Translation could take the pages meanwhile.
        pageTranslationCapabilitiesProvider.overrideWith(
          (ref) async =>
              const PageTranslationCapabilities(ocr: 'text', translate: true),
        ),
        googleCloudApiKeyProvider.overrideWith(() => _HeldKey(key.future)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(pageTranslationActiveProvider, (_, _) {});
    await container.read(pageTranslationCapabilitiesProvider.future);

    expect(container.read(pageTranslationKeyLoadingProvider), isTrue);
    expect(container.read(pageTranslationPossibleProvider), isNull);
    expect(container.read(pageTranslationActiveProvider), isFalse);

    key.complete('k');
    await container.read(googleCloudApiKeyProvider.future);
    expect(container.read(pageTranslationGoogleProvider), isNotNull);
    expect(container.read(pageTranslationActiveProvider), isTrue);
  });

  test('no key saved: Apple Translation once the keychain answers', () async {
    SharedPreferences.setMockInitialValues({
      DBKeys.pageTranslation.name: true,
      DBKeys.pageTranslationEngine.name: 'google',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pageTranslationCapabilitiesProvider.overrideWith(
          (ref) async =>
              const PageTranslationCapabilities(ocr: 'text', translate: true),
        ),
        googleCloudApiKeyProvider.overrideWith(
          () => _HeldKey(Future.value(null)),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(pageTranslationActiveProvider, (_, _) {});
    await container.read(pageTranslationCapabilitiesProvider.future);
    await container.read(googleCloudApiKeyProvider.future);
    expect(container.read(pageTranslationGoogleProvider), isNull);
    expect(container.read(pageTranslationActiveProvider), isTrue);
  });
}

class _HeldKey extends GoogleCloudApiKey {
  _HeldKey(this.key);

  final Future<String?> key;

  @override
  Future<String?> build() => key;
}

class _ReadyModel extends PageCleanModel {
  @override
  CleanModelState build() => CleanModelState.ready;
}

class _MissingModel extends PageCleanModel {
  @override
  CleanModelState build() => CleanModelState.missing;
}
