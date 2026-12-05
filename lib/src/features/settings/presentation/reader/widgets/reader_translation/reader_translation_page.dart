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
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../local_collection/presentation/local_ui.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_service.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_settings.dart';
import '../../../../../manga_book/presentation/reader/translation/page_translation_text.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';

/// Settings › Reader › Translation.
class ReaderTranslationPage extends ConsumerWidget {
  const ReaderTranslationPage({super.key});

  /// Marks "follow the app language" in the list.
  static const _followApp = '';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capabilities = ref.watch(pageTranslationCapabilitiesProvider).value;
    final available = capabilities?.available ?? false;
    final enabled = ref.watch(pageTranslationEnabledProvider) ?? false;
    final choice = ref.watch(pageTranslationTargetChoiceProvider);
    final target = ref.watch(pageTranslationTargetProvider);
    void changed() => ref.read(pageTranslationServiceProvider).resetFailures();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (capabilities != null && !available)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 16, 16),
            child: Text(
              translationUnavailableText(context),
              style: TextStyle(color: context.theme.colorScheme.error),
            ),
          ),
        SettingsGroupCard(
          children: [
            CompactSwitchListTile(
              controlAffinity: ListTileControlAffinity.trailing,
              title: Text(
                localText(context, 'Translate pages', 'Terjemahkan halaman'),
              ),
              subtitle: Text(
                localText(
                  context,
                  'Text on manga, manhwa and manhua pages in another language '
                      'is shown in yours, over the original.',
                  'Teks di halaman manga, manhwa dan manhua berbahasa lain '
                      'ditampilkan dalam bahasamu, di atas teks aslinya.',
                ),
              ),
              value: enabled && available,
              onChanged: available
                  ? (value) {
                      ref
                          .read(pageTranslationEnabledProvider.notifier)
                          .update(value);
                      changed();
                    }
                  : null,
            ),
          ],
        ),
        SettingsGroupHeading(
          label: localText(context, 'Translate to', 'Terjemahkan ke'),
        ),
        SettingsGroupCard(
          children: [
            RadioGroup<String>(
              groupValue:
                  choice != null && translationTargets.containsKey(choice)
                  ? choice
                  : _followApp,
              onChanged: (value) {
                ref
                    .read(pageTranslationTargetChoiceProvider.notifier)
                    .update(
                      value == null || value == _followApp ? null : value,
                    );
                changed();
              },
              child: Column(
                children: [
                  RadioListTile<String>(
                    value: _followApp,
                    title: Text(
                      localText(context, 'App language', 'Bahasa aplikasi'),
                    ),
                    subtitle: choice == null
                        ? Text(translationTargets[target] ?? target)
                        : null,
                  ),
                  for (final MapEntry(:key, :value)
                      in translationTargets.entries)
                    RadioListTile<String>(value: key, title: Text(value)),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 16, 0),
          child: Text(
            localText(
              context,
              'Pages are read and translated on this device with Apple '
                  'Translation; nothing is sent anywhere. The first time a '
                  'language is needed, iOS asks to download it. Pages already '
                  'in your language are left as they are.',
              'Halaman dibaca dan diterjemahkan di perangkat ini dengan Apple '
                  'Translation; tidak ada yang dikirim ke mana pun. Saat sebuah '
                  'bahasa pertama kali dibutuhkan, iOS meminta izin '
                  'mengunduhnya. Halaman yang sudah berbahasamu dibiarkan apa '
                  'adanya.',
            ),
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: context.theme.colorScheme.onSurfaceVariant,
            ),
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
      'Translating pages needs iOS 18 or later on iPhone or iPad.',
      'Menerjemahkan halaman butuh iOS 18 atau lebih baru di iPhone atau iPad.',
    );
  }
  return localText(
    context,
    'Translating pages needs iOS 18 or later. This device has iOS $version.',
    'Menerjemahkan halaman butuh iOS 18 atau lebih baru. Perangkat ini memakai '
        'iOS $version.',
  );
}

/// "16.4" from iOS's "Version 16.4 (Build 20E247)"; null elsewhere.
String? iosVersion() {
  if (kIsWeb || !Platform.isIOS) return null;
  return RegExp(
    r'(\d+(\.\d+)*)',
  ).firstMatch(Platform.operatingSystemVersion)?.group(1);
}
