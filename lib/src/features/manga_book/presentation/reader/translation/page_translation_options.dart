// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/app_bottom_sheet.dart';
import '../../../../../widgets/compact_switch.dart';
import '../../../../../widgets/popup_widgets/app_dialog.dart';
import '../../../../local_collection/presentation/local_ui.dart';
import 'ai_translate.dart';
import 'ai_translate_screen.dart';
import 'google_cloud_screen.dart';
import 'google_cloud_translate.dart';
import 'page_clean.dart';
import 'page_translation_service.dart';
import 'page_translation_settings.dart';
import 'page_translation_text.dart';

/// The options shared by Settings › Translation and the reader's
/// Translate button, so both always read the same.

/// Translate pages on or off. Off and greyed out where the device cannot
/// translate.
class PageTranslationSwitchTile extends ConsumerWidget {
  const PageTranslationSwitchTile({super.key, this.showSubtitle = true});

  final bool showSubtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(pageTranslationPossibleProvider) ?? false;
    final enabled = ref.watch(pageTranslationEnabledProvider) ?? false;
    return CompactSwitchListTile(
      controlAffinity: ListTileControlAffinity.trailing,
      secondary: const Icon(FluentIcons.translate_24_regular),
      title: Text(localText(context, 'Translate pages', 'Terjemahkan halaman')),
      subtitle: showSubtitle
          ? Text(
              localText(
                context,
                'Written over the page in your language',
                'Ditulis di atas halaman dalam bahasamu',
              ),
            )
          : null,
      value: enabled && available,
      onChanged: available
          ? (value) {
              ref.read(pageTranslationEnabledProvider.notifier).update(value);
              ref.read(pageTranslationServiceProvider).resetFailures();
            }
          : null,
    );
  }
}

/// Clean translation on or off: the original text is erased and the
/// translation lettered in its place. Turning it on says what the drawing
/// model is for and lets the reader choose to download it or go without.
class PageCleanTile extends ConsumerWidget {
  const PageCleanTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final possible =
        (ref.watch(pageTranslationPossibleProvider) ?? false) &&
        ref.watch(pageCleanPossibleProvider);
    final enabled = ref.watch(pageCleanEnabledProvider) ?? false;
    final on = enabled && possible;
    return CompactSwitchListTile(
      key: const ValueKey('translation-clean'),
      controlAffinity: ListTileControlAffinity.trailing,
      secondary: const Icon(FluentIcons.paint_brush_24_regular),
      title: Text(localText(context, 'Clean translation', 'Terjemahan bersih')),
      subtitle: Text(
        possible
            ? localText(
                context,
                'Erases the original text and writes the translation in its '
                    'place',
                'Menghapus teks asli dan menulis terjemahan di tempatnya',
              )
            : localText(
                context,
                'Needs Google Cloud or AI Translate',
                'Butuh Google Cloud atau AI Translate',
              ),
      ),
      value: on,
      onChanged: possible
          ? (value) async {
              final setting = ref.read(pageCleanEnabledProvider.notifier);
              final model = ref.read(pageCleanModelProvider.notifier);
              final state = ref.read(pageCleanModelProvider);
              if (!value ||
                  state == CleanModelState.ready ||
                  state == CleanModelState.downloading) {
                setting.update(value);
                return;
              }
              final download = await chooseCleanModel(context);
              if (download == null) return;
              setting.update(true);
              if (download) unawaited(model.download());
            }
          : null,
    );
  }
}

