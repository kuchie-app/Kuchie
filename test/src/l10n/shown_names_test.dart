import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/language_list.dart';
import 'package:kuchie/src/features/library/domain/library_group.dart';
import 'package:kuchie/src/features/library/domain/track_status.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_grouping.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/l10n/shown_names.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final english = lookupAppLocalizations(const Locale('en'));
  final indonesian = lookupAppLocalizations(const Locale('id'));

  test("Browse's own groups are in the app's language", () {
    expect(
      [
        for (final code in [
          'pinned',
          'lastUsed',
          'all',
          'installed',
          'update',
          'other',
          'localsourcelang',
        ])
          browseGroupName(indonesian, code),
      ],
      [
        'Disematkan',
        'Terakhir dipakai',
        'Multi',
        'Terpasang',
        'Perlu diperbarui',
        'Lainnya',
        'Sumber lokal',
      ],
    );
    // A language keeps its own name.
    expect(browseGroupName(indonesian, 'ja'), languageMap['ja']!.displayName);
    expect(browseGroupName(indonesian, 'xx'), 'xx');
  });

  test('only a language has an English name beside its own', () {
    expect(englishLanguageName('ja'), 'Japanese');
    for (final code in ['en', 'all', 'other', 'localsourcelang', 'xx']) {
      expect(englishLanguageName(code), isNull, reason: code);
    }
  });

  test('every status of every tracker is translated', () {
    final names = {
      for (final status in TrackStatus.values) status.label,
      for (final file in Directory(
        'lib/src/features/tracking/data/local/trackers',
      ).listSync().whereType<File>())
        for (final match in RegExp(
          r"\('([A-Z][a-z ]+)', \w+Status\.",
        ).allMatches(file.readAsStringSync()))
          match.group(1)!,
    };
    expect(names, containsAll(['Reading', 'On hold', 'Rereading']));
    for (final name in names) {
      expect(trackStatusName(english, name), isNotEmpty);
      expect(trackStatusName(indonesian, name), isNot(name), reason: name);
    }
    expect(trackStatusName(indonesian, 'Wish list'), 'Wish list');
  });

  test('Library groups are named in the app\'s language', () {
    MangaProxy manga(int id, {String status = 'ONGOING', String lang = 'en'}) =>
        (
          id: id,
          sourceId: '$id',
          sourceName: 'Source $id',
          sourceLang: lang,
          status: status,
          categoryIds: const [],
          trackStatuses: const [],
          tags: const [],
        );
    List<String> names(int type, List<MangaProxy> all) => [
      for (final tab in groupLibrary(all, type, const [], texts: indonesian))
        tab.name,
    ];
    expect(
      names(LibraryGroup.byStatus, [manga(1), manga(2, status: 'COMPLETED')]),
      [indonesian.mangaStatusOngoing, indonesian.mangaStatusCompleted],
    );
    expect(names(LibraryGroup.byTag, [manga(1)]), ['Tanpa tag']);
    expect(names(LibraryGroup.byTrackStatus, [manga(1)]), ['Lainnya']);
    expect(
      names(LibraryGroup.byLanguage, [manga(1, lang: 'localsourcelang')]),
      ['Sumber lokal'],
    );
  });

  test("the app's texts follow the chosen language", () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(appTextsProvider, (_, _) {});
    expect(container.read(appTextsProvider).localeName, 'en');
    container.read(l10nProvider.notifier).update(const Locale('id'));
    expect(container.read(appTextsProvider).localeName, 'id');
  });

  test('a phone in a language Kuchie does not speak gets English', () {
    // Looking its own language up threw, and with it the background check.
    expect(phoneTexts(const [Locale('sw')]).localeName, 'en');
    expect(phoneTexts(const []).localeName, 'en');
    expect(
      phoneTexts(const [Locale('sw'), Locale('id', 'ID')]).localeName,
      'id',
    );
    expect(phoneTexts(const [Locale('pt', 'BR')]).localeName, 'pt_BR');
  });
}
