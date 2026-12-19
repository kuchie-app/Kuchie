// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// The widget gallery is read before Kuchie has written anything for the
// widget, so its name and description ship inside the widget extension, in
// every app language. Run after changing them in the ARB files:
//
//   dart run tool/widget_strings.dart

import 'dart:convert';
import 'dart:io';

const widgetCatalogPath = 'ios/DownloadLiveActivity/Widget.xcstrings';
const _keys = [
  'readingWidgetName',
  'readingWidgetDescription',
  'readingWidgetEmpty',
];

/// The iOS language code of an ARB locale (`app_pt_BR.arb` is pt-BR).
String appleLanguage(String arbLocale) => switch (arbLocale) {
  'zh' => 'zh-Hans',
  'zh_Hant' => 'zh-Hant',
  _ => arbLocale.replaceAll('_', '-'),
};

/// The string catalog for the ARB files in [l10n].
String widgetStringCatalog(Directory l10n) {
  final arbs = {
    for (final file in l10n.listSync().whereType<File>())
      if (RegExp(r'app_(\w+)\.arb$').firstMatch(file.path) case final match?)
        appleLanguage(match[1]!):
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
  };
  final languages = arbs.keys.toList()..sort();
  return '${const JsonEncoder.withIndent('  ').convert({
    'sourceLanguage': 'en',
    'strings': {
      for (final key in _keys) key: {
          'extractionState': 'manual',
          'localizations': {
            for (final language in languages)
              if (arbs[language]![key] case final String value) language: {
                  'stringUnit': {'state': 'translated', 'value': value},
                },
          },
        },
    },
    'version': '1.0',
  })}\n';
}

void main() => File(
  widgetCatalogPath,
).writeAsStringSync(widgetStringCatalog(Directory('lib/src/l10n')));