/// Asks, before clean translation first turns on, whether to download the
/// drawing model: true to download, false to go without, null to leave
/// clean translation off.
Future<bool?> chooseCleanModel(BuildContext context) => showAppDialog<bool>(
  context: context,
  builder: (context) => AppDialogPanel(
    title: localText(context, 'Clean translation', 'Terjemahan bersih'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          localText(
            context,
            'Text in plain bubbles is erased as is. Text over art needs a '
                'drawing model to redraw what is behind it.',
            'Teks di balon polos langsung dihapus. Teks di atas gambar butuh '
                'model gambar untuk menggambar ulang latar di baliknya.',
          ),
        ),
        const SizedBox(height: 12),
        _CleanChoice(
          key: const ValueKey('clean-choice-model'),
          recommended: true,
          title: localText(
            context,
            'With the drawing model',
            'Dengan model gambar',
          ),
          lines: [
            localText(
              context,
              'Neatest: text over art is erased too.',
              'Paling rapi: teks di atas gambar ikut dihapus.',
            ),
            localText(
              context,
              'Downloads ${CleanModel.sizeMb} MB once and runs on this device. '
                  'A little slower on pages with art. Delete it any time.',
              'Unduh ${CleanModel.sizeMb} MB sekali, berjalan di perangkat. '
                  'Sedikit lebih lama di halaman bergambar. Bisa dihapus '
                  'kapan saja.',
            ),
          ],
          onTap: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: 8),
        _CleanChoice(
          key: const ValueKey('clean-choice-plain'),
          title: localText(context, 'Without it', 'Tanpa model'),
          lines: [
            localText(
              context,
              'Plain bubbles are clean; text over art gets a translation '
                  'label on top.',
              'Balon polos tetap bersih; teks di atas gambar diberi label '
                  'terjemahan.',
            ),
            localText(
              context,
              'Nothing to download, a little faster.',
              'Tanpa unduhan, sedikit lebih cepat.',
            ),
          ],
          onTap: () => Navigator.pop(context, false),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ),
    ],
  ),
);

class _CleanChoice extends StatelessWidget {
  const _CleanChoice({
    super.key,
    required this.title,
    required this.lines,
    required this.onTap,
    this.recommended = false,
  });

  final String title;
  final List<String> lines;
  final VoidCallback onTap;
  final bool recommended;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final text = context.theme.textTheme;
    return Material(
      color: recommended
          ? colors.primaryContainer.withValues(alpha: 0.5)
          : colors.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: recommended ? colors.primary : colors.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (recommended)
                    Text(
                      localText(context, 'Recommended', 'Disarankan'),
                      style: text.labelSmall?.copyWith(color: colors.primary),
                    ),
                ],
              ),
              for (final line in lines) ...[
                const SizedBox(height: 4),
                Text(
                  line,
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The drawing model clean translation uses for text over art: whether it
/// is here, its download as it happens (with a way to stop it), and a way
/// to delete it. Hidden while clean translation is off and nothing is here;
/// with [onlyWhenMissing] (the reader's sheet) also once it is ready.
class PageCleanModelTile extends ConsumerWidget {
  const PageCleanModelTile({super.key, this.onlyWhenMissing = false});

  final bool onlyWhenMissing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pageCleanModelProvider);
    // The switch above, whether pages are being translated or not.
    final on =
        (ref.watch(pageCleanEnabledProvider) ?? false) &&
        (ref.watch(pageTranslationPossibleProvider) ?? false) &&
        ref.watch(pageCleanPossibleProvider);
    final model = ref.read(pageCleanModelProvider.notifier);
    final here =
        state == CleanModelState.ready || state == CleanModelState.downloading;
    if (state == CleanModelState.checking ||
        !(on || here) ||
        (onlyWhenMissing && state == CleanModelState.ready)) {
      return const SizedBox.shrink();
    }
    final colors = context.theme.colorScheme;
    final size = '${CleanModel.sizeMb} MB';
    final Widget subtitle;
    final Widget trailing;
    switch (state) {
      case CleanModelState.downloading:
        subtitle = ValueListenableBuilder(
          valueListenable: PageCleanChannel.downloaded,
          builder: (context, done, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: done > 0 && done < 1 ? done : null,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                done < 1
                    ? localText(
                        context,
                        'Downloading ${(done * 100).round()}% of $size',
                        'Mengunduh ${(done * 100).round()}% dari $size',
                      )
                    : localText(
                        context,
                        'Getting it ready…',
                        'Menyiapkan model…',
                      ),
              ),
            ],
          ),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-cancel'),
          onPressed: () => unawaited(model.cancel()),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        );
      case CleanModelState.ready:
        subtitle = Text(
          localText(
            context,
            '$size on this device, redraws art behind text',
            '$size di perangkat ini, menggambar ulang latar di balik teks',
          ),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-delete'),
          style: TextButton.styleFrom(foregroundColor: colors.error),
          onPressed: () async {
            if (await _confirmDelete(context)) unawaited(model.delete());
          },
          child: Text(localText(context, 'Delete', 'Hapus')),
        );
      case CleanModelState.failed:
        subtitle = Text(
          localText(
            context,
            'Not downloaded. Check the connection and try again.',
            'Gagal mengunduh. Periksa koneksi lalu coba lagi.',
          ),
          style: TextStyle(color: colors.error),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-download'),
          onPressed: () => unawaited(model.download()),
          child: Text(localText(context, 'Try again', 'Coba lagi')),
        );
      case CleanModelState.missing || CleanModelState.checking:
        subtitle = Text(
          localText(
            context,
            'Not downloaded: text over art gets a translation label',
            'Belum diunduh: teks di atas gambar diberi label terjemahan',
          ),
        );
        trailing = TextButton(
          key: const ValueKey('clean-model-download'),
          onPressed: () => unawaited(model.download()),
          child: Text(localText(context, 'Download $size', 'Unduh $size')),
        );
    }
    return ListTile(
      key: const ValueKey('clean-model'),
      leading: const Icon(FluentIcons.image_edit_24_regular),
      title: Text(localText(context, 'Drawing model', 'Model gambar')),
      subtitle: subtitle,
      trailing: trailing,
    );
  }
}

