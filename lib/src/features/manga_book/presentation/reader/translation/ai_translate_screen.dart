// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/launch_url_in_web.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import 'ai_translate.dart';
import 'page_translation_settings.dart';

/// Settings › Translation › AI Translate › Set up.
void openAiTranslateSetup(BuildContext context) => unawaited(
  detailNavigator(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const AiTranslateScreen())),
);

/// What went wrong with AI Translate, in words a person can act on.
String aiTranslateFailureText(
  BuildContext context,
  AiTranslateException error,
) {
  final reason = switch (error.failure) {
    AiTranslateFailure.key => localText(
      context,
      'The API key was refused. Check it in Settings › Translation › AI '
          'Translate.',
      'API key ditolak. Periksa di Pengaturan › Terjemahan › AI Translate.',
    ),
    AiTranslateFailure.limit => localText(
      context,
      'Too many requests, or the free quota is used up. Try again later.',
      'Terlalu banyak permintaan, atau kuota gratis habis. Coba lagi nanti.',
    ),
    AiTranslateFailure.notFound => localText(
      context,
      'The address or the model was not found.',
      'Alamat atau model tidak ditemukan.',
    ),
    AiTranslateFailure.answer => localText(
      context,
      'The model did not answer one translation per bubble. Another model '
          'may do better.',
      'Model tidak menjawab satu terjemahan per balon. Model lain mungkin '
          'lebih baik.',
    ),
    AiTranslateFailure.service => localText(
      context,
      'Could not reach the AI service.',
      'Tidak bisa menghubungi layanan AI.',
    ),
  };
  final detail = error.detail;
  return detail == null || detail.isEmpty ? reason : '$reason\n$detail';
}

/// Lines a test translates: short, and like a page's bubbles.
const _sample = ['お前、ここで何をしている？', '待って！一緒に行く！'];

/// Model ids that never answer chat: embeddings, speech, images.
final _notChat = RegExp(
  'embed|tts|whisper|dall-e|moderation|imagen|veo|transcribe|audio|'
  'image-generation|aqa',
  caseSensitive: false,
);

class AiTranslateScreen extends HookConsumerWidget {
  const AiTranslateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final savedProvider = aiProviderById(
      ref.watch(aiTranslateProviderChoiceProvider),
    );
    final provider = useState(savedProvider);
    final baseUrl = useTextEditingController(
      text: ref.watch(aiTranslateBaseUrlProvider) ?? savedProvider.baseUrl,
    );
    final model = useTextEditingController(
      text: ref.watch(aiTranslateModelProvider) ?? savedProvider.modelHint,
    );
    final instructions = useTextEditingController(
      text: ref.watch(aiTranslateInstructionsProvider),
    );
    final key = useTextEditingController();
    final keyTouched = useRef(false);
    final savedKey = ref.watch(aiTranslateApiKeyProvider).value;
    useEffect(() {
      if (!keyTouched.value && savedKey != null) key.text = savedKey;
      return null;
    }, [savedKey]);
    final showKey = useState(false);
    final models = useState<List<String>?>(null);
    final loadingModels = useState(false);
    final testing = useState(false);
    final testResult = useState<(bool ok, String text)?>(null);
    final translator = useMemoized(AiTranslator.new);
    useEffect(() => translator.close, [translator]);
    // Rebuild the buttons as the fields fill in.
    useListenable(Listenable.merge([baseUrl, model, key]));

    AiTranslateConfig config() => AiTranslateConfig(
      provider: provider.value,
      baseUrl: baseUrl.text,
      model: model.text.trim(),
      apiKey: key.text.trim(),
      instructions: instructions.text,
    );
    final complete =
        normalizeBaseUrl(baseUrl.text).isNotEmpty &&
        model.text.trim().isNotEmpty &&
        key.text.trim().isNotEmpty;
    final reachable =
        normalizeBaseUrl(baseUrl.text).isNotEmpty && key.text.trim().isNotEmpty;

