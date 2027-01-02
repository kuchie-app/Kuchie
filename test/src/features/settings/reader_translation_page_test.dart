import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/auth/data/secure_credentials_provider.dart';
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
import 'package:kuchie/src/utils/platform/device_channel.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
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

  /// Taps a row of the model page, which scrolls in the test window.
  Future<void> pick(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.tap(find.byKey(ValueKey(key)));
  }

  final use = find.byKey(const ValueKey('clean-choice-use'));
  final preview = find.byKey(const ValueKey('clean-preview'));

  /// Back from the model page.
  Future<void> leave(WidgetTester tester) async {
    Navigator.of(tester.element(preview)).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('Android recommends the quick model', (tester) async {
    debugAndroidOverride = true;
    debugSecureStoreUsed = true; // The key saved in setUp.
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      deviceChannel,
      (call) async => call.method == 'physicalMemory' ? 8 * 1000000000 : null,
    );
    addTearDown(() {
      debugAndroidOverride = null;
      debugSecureStoreUsed = false;
      messenger.setMockMethodCallHandler(deviceChannel, null);
    });
    await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      enabled: true,
      ai: true,
    );
    await tester.pumpAndSettle();
    await turnCleanOn(tester);
    expect(find.text('Light, lines can smudge · recommended'), findsOneWidget);
    expect(find.text('Neatest'), findsOneWidget);
    expect(find.text('Use MI-GAN'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('turning clean translation on opens the model page', (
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

    // Back leaves it off.
    await turnCleanOn(tester);
    expect(find.text('Text over art'), findsOneWidget);
    // No model, MI-GAN, LaMa, top to bottom.
    double top(String key) =>
        tester.getTopLeft(find.byKey(ValueKey('clean-choice-$key'))).dy;
    expect(top('none'), lessThan(top('migan')));
    expect(top('migan'), lessThan(top('lama')));
    expect(find.text('Neatest · recommended'), findsOneWidget);
    // No model has no size, only "No download".
    expect(find.text('No download'), findsOneWidget);
    expect(find.text('0 MB'), findsNothing);

    // One sample picture, cleaned the way of the row picked; held down,
    // the original.
    String shown() =>
        (tester.widget<Image>(find.byType(Image)).image as AssetImage)
            .assetName;
    expect(find.byType(Image), findsOneWidget);
    expect(shown(), endsWith('clean-lama.jpg'));
    expect(find.text('Use LaMa'), findsOneWidget);
    await pick(tester, 'clean-choice-migan');
    await tester.pump();
    expect(shown(), endsWith('clean-migan.jpg'));
    expect(find.text('Use MI-GAN'), findsOneWidget);
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    final hold = await tester.startGesture(tester.getCenter(preview));
    await tester.pump(const Duration(milliseconds: 150));
    expect(shown(), endsWith('clean-original.jpg'));
    expect(find.text('Original'), findsOneWidget);
    await hold.up();
    await tester.pump();
    expect(shown(), endsWith('clean-migan.jpg'));

    await leave(tester);
    expect(container.read(pageCleanEnabledProvider), isNot(isTrue));

    // Without a model: on, nothing downloaded.
    await turnCleanOn(tester);
    await pick(tester, 'clean-choice-none');
    await tester.pump();
    expect(shown(), endsWith('clean-label.jpg'));
    expect(find.text('Go without a model'), findsOneWidget);
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(container.read(pageCleanActiveProvider), isTrue);
    expect(container.read(pageCleanModelProvider), CleanModelState.missing);
    expect(find.text('Drawing model · No model'), findsOneWidget);

    // The row opens the page again, no model in use.
    await tester.tap(find.text('Drawing model · No model'));
    await tester.pumpAndSettle();
    expect(find.text('Text gets a translation label · in use'), findsOneWidget);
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
    await pick(tester, 'clean-choice-lama');
    await tester.tap(use);
    await tester.pumpAndSettle();
    // Off iOS the model cannot be fetched: the page says so.
    expect(find.byKey(const ValueKey('clean-choice-retry')), findsOneWidget);
    await tester.tap(find.text('Close'));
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
    expect(container.read(pageCleanModelProvider), CleanModelState.failed);
    expect(find.text('Drawing model · LaMa'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    // The row changes it; no model is offered there too.
    await tester.tap(find.text('Drawing model · LaMa'));
    await tester.pumpAndSettle();
    expect(find.text('No model'), findsOneWidget);
    await pick(tester, 'clean-choice-migan');
    await tester.tap(use);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(model.kind, CleanModel.migan);
    expect(PageCleanChannel.inUse, CleanModel.migan);
    expect(find.text('Drawing model · MI-GAN'), findsOneWidget);
  });

  testWidgets('the model downloads on the page, which closes when it is '
      'ready', (tester) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      enabled: true,
      ai: true,
      model: _SlowModel.new,
    );
    await tester.pumpAndSettle();
    final model = container.read(pageCleanModelProvider.notifier) as _SlowModel;

    await turnCleanOn(tester);
    await pick(tester, 'clean-choice-migan');
    await tester.tap(use);
    await tester.pump();
    // No share yet: no "0%".
    expect(find.text('Downloading MI-GAN · 14 MB'), findsOneWidget);
    PageCleanChannel.downloaded.value = 0.45;
    await tester.pump();
    expect(find.text('Downloading MI-GAN · 45% of 14 MB'), findsOneWidget);
    expect(use, findsNothing);
    // The rows stay as they are while it downloads.
    await pick(tester, 'clean-choice-none');
    await tester.pump();
    expect(find.text('Downloading MI-GAN · 45% of 14 MB'), findsOneWidget);

    // Stopped: back to the choice, still off.
    await tester.tap(find.byKey(const ValueKey('clean-choice-stop')));
    await tester.pump();
    expect(container.read(pageCleanModelProvider), CleanModelState.missing);
    expect(use, findsOneWidget);
    expect(container.read(pageCleanEnabledProvider), isNot(isTrue));

    // Once compiled, no stop; ready closes the page and turns it on.
    await tester.tap(use);
    await tester.pump();
    PageCleanChannel.downloaded.value = 1;
    await tester.pump();
    expect(find.text('Getting it ready…'), findsOneWidget);
    expect(find.byKey(const ValueKey('clean-choice-stop')), findsNothing);
    model.finish();
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(container.read(pageCleanActiveProvider), isTrue);
    PageCleanChannel.downloaded.value = 0;
  });

  testWidgets('left while it downloads, the download goes on', (tester) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      enabled: true,
      ai: true,
      model: _SlowModel.new,
    );
    await tester.pumpAndSettle();
    await turnCleanOn(tester);
    await pick(tester, 'clean-choice-migan');
    await tester.tap(use);
    await tester.pump();
    PageCleanChannel.downloaded.value = 0.3;
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('clean-choice-close')));
    // The progress bar runs on: no settling, the page goes in steps.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(preview, findsNothing);
    expect(container.read(pageCleanActiveProvider), isTrue);
    expect(container.read(pageCleanModelProvider), CleanModelState.downloading);
    // The row shows it.
    expect(find.text('Downloading 30% of 14 MB'), findsOneWidget);
    // Opened again from the row: the same download.
    await tester.tap(find.text('Drawing model · MI-GAN'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Downloading MI-GAN · 30% of 14 MB'), findsOneWidget);
    (container.read(pageCleanModelProvider.notifier) as _SlowModel).finish();
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    PageCleanChannel.downloaded.value = 0;
  });

  testWidgets('no model, chosen from the row, deletes the model here', (
    tester,
  ) async {
    final container = await pump(
      tester,
      const PageTranslationCapabilities(ocr: 'text', translate: false),
      ai: true,
      model: _ReadyModel.new,
    );
    await tester.pumpAndSettle();
    await turnCleanOn(tester);
    await tester.tap(find.text('Drawing model · MI-GAN'));
    await tester.pumpAndSettle();
    expect(find.text('Light, lines can smudge · in use'), findsOneWidget);
    await pick(tester, 'clean-choice-none');
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(container.read(pageCleanModelProvider), CleanModelState.missing);
    expect(container.read(pageCleanEnabledProvider), isTrue);
    expect(find.text('Drawing model · No model'), findsOneWidget);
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
    expect(preview, findsNothing);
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
    // Clean translation stays on, now without a model.
    expect(container.read(pageCleanEnabledProvider), isTrue);
    expect(find.text('Drawing model · No model'), findsOneWidget);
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

    // No model is a choice: nothing to show. A failed download is.
    await show(_MissingModel.new);
    expect(find.byKey(const ValueKey('clean-model')), findsNothing);
    await show(_FailedModel.new);
    expect(find.text('Try again'), findsOneWidget);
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

/// Downloads until [finish]; [cancel] stops it.
class _SlowModel extends PageCleanModel {
  @override
  CleanModelState build() => CleanModelState.missing;

  @override
  Future<void> download() async {
    if (state == CleanModelState.ready ||
        state == CleanModelState.downloading) {
      return;
    }
    state = CleanModelState.downloading;
  }

  @override
  Future<void> cancel() async {
    if (state == CleanModelState.downloading) {
      state = CleanModelState.missing;
    }
  }

  void finish() => state = CleanModelState.ready;
}

class _FailedModel extends PageCleanModel {
  @override
  CleanModelState build() => CleanModelState.failed;
}

class _MissingModel extends PageCleanModel {
  @override
  CleanModelState build() => CleanModelState.missing;
}