Future<bool> _confirmDelete(BuildContext context) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialogPanel(
        title: localText(
          context,
          'Delete the drawing model?',
          'Hapus model gambar?',
        ),
        content: Text(
          localText(
            context,
            'Frees ${CleanModel.sizeMb} MB. Text over art gets a translation '
                'label until you download it again; plain bubbles stay clean.',
            'Mengosongkan ${CleanModel.sizeMb} MB. Teks di atas gambar diberi '
                'label terjemahan sampai model diunduh lagi; balon polos tetap '
                'bersih.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            key: const ValueKey('clean-model-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: context.theme.colorScheme.error,
              foregroundColor: context.theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(localText(context, 'Delete', 'Hapus')),
          ),
        ],
      ),
    ) ??
    false;

/// "Translate from" and "Translate to", each opening a list of languages.
class PageTranslationLanguageTiles extends ConsumerWidget {
  const PageTranslationLanguageTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(pageTranslationPossibleProvider) ?? false;
    final source = ref.watch(pageTranslationSourceProvider);
    final target = ref.watch(pageTranslationTargetProvider);
    final followsApp = !translationTargets.containsKey(
      ref.watch(pageTranslationTargetChoiceProvider),
    );
    final targetName = translationTargets[target] ?? target;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          key: const ValueKey('translation-from'),
          enabled: available,
          leading: const Icon(FluentIcons.text_grammar_settings_24_regular),
          title: Text(localText(context, 'Translate from', 'Terjemahkan dari')),
          subtitle: Text(
            source == null
                ? _detectLabel(context)
                : translationTargets[source] ?? source,
          ),
          trailing: const Icon(FluentIcons.chevron_right_24_regular),
          onTap: () => _choose(context, ref, source: true),
        ),
        ListTile(
          key: const ValueKey('translation-to'),
          enabled: available,
          leading: const Icon(FluentIcons.local_language_24_regular),
          title: Text(localText(context, 'Translate to', 'Terjemahkan ke')),
          subtitle: Text(
            followsApp
                ? '$targetName · ${_appLanguageLabel(context)}'
                : targetName,
          ),
          trailing: const Icon(FluentIcons.chevron_right_24_regular),
          onTap: () => _choose(context, ref, source: false),
        ),
      ],
    );
  }

  static String _detectLabel(BuildContext context) =>
      localText(context, 'Detect automatically', 'Deteksi otomatis');

  static String _appLanguageLabel(BuildContext context) =>
      localText(context, 'App language', 'Bahasa aplikasi');

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    required bool source,
  }) async {
    final current = source
        ? ref.read(pageTranslationSourceProvider)
        : switch (ref.read(pageTranslationTargetChoiceProvider)) {
            final String code when translationTargets.containsKey(code) => code,
            _ => null,
          };
    final appTarget = defaultTranslationTarget(
      ref.read(l10nProvider) ?? PlatformDispatcher.instance.locale,
    );
    final other = source
        ? ref.read(pageTranslationTargetProvider)
        : ref.read(pageTranslationSourceProvider);
    // A record, so "detect" / "app language" (null) differs from a dismiss.
    final chosen = await showAppBottomSheet<(String?,)>(
      context: context,
      builder: (sheet) {
        final check = Icon(
          FluentIcons.checkmark_24_regular,
          color: sheet.theme.colorScheme.primary,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetHeader(
              title: source
                  ? localText(sheet, 'Translate from', 'Terjemahkan dari')
                  : localText(sheet, 'Translate to', 'Terjemahkan ke'),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(sheet).bottom + 8,
                ),
                children: [
                  ListTile(
                    title: Text(
                      source ? _detectLabel(sheet) : _appLanguageLabel(sheet),
                    ),
                    subtitle: Text(
                      source
                          ? localText(
                              sheet,
                              'Recommended. Each page is checked on its own.',
                              'Disarankan. Bahasa tiap halaman dikenali '
                                  'sendiri.',
                            )
                          : translationTargets[appTarget] ?? appTarget,
                    ),
                    trailing: current == null ? check : null,
                    onTap: () => Navigator.pop(sheet, (null,)),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  for (final MapEntry(:key, :value)
                      in translationTargets.entries)
                    ListTile(
                      title: Text(value),
                      // Translating a language into itself does nothing:
                      // say so rather than leave the pages untouched.
                      subtitle: key == other
                          ? Text(
                              source
                                  ? localText(
                                      sheet,
                                      'Same as the language you translate to',
                                      'Sama dengan bahasa tujuan',
                                    )
                                  : localText(
                                      sheet,
                                      'Same as the language you translate from',
                                      'Sama dengan bahasa asal',
                                    ),
                            )
                          : null,
                      trailing: key == current ? check : null,
                      onTap: () => Navigator.pop(sheet, (key,)),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (chosen == null) return;
    final (code,) = chosen;
    if (source) {
      ref.read(pageTranslationSourceChoiceProvider.notifier).update(code);
    } else {
      ref.read(pageTranslationTargetChoiceProvider.notifier).update(code);
    }
    ref.read(pageTranslationServiceProvider).resetFailures();
  }
}

/// Which translator is used: Apple Translation on the device, or AI
/// Translate with the person's own key. Laid out like Sync's methods.
class PageTranslationEngineTiles extends ConsumerWidget {
  const PageTranslationEngineTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.theme.colorScheme;
    final capabilities = ref.watch(pageTranslationCapabilitiesProvider).value;
    final apple = capabilities?.translate ?? false;
    final config = ref.watch(aiTranslateConfigProvider);
    final aiChosen = ref.watch(pageTranslationAiProvider) != null;
    final google = ref.watch(googleCloudConfigProvider);
    final googleChosen = ref.watch(pageTranslationGoogleProvider) != null;
    final appleChosen = !aiChosen && !googleChosen;
    void choose(String engine) =>
        ref.read(pageTranslationEngineProvider.notifier).update(engine);

    Widget radio(bool on, bool enabled) => Icon(
      on
          ? Icons.radio_button_checked_rounded
          : Icons.radio_button_unchecked_rounded,
      color: on
          ? colors.primary
          : colors.onSurfaceVariant.withValues(alpha: enabled ? 1 : 0.4),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: appleChosen,
          child: ListTile(
            key: const ValueKey('translation-apple'),
            enabled: apple,
            leading: radio(appleChosen && apple, apple),
            title: const Text('Apple Translation'),
            subtitle: Text(
              apple || capabilities == null
                  ? localText(
                      context,
                      'On this device, free, offline',
                      'Di perangkat ini, gratis, offline',
                    )
                  : localText(
                      context,
                      'Needs iOS 18 or later.',
                      'Butuh iOS 18 atau lebih baru.',
                    ),
            ),
            onTap: () => choose('apple'),
          ),
        ),
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: googleChosen,
          child: ListTile(
            key: const ValueKey('translation-google'),
            leading: radio(googleChosen, true),
            title: const Text('Google Cloud'),
            subtitle: Text(
              localText(
                context,
                'Cloud Vision + Translation, with your own key',
                'Cloud Vision + Translation, dengan key milikmu',
              ),
            ),
            trailing: TextButton(
              key: const ValueKey('translation-google-setup'),
              onPressed: () => openGoogleCloudSetup(context),
              child: Text(
                google == null
                    ? localText(context, 'Set up', 'Atur')
                    : localText(context, 'Edit', 'Ubah'),
              ),
            ),
            onTap: () => google == null
                ? openGoogleCloudSetup(context)
                : choose('google'),
          ),
        ),
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: aiChosen,
          child: ListTile(
            key: const ValueKey('translation-ai'),
            leading: radio(aiChosen, true),
            title: const Text('AI Translate'),
            subtitle: Text(
              config == null
                  ? localText(
                      context,
                      'ChatGPT, Claude, Gemini and more, with your own key',
                      'ChatGPT, Claude, Gemini dll., dengan key milikmu',
                    )
                  : '${config.provider == AiProvider.custom ? Uri.tryParse(config.baseUrl)?.host ?? config.baseUrl : config.provider.name} · ${config.model}',
            ),
            trailing: TextButton(
              key: const ValueKey('translation-ai-setup'),
              onPressed: () => openAiTranslateSetup(context),
              child: Text(
                config == null
                    ? localText(context, 'Set up', 'Atur')
                    : localText(context, 'Edit', 'Ubah'),
              ),
            ),
            onTap: () =>
                config == null ? openAiTranslateSetup(context) : choose('ai'),
          ),
        ),
      ],
    );
  }
}

