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
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../manga_book/presentation/reader/translation/ai_translate.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_options.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_settings.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

/// Settings › Reader › Translation (also More › Translation).
class ReaderTranslationPage extends ConsumerWidget {
  const ReaderTranslationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final possible = ref.watch(pageTranslationPossibleProvider);
    final ai = ref.watch(pageTranslationAiProvider);
    final note = context.theme.textTheme.bodySmall?.copyWith(
      color: context.theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (possible == false)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 16, 16),
            child: Text(
              translationUnavailableText(context),
              style: TextStyle(color: context.theme.colorScheme.error),
            ),
          ),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 16, 0),
          child: Text(
            localText(
              context,
              'Pick the language only when detection gets a series wrong. '
                  'Pages already in your language are left as they are.',
              'Pilih bahasanya hanya jika deteksi salah mengenali sebuah '
                  'seri. Halaman yang sudah berbahasamu dibiarkan apa adanya.',
            ),
            style: note,
          ),
        ),
        SettingsGroupHeading(
          label: localText(context, 'Translator', 'Penerjemah'),
        ),
        const SettingsGroupCard(children: [PageTranslationEngineTiles()]),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 16, 0),
          child: Text(
            ai == null
                ? localText(
                    context,
                    'Pages are read and translated on this device; nothing is '
                        'sent anywhere. The first time a language is needed, '
                        'iOS asks to download it.',
                    'Halaman dibaca dan diterjemahkan di perangkat ini; tidak '
                        'ada yang dikirim ke mana pun. Saat sebuah bahasa '
                        'pertama kali dibutuhkan, iOS meminta izin '
                        'mengunduhnya.',
                  )
                : localText(
                    context,
                    'Pages are read on this device. Only their text goes to '
                        'the AI service you chose, with your key; it may bill '
                        'you for what you use.',
                    'Halaman dibaca di perangkat ini. Hanya teksnya yang '
                        'dikirim ke layanan AI pilihanmu, dengan key milikmu; '
                        'layanan itu bisa menagih sesuai pemakaian.',
                  ),
            style: note,
          ),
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
      'Apple Translation needs iOS 18 or later. Set up AI Translate below to '
          'translate on this device.',
      'Apple Translation butuh iOS 18 atau lebih baru. Atur AI Translate di '
          'bawah untuk menerjemahkan di perangkat ini.',
    );
  }
  return localText(
    context,
    'Apple Translation needs iOS 18 or later; this device has iOS $version. '
        'Set up AI Translate below to translate here.',
    'Apple Translation butuh iOS 18 atau lebih baru; perangkat ini memakai '
        'iOS $version. Atur AI Translate di bawah untuk menerjemahkan di sini.',
  );
}

/// "16.4" from iOS's "Version 16.4 (Build 20E247)"; null elsewhere.
String? iosVersion() {
  if (kIsWeb || !Platform.isIOS) return null;
  return RegExp(
    r'(\d+(\.\d+)*)',
  ).firstMatch(Platform.operatingSystemVersion)?.group(1);
}
