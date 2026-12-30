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

import '../../../../../routes/navigation.dart';
import '../../../../../routes/router_config.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/launch_url_in_web.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../../widgets/faq_card.dart';
import '../../../../../widgets/ios/scroll_under_scaffold.dart';
import '../../../../../widgets/search_field.dart';
import '../../../../../widgets/settings_list_view.dart';
import '../../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import 'ai_translate.dart';
import 'page_translation_settings.dart';

/// Settings › Translation › AI Translate › Set up.
void openAiTranslateSetup(BuildContext context) => unawaited(
  openDetailOnce(
    context,
    AiTranslateScreen,
    () => AppPageRoute<void>(builder: (_) => const AiTranslateScreen()),
  ),
);

/// What went wrong with AI Translate, in words a person can act on.
String aiTranslateFailureText(
  BuildContext context,
  AiTranslateException error,
) {
  final reason = switch (error.failure) {
    AiTranslateFailure.key => localText(
      context,
      'The API key was refused. Check it in Settings › Translation.',
      'API key ditolak. Periksa di Pengaturan › Terjemahan.',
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
  final text = detail == null || detail.isEmpty ? reason : '$reason\n$detail';
  // A Google Cloud key limited to Vision and Translation, tried on Gemini.
  if (error.failure == AiTranslateFailure.key &&
      (detail?.contains('generativelanguage') ?? false)) {
    return '$text\n${localText(context, 'A key for Cloud Vision and Translation belongs under Translator › Google Cloud.', 'Key untuk Cloud Vision dan Translation dipasang di Penerjemah › Google Cloud.')}';
  }
  return text;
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
        builder: (sheet) =>
            _ModelSheet(models: list, current: model.text.trim()),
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
    Widget field(Widget child) =>
        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: child);
    final keyUrl = provider.value.keyUrl;
    final providerName = provider.value == AiProvider.custom
        ? localText(
            context,
            'Other (OpenAI-compatible)',
            'Lainnya (kompatibel OpenAI)',
          )
        : provider.value.name;
    Widget eye() => IconButton(
      tooltip: showKey.value
          ? localText(context, 'Hide', 'Sembunyikan')
          : localText(context, 'Show', 'Tampilkan'),
      icon: Icon(
        showKey.value
            ? FluentIcons.eye_off_24_regular
            : FluentIcons.eye_24_regular,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onPressed: () => showKey.value = !showKey.value,
    );

    // iOS Settings: the same fields and actions as rows of groups.
    List<Widget> iosChildren() => [
      const SizedBox(height: 8),
      SettingsGroupCard(
        children: [
          SettingsChoiceTile(
            key: const ValueKey('ai-provider'),
            title: localText(context, 'Service', 'Layanan'),
            value: providerName,
            onTap: chooseProvider,
          ),
        ],
      ),
      const SizedBox(height: 24),
      SettingsGroupCard(
        children: [
          SettingsTextFieldRow(
            fieldKey: const ValueKey('ai-base-url'),
            controller: baseUrl,
            label: localText(context, 'Address', 'Alamat'),
            hint: 'https://…/v1',
            keyboardType: TextInputType.url,
            onChanged: (_) => models.value = null,
          ),
          SettingsTextFieldRow(
            fieldKey: const ValueKey('ai-api-key'),
            controller: key,
            label: 'API key',
            obscure: !showKey.value,
            onChanged: (_) {
              keyTouched.value = true;
              testResult.value = null;
            },
            trailing: eye(),
          ),
          SettingsTextFieldRow(
            fieldKey: const ValueKey('ai-model'),
            controller: model,
            label: 'Model',
            hint: provider.value.modelHint,
            onChanged: (_) => testResult.value = null,
            trailing: loadingModels.value
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    key: const ValueKey('ai-load-models'),
                    tooltip: localText(
                      context,
                      'Choose from the service',
                      'Pilih dari layanan',
                    ),
                    icon: Icon(
                      FluentIcons.list_24_regular,
                      color: reachable ? theme.colorScheme.primary : null,
                    ),
                    onPressed: reachable ? chooseModel : null,
                  ),
          ),
          if (keyUrl != null)
            SettingsActionRow(
              title: localText(
                context,
                'Get an API key from ${provider.value.name}',
                'Dapatkan API key dari ${provider.value.name}',
              ),
              onTap: () =>
                  launchUrlInWeb(context, keyUrl, ref.read(toastProvider)),
            ),
        ],
      ),
      SettingsGroupHeading(
        label: localText(context, 'Your wishes', 'Permintaanmu'),
      ),
      SettingsGroupCard(
        children: [
          SettingsTextFieldRow(
            fieldKey: const ValueKey('ai-instructions'),
            controller: instructions,
            hint: localText(
              context,
              'Optional, e.g. keep honorifics like -san',
              'Opsional, mis. pertahankan honorifik seperti -san',
            ),
            minLines: 2,
            maxLines: 5,
          ),
        ],
      ),
      const SizedBox(height: 24),
      SettingsGroupCard(
        children: [
          SettingsActionRow(
            key: const ValueKey('ai-test'),
            title: testing.value
                ? localText(context, 'Testing…', 'Mencoba…')
                : localText(context, 'Test', 'Coba'),
            busy: testing.value,
            onTap: complete && !testing.value ? test : null,
          ),
        ],
      ),
      if (testResult.value case (final ok, final text))
        SettingsGroupFooter(
          ok ? '${localText(context, 'It works:', 'Berhasil:')}\n$text' : text,
          key: const ValueKey('ai-test-result'),
          color: ok ? BrandColors.of(context).success : theme.colorScheme.error,
        ),
      SettingsPillButton(
        key: const ValueKey('ai-save'),
        label: localText(context, 'Save and use', 'Simpan & pakai'),
        onPressed: complete ? save : null,
      ),
      SettingsGroupHeading(
        label: localText(context, 'Common questions', 'Pertanyaan umum'),
      ),
      FaqCard(items: aiTranslateFaq(context)),
      if (savedKey != null) ...[
        const SizedBox(height: 24),
        SettingsGroupCard(
          children: [
            SettingsActionRow(
              key: const ValueKey('ai-remove'),
              title: localText(
                context,
                'Remove key and use Apple Translation',
                'Hapus key dan pakai Apple Translation',
              ),
              destructive: true,
              onTap: remove,
            ),
          ],
        ),
      ],
      const SizedBox(height: 24),
    ];

    final topBar = pageShowsMergedTopBar(context);
    const title = Text('AI Translate');
    final scaffold = ScrollUnderScaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: Center(
        child: ConstrainedBox(
          constraints: settingsPageConstraints(context),
          child: SettingsListView(
            padding: settingsPagePadding(context),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: settingsUseIOSGroups(context)
                ? iosChildren()
                : [
                    const SizedBox(height: 8),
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
                          trailing: const Icon(
                            FluentIcons.chevron_right_24_regular,
                          ),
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
                                  labelText: localText(
                                    context,
                                    'Address',
                                    'Alamat',
                                  ),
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
                                        ? localText(
                                            context,
                                            'Hide',
                                            'Sembunyikan',
                                          )
                                        : localText(
                                            context,
                                            'Show',
                                            'Tampilkan',
                                          ),
                                    icon: Icon(
                                      showKey.value
                                          ? FluentIcons.eye_off_24_regular
                                          : FluentIcons.eye_24_regular,
                                    ),
                                    onPressed: () =>
                                        showKey.value = !showKey.value,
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
                                          onPressed: reachable
                                              ? chooseModel
                                              : null,
                                        ),
                                ),
                              ),
                            ),
                            if (keyUrl != null)
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    0,
                                    8,
                                    8,
                                  ),
                                  child: TextButton.icon(
                                    icon: const Icon(
                                      FluentIcons.key_24_regular,
                                    ),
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
                                'Optional, e.g. keep honorifics like -san',
                                'Opsional, mis. pertahankan honorifik seperti -san',
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                      ).onDesktopPageLine(context),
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
                              // The theme draws a disabled outline like an enabled
                              // one: dim it so it does not look tappable.
                              style: complete
                                  ? null
                                  : OutlinedButton.styleFrom(
                                      disabledForegroundColor: theme
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.38),
                                      side: BorderSide(
                                        color: theme.colorScheme.onSurface
                                            .withValues(alpha: 0.12),
                                      ),
                                    ),
                              onPressed: complete && !testing.value
                                  ? test
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey('ai-save'),
                              onPressed: complete ? save : null,
                              child: Text(
                                localText(
                                  context,
                                  'Save and use',
                                  'Simpan & pakai',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (testResult.value case (final ok, final text))
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          0,
                        ).onDesktopPageLine(context),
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
                    SettingsGroupHeading(
                      label: localText(
                        context,
                        'Common questions',
                        'Pertanyaan umum',
                      ),
                    ),
                    FaqCard(items: aiTranslateFaq(context)),
                    if (savedKey != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          16,
                          16,
                          0,
                        ).onDesktopPageLine(context),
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

/// What people ask about AI Translate, answered at the bottom of its page.
List<(String, String)> aiTranslateFaq(BuildContext context) => [
  (
    localText(context, 'Which services work?', 'Layanan apa saja yang bisa?'),
    localText(
      context,
      'Any service with the OpenAI chat format. Not in the list? Pick Other '
          'and paste its address.',
      'Layanan apa pun dengan format chat OpenAI. Tidak ada di daftar? Pilih '
          'Lainnya lalu tempel alamatnya.',
    ),
  ),
  (
    localText(
      context,
      'I have a Google Cloud key for Vision and Translation',
      'Aku punya key Google Cloud untuk Vision dan Translation',
    ),
    localText(
      context,
      'Choose Google Cloud under Translator instead. AI Translate is for '
          'chat models such as Gemini, which that key cannot reach.',
      'Pilih Google Cloud di Penerjemah. AI Translate untuk model chat '
          'seperti Gemini, yang tidak bisa dijangkau key itu.',
    ),
  ),
  (
    localText(context, 'What is sent?', 'Apa yang dikirim?'),
    localText(
      context,
      'Only the text read from the page, straight to the service you chose. '
          'Never the images.',
      'Hanya teks yang dibaca dari halaman, langsung ke layanan pilihanmu. '
          'Gambarnya tidak pernah.',
    ),
  ),
  (
    localText(context, 'Where is my key kept?', 'Key-ku disimpan di mana?'),
    localText(
      context,
      "In this device's keychain. Kuchie has no server in between.",
      'Di keychain perangkat ini. Tidak ada server Kuchie di tengahnya.',
    ),
  ),
  (
    localText(context, 'Does it cost anything?', 'Apakah berbayar?'),
    localText(
      context,
      'The service bills you for what you use; many have a free plan. Kuchie '
          'takes nothing.',
      'Layanan menagih sesuai pemakaian; banyak yang punya paket gratis. '
          'Kuchie tidak mengambil apa pun.',
    ),
  ),
  (
    localText(
      context,
      'A page says "too many requests"?',
      'Halaman bilang "terlalu banyak permintaan"?',
    ),
    localText(
      context,
      "Free plans allow only a few requests a minute. Kuchie waits and tries "
          'again; tap the retry button on the page later.',
      'Paket gratis hanya mengizinkan sedikit permintaan per menit. Kuchie '
          'menunggu lalu mencoba lagi; ketuk tombol ulang di halaman nanti.',
    ),
  ),
];

/// The service's models to choose from. A search narrows the list, which
/// runs to hundreds on OpenRouter.
class _ModelSheet extends HookWidget {
  const _ModelSheet({required this.models, required this.current});

  final List<String> models;
  final String current;

  @override
  Widget build(BuildContext context) {
    final query = useState('');
    final words = query.value.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    final shown = [
      for (final id in models)
        if (words.every(id.toLowerCase().contains)) id,
    ];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.75,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetHeader(title: localText(context, 'Model', 'Model')),
          if (models.length > 8)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SearchField(
                autofocus: false,
                labelText: localText(context, 'Search models', 'Cari model'),
                onChanged: (value) => query.value = value ?? '',
              ),
            ),
          Flexible(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      localText(
                        context,
                        'No model matches',
                        'Tidak ada model yang cocok',
                      ),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom + 8,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (_, i) => ListTile(
                      title: Text(shown[i]),
                      trailing: shown[i] == current
                          ? const Icon(FluentIcons.checkmark_24_regular)
                          : null,
                      onTap: () => Navigator.pop(context, shown[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