/// The reader's Translate button: on or off, the languages, the original
/// for a moment, and a way to every translation setting.
Future<void> showPageTranslationSheet(
  BuildContext context, {
  required VoidCallback onAllSettings,
}) => showAppBottomSheet<void>(
  context: context,
  builder: (sheet) => _PageTranslationSheet(
    onAllSettings: () {
      Navigator.pop(sheet);
      onAllSettings();
    },
  ),
);

class _PageTranslationSheet extends ConsumerWidget {
  const _PageTranslationSheet({required this.onAllSettings});

  final VoidCallback onAllSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final possible = ref.watch(pageTranslationPossibleProvider);
    final active = ref.watch(pageTranslationActiveProvider);
    final showingOriginal = ref.watch(pageTranslationShowOriginalProvider);
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetHeader(
            title: localText(context, 'Translation', 'Terjemahan'),
          ),
          if (possible == false)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                localText(
                  context,
                  'Translating pages needs iOS 18, or Google Cloud or AI '
                      'Translate set up in all translation settings.',
                  'Menerjemahkan halaman butuh iOS 18, atau Google Cloud atau '
                      'AI Translate yang diatur di semua pengaturan terjemahan.',
                ),
                style: TextStyle(color: context.theme.colorScheme.error),
              ),
            ),
          const PageTranslationSwitchTile(showSubtitle: false),
          const PageTranslationLanguageTiles(),
          // While reading: the drawing model's download, or that it is
          // missing, so text over art left with a label is explained.
          if (active) const PageCleanModelTile(onlyWhenMissing: true),
          if (active)
            CompactSwitchListTile(
              key: const ValueKey('translation-show-original'),
              controlAffinity: ListTileControlAffinity.trailing,
              secondary: const Icon(FluentIcons.eye_24_regular),
              title: Text(
                localText(context, 'Show original', 'Tampilkan teks asli'),
              ),
              subtitle: Text(
                localText(
                  context,
                  'Hides the translations on every page until you turn '
                      'this off. Long press a page for that page only.',
                  'Menyembunyikan terjemahan di semua halaman sampai ini '
                      'dimatikan. Tahan halaman untuk halaman itu saja.',
                ),
              ),
              value: showingOriginal,
              onChanged: (_) => ref
                  .read(pageTranslationShowOriginalProvider.notifier)
                  .toggle(),
            ),
          const Divider(indent: 16, endIndent: 16),
          ListTile(
            key: const ValueKey('translation-all-settings'),
            leading: const Icon(FluentIcons.settings_24_regular),
            title: Text(
              localText(
                context,
                'All translation settings',
                'Semua pengaturan terjemahan',
              ),
            ),
            trailing: const Icon(FluentIcons.chevron_right_24_regular),
            onTap: onAllSettings,
          ),
        ],
      ),
    );
  }
}