    Future<void> chooseProvider() async {
      final chosen = await showAppBottomSheet<AiProvider>(
        context: context,
        builder: (sheet) => SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(sheet).bottom + 8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetHeader(title: localText(sheet, 'Service', 'Layanan')),
              for (final option in aiProviders)
                ListTile(
                  title: Text(
                    option == AiProvider.custom
                        ? localText(
                            sheet,
                            'Other (OpenAI-compatible)',
                            'Lainnya (kompatibel OpenAI)',
                          )
                        : option.name,
                  ),
                  subtitle: option.baseUrl.isEmpty
                      ? Text(
                          localText(
                            sheet,
                            'Any service with /chat/completions: Ollama, '
                                'LM Studio, Together and more',
                            'Layanan apa pun dengan /chat/completions: '
                                'Ollama, LM Studio, Together dan lainnya',
                          ),
                        )
                      : null,
                  trailing: option.id == provider.value.id
                      ? const Icon(FluentIcons.checkmark_24_regular)
                      : null,
                  onTap: () => Navigator.pop(sheet, option),
                ),
            ],
          ),
        ),
      );
      if (chosen == null || chosen.id == provider.value.id) return;
      provider.value = chosen;
      baseUrl.text = chosen.baseUrl;
      model.text = chosen.modelHint ?? '';
      models.value = null;
      testResult.value = null;
    }

    Future<void> chooseModel() async {
      loadingModels.value = true;
      try {
        final all = await translator.models(config());
        if (!context.mounted) return;
        final chat = all.where((id) => !_notChat.hasMatch(id)).toList();
        models.value = chat.isEmpty ? all : chat;
      } on AiTranslateException catch (error) {
        if (context.mounted) {
          ref
              .read(toastProvider)
              ?.showError(aiTranslateFailureText(context, error));
        }
        return;
      } finally {
        loadingModels.value = false;
      }
      final list = models.value!;
      if (list.isEmpty || !context.mounted) return;
      final chosen = await showAppBottomSheet<String>(
        context: context,
        builder: (sheet) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetHeader(title: localText(sheet, 'Model', 'Model')),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(sheet).bottom + 8,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, i) => ListTile(
                    title: Text(list[i]),
                    trailing: list[i] == model.text.trim()
                        ? const Icon(FluentIcons.checkmark_24_regular)
                        : null,
                    onTap: () => Navigator.pop(sheet, list[i]),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (chosen != null) {
        model.text = chosen;
        testResult.value = null;
      }
    }

    Future<void> test() async {
      testing.value = true;
      testResult.value = null;
      try {
        final lines = await translator.translate(
          _sample,
          config: config(),
          source: null,
          target: ref.read(pageTranslationTargetProvider),
        );
        if (context.mounted) testResult.value = (true, lines.join('\n'));
      } on AiTranslateException catch (error) {
        if (context.mounted) {
          testResult.value = (false, aiTranslateFailureText(context, error));
        }
      } finally {
        if (context.mounted) testing.value = false;
      }
    }

    Future<void> save() async {
      final value = config();
      ref
          .read(aiTranslateProviderChoiceProvider.notifier)
          .update(value.provider.id);
      ref
          .read(aiTranslateBaseUrlProvider.notifier)
          .update(normalizeBaseUrl(value.baseUrl));
      ref.read(aiTranslateModelProvider.notifier).update(value.model);
      ref
          .read(aiTranslateInstructionsProvider.notifier)
          .update(value.instructions.trim());
      await ref.read(aiTranslateApiKeyProvider.notifier).save(value.apiKey);
      ref.read(pageTranslationEngineProvider.notifier).update('ai');
      if (context.mounted) Navigator.maybePop(context);
    }

    Future<void> remove() async {
      await ref.read(aiTranslateApiKeyProvider.notifier).save(null);
      ref.read(pageTranslationEngineProvider.notifier).update('apple');
      if (context.mounted) Navigator.maybePop(context);
    }

    final theme = context.theme;
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget field(Widget child) =>
        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: child);
    final keyUrl = provider.value.keyUrl;

    final topBar = showsMergedTopBar(context);
    const title = Text('AI Translate');
    final scaffold = Scaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: Center(
        child: ConstrainedBox(
          constraints: settingsPageConstraints(context),
          child: ListView(
            padding: settingsPagePadding(context),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 16, 16),
                child: Text(
                  localText(
                    context,
                    'Translate pages with any AI service that speaks the '
                        'OpenAI format: ChatGPT, Claude, Gemini, DeepSeek and '
                        'more. You use your own API key; the service bills '
                        'you, Kuchie takes nothing.',
                    'Terjemahkan halaman dengan layanan AI apa pun yang '
                        'memakai format OpenAI: ChatGPT, Claude, Gemini, '
                        'DeepSeek dan lainnya. Kamu memakai API key sendiri; '
                        'tagihan dari layanannya, Kuchie tidak mengambil apa '
                        'pun.',
                  ),
                  style: note,
                ),
              ),
              SettingsGroupCard(
                children: [
                  ListTile(
                    key: const ValueKey('ai-provider'),
                    leading: const Icon(FluentIcons.cloud_24_regular),
                    title: Text(localText(context, 'Service', 'Layanan')),
                    subtitle: Text(
                      provider.value == AiProvider.custom
                          ? localText(
                              context,
                              'Other (OpenAI-compatible)',
                              'Lainnya (kompatibel OpenAI)',
                            )
                          : provider.value.name,
                    ),
                    trailing: const Icon(FluentIcons.chevron_right_24_regular),
                    onTap: chooseProvider,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SettingsGroupCard(
                children: [
                  Column(
                    children: [
                      const SizedBox(height: 8),
                      field(
                        TextField(
                          key: const ValueKey('ai-base-url'),
                          controller: baseUrl,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => models.value = null,
                          decoration: InputDecoration(
                            labelText: localText(context, 'Address', 'Alamat'),
                            hintText: 'https://…/v1',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      field(
                        TextField(
                          key: const ValueKey('ai-api-key'),
                          controller: key,
                          obscureText: !showKey.value,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) {
                            keyTouched.value = true;
                            testResult.value = null;
                          },
                          decoration: InputDecoration(
                            labelText: 'API key',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: showKey.value
                                  ? localText(context, 'Hide', 'Sembunyikan')
                                  : localText(context, 'Show', 'Tampilkan'),
                              icon: Icon(
                                showKey.value
                                    ? FluentIcons.eye_off_24_regular
                                    : FluentIcons.eye_24_regular,
                              ),
                              onPressed: () => showKey.value = !showKey.value,
                            ),
                          ),
                        ),
                      ),
                      field(
                        TextField(
                          key: const ValueKey('ai-model'),
                          controller: model,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => testResult.value = null,
                          decoration: InputDecoration(
                            labelText: 'Model',
                            hintText: provider.value.modelHint,
                            border: const OutlineInputBorder(),
                            suffixIcon: loadingModels.value
                                ? const Padding(
                                    padding: EdgeInsets.all(14),
                                    child: SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : IconButton(
                                    key: const ValueKey('ai-load-models'),
                                    tooltip: localText(
                                      context,
                                      'Choose from the service',
                                      'Pilih dari layanan',
                                    ),
                                    icon: const Icon(
                                      FluentIcons.list_24_regular,
                                    ),
                                    onPressed: reachable ? chooseModel : null,
                                  ),
                          ),
                        ),
                      ),
                      if (keyUrl != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                            child: TextButton.icon(
                              icon: const Icon(FluentIcons.key_24_regular),
                              label: Text(
                                localText(
                                  context,
                                  'Get an API key from ${provider.value.name}',
                                  'Dapatkan API key dari '
                                      '${provider.value.name}',
                                ),
                              ),
                              onPressed: () => launchUrlInWeb(
                                context,
                                keyUrl,
                                ref.read(toastProvider),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              SettingsGroupHeading(
                label: localText(context, 'Your wishes', 'Permintaanmu'),
              ),
              SettingsGroupCard(
                children: [
                  field(
                    TextField(
                      key: const ValueKey('ai-instructions'),
                      controller: instructions,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: localText(
                          context,
                          'Optional. E.g. keep honorifics like -san; casual '
                              'tone; "Sensei" stays "Sensei".',
                          'Opsional. Mis. pertahankan honorifik seperti -san; '
                              'gaya santai; "Sensei" tetap "Sensei".',
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('ai-test'),
                        icon: testing.value
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(FluentIcons.play_24_regular),
                        label: Text(localText(context, 'Test', 'Coba')),
                        onPressed: complete && !testing.value ? test : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('ai-save'),
                        onPressed: complete ? save : null,
                        child: Text(
                          localText(context, 'Save and use', 'Simpan & pakai'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (testResult.value case (final ok, final text))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Card(
                    key: const ValueKey('ai-test-result'),
                    margin: EdgeInsets.zero,
                    color: ok
                        ? theme.colorScheme.secondaryContainer
                        : theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        ok
                            ? '${localText(context, 'It works:', 'Berhasil:')}'
                                  '\n$text'
                            : text,
                        style: TextStyle(
                          color: ok
                              ? theme.colorScheme.onSecondaryContainer
                              : theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 16, 16, 0),
                child: Text(
                  localText(
                    context,
                    'Pages are still read on this device. Only the text found '
                        'on them goes to the service you chose, straight from '
                        'this device with your key; never the images. The key '
                        'stays in this device\'s keychain.',
                    'Halaman tetap dibaca di perangkat ini. Hanya teks yang '
                        'ditemukan yang dikirim ke layanan pilihanmu, langsung '
                        'dari perangkat ini dengan key milikmu; gambarnya '
                        'tidak pernah. Key tersimpan di keychain perangkat '
                        'ini.',
                  ),
                  style: note,
                ),
              ),
              if (savedKey != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: TextButton(
                    key: const ValueKey('ai-remove'),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: remove,
                    child: Text(
                      localText(
                        context,
                        'Remove key and use Apple Translation',
                        'Hapus key dan pakai Apple Translation',
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }
}
