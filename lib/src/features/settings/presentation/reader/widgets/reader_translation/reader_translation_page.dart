// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/platform/platform_runtime.dart';
import '../../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../../../widgets/faq_card.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../manga_book/presentation/reader/translation/page_clean.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_options.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_settings.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../../../widgets/settings_hero/settings_hero_card.dart';

/// Settings › Reader › Translation (also More › Translation).
class ReaderTranslationPage extends ConsumerWidget {
  const ReaderTranslationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final possible = ref.watch(pageTranslationPossibleProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (possible == false)
          Padding(
            padding: EdgeInsets.fromLTRB(
              28,
              0,
              16,
              16,
            ).onDesktopPageLine(context),
            child: Text(
              translationUnavailableText(context),
              style: TextStyle(color: context.theme.colorScheme.error),
            ),
          ),
        // iOS: a page whose bubble swaps to the translation.
        if (settingsUseIOSGroups(context)) ...[
          SettingsHeroCard(
            title: localText(context, 'Translate pages', 'Terjemahkan halaman'),
            description: localText(
              context,
              'Text is written over the page in your language, in the same bubble.',
              'Teks ditulis di atas halaman dalam bahasamu, di gelembung yang sama.',
            ),
            artFirst: true,
            art: TranslationArt(
              original: 'なにこれ？',
              translation: localText(context, 'What is this?', 'Apa ini?'),
              translated: ref.watch(pageTranslationEnabledProvider) ?? false,
            ),
          ),
          const SizedBox(height: 26),
        ],
        const SettingsGroupCard(
          children: [
            SettingsHighlightTarget(
              id: 'readerTranslation',
              child: PageTranslationSwitchTile(),
            ),
          ],
        ),
        SettingsGroupHeading(label: localText(context, 'Languages', 'Bahasa')),
        const SettingsGroupCard(children: [PageTranslationLanguageTiles()]),
        SettingsGroupHeading(
          label: localText(context, 'Translator', 'Penerjemah'),
        ),
        const SettingsGroupCard(children: [PageTranslationEngineTiles()]),
        SettingsGroupHeading(label: localText(context, 'Lettering', 'Huruf')),
        SettingsGroupCard(
          children: [
            const PageCleanTile(),
            if (CleanModel.available) const PageCleanModelTile(),
          ],
        ),
        SettingsGroupHeading(
          label: localText(context, 'Common questions', 'Pertanyaan umum'),
        ),
        FaqCard(
          items: [
            (
              localText(
                context,
                'What if a translation looks wrong?',
                'Bagaimana jika terjemahan terasa salah?',
              ),
              localText(
                context,
                'Long press the page to see it as drawn, or turn on Show '
                    'original in the reader. AI Translate keeps names and '
                    'the story in mind best.',
                'Tahan halaman untuk melihat aslinya, atau nyalakan Tampilkan '
                    'teks asli di reader. AI Translate paling paham nama dan '
                    'alur cerita.',
              ),
            ),
            (
              localText(
                context,
                'When should I pick the page language?',
                'Kapan perlu memilih bahasa halaman?',
              ),
              localText(
                context,
                'Only when detection gets a series wrong. Pages already in '
                    'your language are left as they are.',
                'Hanya jika deteksi salah mengenali sebuah seri. Halaman yang '
                    'sudah berbahasamu dibiarkan apa adanya.',
              ),
            ),
            (
              localText(
                context,
                'Does Apple Translation send anything?',
                'Apakah Apple Translation mengirim sesuatu?',
              ),
              isAndroidRuntime
                  ? localText(
                      context,
                      'Not your pages: they are read and translated on this '
                          'device. ML Kit tells Google how well it runs, and '
                          'downloads a language the first time it is needed.',
                      'Bukan halamanmu: halaman dibaca dan diterjemahkan di '
                          'perangkat ini. ML Kit melaporkan kinerjanya ke '
                          'Google, dan mengunduh bahasa saat pertama kali '
                          'dibutuhkan.',
                    )
                  : localText(
                      context,
                      'No, pages are read and translated on this device. The first '
                          'time a language is needed, iOS asks to download it.',
                      'Tidak, halaman dibaca dan diterjemahkan di perangkat ini. '
                          'Saat sebuah bahasa pertama kali dibutuhkan, iOS meminta '
                          'izin mengunduhnya.',
                    ),
            ),
            if (CleanModel.available)
              (
                localText(
                  context,
                  'What does clean translation download?',
                  'Apa yang diunduh terjemahan bersih?',
                ),
                localText(
                  context,
                  'Only a drawing model you choose, once: LaMa '
                      '(${CleanModel.lama.sizeMb} MB, neatest) or MI-GAN '
                      '(${CleanModel.migan.sizeMb} MB, light). It redraws art '
                      'behind text on this device. With no model, text over '
                      'art gets a label. Change or delete it under Lettering.',
                  'Hanya model gambar yang kamu pilih, sekali: LaMa '
                      '(${CleanModel.lama.sizeMb} MB, paling rapi) atau MI-GAN '
                      '(${CleanModel.migan.sizeMb} MB, ringan). Model ini '
                      'menggambar ulang latar di balik teks, di perangkat ini. '
                      'Tanpa model, teks di atas gambar diberi label. Ganti '
                      'atau hapus di bagian Huruf.',
                ),
              ),
            (
              localText(
                context,
                'What do AI Translate and Google Cloud send?',
                'Apa yang dikirim AI Translate dan Google Cloud?',
              ),
              localText(
                context,
                'AI Translate: only the text read from the page. Google '
                    'Cloud: the page image to Cloud Vision and its text to '
                    'Cloud Translation. Both go straight from this device '
                    'with your key.',
                'AI Translate: hanya teks yang dibaca dari halaman. Google '
                    'Cloud: gambar halaman ke Cloud Vision dan teksnya ke '
                    'Cloud Translation. Keduanya langsung dari perangkat ini '
                    'dengan key milikmu.',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Why translation is off on this device: Apple Translation needs iOS 18.
String translationUnavailableText(BuildContext context) {
  final version = iosVersion();
  if (version == null) {
    return localText(
      context,
      'Apple Translation needs iOS 18 or later. Set up Google Cloud or AI '
          'Translate below to translate on this device.',
      'Apple Translation butuh iOS 18 atau lebih baru. Atur Google Cloud atau '
          'AI Translate di bawah untuk menerjemahkan di perangkat ini.',
    );
  }
  return localText(
    context,
    'Apple Translation needs iOS 18 or later; this device has iOS $version. '
        'Set up Google Cloud or AI Translate below to translate here.',
    'Apple Translation butuh iOS 18 atau lebih baru; perangkat ini memakai '
        'iOS $version. Atur Google Cloud atau AI Translate di bawah untuk '
        'menerjemahkan di sini.',
  );
}

/// "16.4" from iOS's "Version 16.4 (Build 20E247)"; null elsewhere.
String? iosVersion() {
  if (kIsWeb || !Platform.isIOS) return null;
  return RegExp(
    r'(\d+(\.\d+)*)',
  ).firstMatch(Platform.operatingSystemVersion)?.group(1);
}
