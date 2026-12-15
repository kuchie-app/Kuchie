// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:ui';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../global_providers/global_providers.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import 'ai_translate.dart';
import 'google_cloud_translate.dart';
import 'page_translation_service.dart';
import 'page_translation_text.dart';

part 'page_translation_settings.g.dart';

/// Settings › Reader › Translation: translate pages written in another
/// language.
@riverpod
class PageTranslationEnabled extends _$PageTranslationEnabled
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.pageTranslation);
}

/// The chosen target language; null follows the app language.
@riverpod
class PageTranslationTargetChoice extends _$PageTranslationTargetChoice
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.pageTranslationTarget);
}

/// The language pages are written in; null detects it on every page.
@riverpod
class PageTranslationSourceChoice extends _$PageTranslationSourceChoice
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.pageTranslationSource);
}

/// The chosen source language, or null to detect it.
@riverpod
String? pageTranslationSource(Ref ref) {
  final chosen = ref.watch(pageTranslationSourceChoiceProvider);
  return chosen != null && translationTargets.containsKey(chosen)
      ? chosen
      : null;
}

/// The language pages are translated to.
@riverpod
String pageTranslationTarget(Ref ref) {
  final chosen = ref.watch(pageTranslationTargetChoiceProvider);
  if (chosen != null && translationTargets.containsKey(chosen)) return chosen;
  final locale = ref.watch(l10nProvider) ?? PlatformDispatcher.instance.locale;
  return defaultTranslationTarget(locale);
}

/// Pages can be translated here: by Apple Translation (iOS 18), or by AI
/// Translate once it is set up and chosen, which needs only the reading of
/// the text (iOS 16). Null until the device has been asked.
@riverpod
bool? pageTranslationPossible(Ref ref) {
  final capabilities = ref.watch(pageTranslationCapabilitiesProvider).value;
  if (capabilities == null) return null;
  // A chosen translator whose key is still coming from the keychain: pages
  // wait for it, or they would go to Apple Translation meanwhile.
  if (ref.watch(pageTranslationKeyLoadingProvider)) return null;
  if (capabilities.available) return true;
  // Google Cloud reads and translates the page itself.
  if (ref.watch(pageTranslationGoogleProvider) != null) return true;
  return capabilities.ocr != 'none' &&
      ref.watch(pageTranslationAiProvider) != null;
}

/// Translation is on and the device can do it.
@riverpod
bool pageTranslationActive(Ref ref) {
  final enabled = ref.watch(pageTranslationEnabledProvider) ?? false;
  if (!enabled) return false;
  return ref.watch(pageTranslationPossibleProvider) ?? false;
}

/// "Show original" in the reader's translation sheet: hides the
/// translations of every page for this reading session without turning the
/// setting off.
@riverpod
class PageTranslationShowOriginal extends _$PageTranslationShowOriginal {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

/// Pages whose original the person asked to see from the page's long-press
/// menu, by the page's address. Only those pages; for this reading session.
@riverpod
class PageTranslationOriginalPages extends _$PageTranslationOriginalPages {
  @override
  Set<String> build() => const {};

  void toggle(Iterable<String> pages) {
    final next = {...state};
    final showing = pages.every(next.contains);
    for (final page in pages) {
      showing ? next.remove(page) : next.add(page);
    }
    state = next;
  }
}
