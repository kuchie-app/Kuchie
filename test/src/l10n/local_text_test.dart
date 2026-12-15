import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/sync/presentation/sync_faq.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/l10n/local_text.dart';

void main() {
  final table = localTextTableForTest;
  final placeholder = RegExp(r'\{\{.*?\}\}');

  test('every language of the app has the local text', () {
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.languageCode case 'en' || 'id') continue;
      final english = table.sources[table.sources.indexOf('Translation')];
      expect(
        translateLocalText(locale, english, ''),
        isNot(english),
        reason: '$locale',
      );
    }
  });

  test('each translation keeps the values of its English text', () {
    for (final MapEntry(key: language, value: texts)
        in table.translations.entries) {
      expect(texts, hasLength(table.sources.length), reason: language);
      for (var i = 0; i < texts.length; i++) {
        final want = placeholder.allMatches(table.sources[i]).map((m) => m[0]);
        final got = placeholder.allMatches(texts[i]).map((m) => m[0]);
        expect(
          got.toList()..sort(),
          want.toList()..sort(),
          reason: '$language: ${table.sources[i]}',
        );
      }
    }
  });

  test('text without values is found as it is', () {
    expect(translateLocalText(const Locale('ja'), 'Translation', ''), '翻訳');
  });

  test('text with values is found by its shape, values kept', () {
    final index = table.sources.indexOf(
      'Checking {{progress.\$1}} of {{progress.\$2}} titles',
    );
    expect(index, isNonNegative);
    final japanese = table.translations['ja']![index];
    final indonesian = table.indonesian[index]
        .replaceAll(r'{{progress.$1}}', '3')
        .replaceAll(r'{{progress.$2}}', '10');
    final want = japanese
        .replaceAll(r'{{progress.$1}}', '3')
        .replaceAll(r'{{progress.$2}}', '10');
    expect(
      translateLocalText(
        const Locale('ja'),
        'Checking 3 of 10 titles',
        indonesian,
      ),
      want,
    );
    // Again, from what it found before.
    expect(
      translateLocalText(
        const Locale('ja'),
        'Checking 3 of 10 titles',
        indonesian,
      ),
      want,
    );
  });

  test('every text with values is found in every language', () {
    for (var i = 0; i < table.sources.length; i++) {
      final source = table.sources[i];
      if (!source.contains('{{')) continue;
      final values = <String, String>{};
      String fill(String text) => text.replaceAllMapped(
        placeholder,
        (m) => values.putIfAbsent(m[0]!, () => '<${values.length}>'),
      );
      final english = fill(source);
      final indonesian = fill(table.indonesian[i]);
      for (final MapEntry(key: language, value: texts)
          in table.translations.entries) {
        final parts = language.split('_');
        final locale = parts.length == 1
            ? Locale(parts.first)
            : parts.last.length == 4
            ? Locale.fromSubtags(
                languageCode: parts.first,
                scriptCode: parts.last,
              )
            : Locale(parts.first, parts.last);
        expect(
          translateLocalText(locale, english, indonesian),
          fill(texts[i]),
          reason: '$language: $source',
        );
      }
    }
  });

  test('the Sync questions are translated in every language', () {
    for (final language in table.translations.keys) {
      for (final (question, answer) in syncFaq) {
        for (final copy in [question, answer]) {
          final text = localTextIn(language, copy.en, copy.id);
          expect(text, isNot(copy.en), reason: '$language: ${copy.en}');
          if (copy.en.contains('iPhone')) {
            expect(text, contains('iPhone'), reason: '$language: ${copy.en}');
          }
        }
      }
    }
  });

  test('script and region pick their own table', () {
    final index = table.sources.indexOf('Translation');
    expect(
      translateLocalText(
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        'Translation',
        '',
      ),
      table.translations['zh_Hant']![index],
    );
    expect(
      translateLocalText(const Locale('pt', 'BR'), 'Translation', ''),
      table.translations['pt_BR']![index],
    );
  });

  test('text it does not know stays English', () {
    expect(
      translateLocalText(
        const Locale('ja'),
        'Not a text of the app',
        'Bukan teks aplikasi',
      ),
      'Not a text of the app',
    );
    expect(
      translateLocalText(const Locale('xx'), 'Translation', ''),
      'Translation',
    );
  });
}
