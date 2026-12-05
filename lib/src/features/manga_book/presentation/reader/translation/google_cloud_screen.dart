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
import '../../../../../widgets/desktop/desktop_top_bar.dart';
import '../../../../../widgets/faq_card.dart';
import '../../../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import '../../../../settings/widgets/settings_group_card/settings_group_card.dart';
import 'ai_translate.dart';
import 'ai_translate_screen.dart';
import 'google_cloud_translate.dart';
import 'page_translation_settings.dart';

/// Settings › Translation › Google Cloud › Set up.
void openGoogleCloudSetup(BuildContext context) => unawaited(
  detailNavigator(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const GoogleCloudScreen())),
);

const _credentialsUrl = 'https://console.cloud.google.com/apis/credentials';

/// A line a test translates.
const _sample = ['一緒に学校に行こう!'];

class GoogleCloudScreen extends HookConsumerWidget {
  const GoogleCloudScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = useTextEditingController();
    final keyTouched = useRef(false);
    final savedKey = ref.watch(googleCloudApiKeyProvider).value;
    useEffect(() {
      if (!keyTouched.value && savedKey != null) key.text = savedKey;
      return null;
    }, [savedKey]);
    useListenable(key);
    final showKey = useState(false);
    final testing = useState(false);
    final testResult = useState<(bool ok, String text)?>(null);
    final translator = useMemoized(GoogleCloudTranslator.new);
    useEffect(() => translator.close, [translator]);
    final complete = key.text.trim().isNotEmpty;
    GoogleCloudConfig config() => GoogleCloudConfig(apiKey: key.text.trim());

    Future<void> test() async {
      testing.value = true;
      testResult.value = null;
      try {
        final lines = await translator.test(
          config: config(),
          sample: _sample,
          target: ref.read(pageTranslationTargetProvider),
        );
        if (context.mounted) {
          testResult.value = (
            true,
            'Cloud Vision ✓  Cloud Translation ✓\n'
                '${_sample.single} → ${lines.join(' ')}',
          );
        }
      } on GoogleCloudServiceException catch (error) {
        if (context.mounted) {
          testResult.value = (
            false,
            '${error.service}: ${aiTranslateFailureText(context, error.error)}',
          );
        }
      } finally {
        if (context.mounted) testing.value = false;
      }
    }

    Future<void> save() async {
      await ref.read(googleCloudApiKeyProvider.notifier).save(key.text);
      ref.read(pageTranslationEngineProvider.notifier).update('google');
      if (context.mounted) unawaited(Navigator.maybePop(context));
    }

    Future<void> remove() async {
      await ref.read(googleCloudApiKeyProvider.notifier).save(null);
      if (ref.read(pageTranslationEngineProvider) == 'google') {
        ref.read(pageTranslationEngineProvider.notifier).update('apple');
      }
      if (context.mounted) unawaited(Navigator.maybePop(context));
    }

    final theme = context.theme;
    final topBar = showsMergedTopBar(context);
    const title = Text('Google Cloud');
    final scaffold = Scaffold(
      appBar: topBar ? null : detailNavigationAppBar(context, title: title),
      body: Center(
        child: ConstrainedBox(
          constraints: settingsPageConstraints(context),
          child: ListView(
            padding: settingsPagePadding(context),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const SizedBox(height: 8),
              SettingsGroupCard(
                children: [
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: TextField(
                          key: const ValueKey('google-api-key'),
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
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: TextButton.icon(
                            icon: const Icon(FluentIcons.key_24_regular),
                            label: Text(
                              localText(
                                context,
                                'Open Google Cloud credentials',
                                'Buka kredensial Google Cloud',
                              ),
                            ),
                            onPressed: () => launchUrlInWeb(
                              context,
                              _credentialsUrl,
                              ref.read(toastProvider),
                            ),
                          ),
                        ),
                      ),
                    ],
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
                        key: const ValueKey('google-test'),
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
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.12,
                                  ),
                                ),
                              ),
                        onPressed: complete && !testing.value ? test : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('google-save'),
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
                    key: const ValueKey('google-test-result'),
                    margin: EdgeInsets.zero,
                    color: ok
                        ? theme.colorScheme.secondaryContainer
                        : theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        text,
                        style: TextStyle(
                          color: ok
                              ? theme.colorScheme.onSecondaryContainer
                              : theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              if (savedKey != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: TextButton(
                    key: const ValueKey('google-remove'),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: remove,
                    child: Text(localText(context, 'Remove key', 'Hapus key')),
                  ),
                ),
              SettingsGroupHeading(
                label: localText(
                  context,
                  'Common questions',
                  'Pertanyaan umum',
                ),
              ),
              FaqCard(items: googleCloudFaq(context)),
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

/// What people ask about Google Cloud, answered at the bottom of its page.
List<(String, String)> googleCloudFaq(BuildContext context) => [
  (
    localText(context, 'What does the key need?', 'Key-nya butuh apa?'),
    localText(
      context,
      'A Google Cloud project with Cloud Vision API and Cloud Translation API '
          'turned on. The key may be limited to just those two APIs. If it is '
          'limited to iOS apps, add $googleCloudBundleId.',
      'Proyek Google Cloud dengan Cloud Vision API dan Cloud Translation API '
          'aktif. Key boleh dibatasi ke dua API itu saja. Jika dibatasi ke '
          'aplikasi iOS, tambahkan $googleCloudBundleId.',
    ),
  ),
  (
    localText(context, 'What is sent?', 'Apa yang dikirim?'),
    localText(
      context,
      'The page image goes to Cloud Vision to be read, and its text to Cloud '
          'Translation, straight from this device with your key. The key '
          "stays in this device's keychain.",
      'Gambar halaman dikirim ke Cloud Vision untuk dibaca, dan teksnya ke '
          'Cloud Translation, langsung dari perangkat ini dengan key milikmu. '
          'Key tersimpan di keychain perangkat ini.',
    ),
  ),
  (
    localText(context, 'Does it cost anything?', 'Apakah berbayar?'),
    localText(
      context,
      'Google bills your project. Each month the first 1,000 images read and '
          '500,000 characters translated are free; a long strip counts as '
          'several images. A translated page is kept and never sent again.',
      'Google menagih proyekmu. Tiap bulan 1.000 gambar pertama yang dibaca '
          'dan 500.000 karakter pertama yang diterjemahkan gratis; satu strip '
          'panjang dihitung beberapa gambar. Halaman yang sudah diterjemahkan '
          'disimpan dan tidak dikirim lagi.',
    ),
  ),
];
