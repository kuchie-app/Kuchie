import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../constants/language_list.dart';
import '../global_providers/global_providers.dart';
import 'generated/app_localizations.dart';
import 'local_text.dart';

/// The app's texts where no BuildContext is at hand.
final appTextsProvider = Provider<AppLocalizations>((ref) {
  final phone = _PhoneLanguage(ref.invalidateSelf);
  WidgetsBinding.instance.addObserver(phone);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(phone));
  final chosen = ref.watch(l10nProvider);
  return chosen == null
      ? phoneTexts(WidgetsBinding.instance.platformDispatcher.locales)
      : lookupAppLocalizations(chosen);
});

/// The texts in the phone's language, English for one Kuchie doesn't speak.
/// Also for a background isolate, which has no widgets.
AppLocalizations phoneTexts([List<Locale>? languages]) =>
    lookupAppLocalizations(
      basicLocaleListResolution(
        languages ?? PlatformDispatcher.instance.locales,
        AppLocalizations.supportedLocales,
      ),
    );

class _PhoneLanguage with WidgetsBindingObserver {
  _PhoneLanguage(this.changed);

  final VoidCallback changed;

  @override
  void didChangeLocales(List<Locale>? locales) => changed();
}

/// The name of a language in Browse, or of one of its own groups ("pinned",
/// "update").
String browseGroupName(AppLocalizations l10n, String code) => switch (code) {
  'pinned' => l10n.pinned,
  'all' => localTextIn(l10n.localeName, 'Multi', 'Multi'),
  'other' => l10n.notificationsSectionOther,
  'lastUsed' => localTextIn(l10n.localeName, 'Last used', 'Terakhir dipakai'),
  'localsourcelang' => localSourceName(l10n),
  'installed' => localTextIn(l10n.localeName, 'Installed', 'Terpasang'),
  'update' => localTextIn(
    l10n.localeName,
    'Updates pending',
    'Perlu diperbarui',
  ),
  _ => languageMap[code]?.displayName ?? code,
};

/// Whether [code] names a group of sources rather than a language.
bool isLanguageGroup(String code) =>
    const {'all', 'other', 'localsourcelang'}.contains(code);

/// A language's English name, to show with its own when they differ.
String? englishLanguageName(String code) {
  final language = languageMap[code];
  return isLanguageGroup(code) || language?.name == language?.nativeName
      ? null
      : language?.name;
}

String localSourceName(AppLocalizations l10n) =>
    localTextIn(l10n.localeName, 'Local source', 'Sumber lokal');

/// A tracker's status. Trackers name them in English; one Kuchie doesn't know
/// stays as the tracker wrote it.
String trackStatusName(AppLocalizations l10n, String name) {
  String text(String english, String indonesian) =>
      localTextIn(l10n.localeName, english, indonesian);
  return switch (name.toLowerCase()) {
    'reading' => text('Reading', 'Sedang dibaca'),
    'rereading' || 'repeating' => text('Rereading', 'Dibaca ulang'),
    'plan to read' => text('Plan to read', 'Rencana dibaca'),
    'considering' => text('Considering', 'Dipertimbangkan'),
    'on hold' || 'paused' => text('On hold', 'Ditunda'),
    'completed' => l10n.mangaStatusCompleted,
    'dropped' => text('Dropped', 'Berhenti dibaca'),
    'other' => l10n.notificationsSectionOther,
    _ => name,
  };
}
