// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/widget_strings.dart';

void main() {
  final l10n = Directory('lib/src/l10n');

  test('the widget gallery texts match the app translations', () {
    final shipped = jsonDecode(File(widgetCatalogPath).readAsStringSync());
    expect(
      shipped,
      jsonDecode(widgetStringCatalog(l10n)),
      reason: 'Run: dart run tool/widget_strings.dart',
    );
  });

  test('every app language has the widget\'s own texts', () {
    final arbCount = l10n
        .listSync()
        .where((file) => file.path.endsWith('.arb'))
        .length;
    final strings =
        (jsonDecode(File(widgetCatalogPath).readAsStringSync())
                as Map<String, dynamic>)['strings']
            as Map<String, dynamic>;
    for (final key in [
      'readingWidgetName',
      'readingWidgetDescription',
      'readingWidgetEmpty',
    ]) {
      final localizations =
          (strings[key] as Map<String, dynamic>)['localizations']
              as Map<String, dynamic>;
      expect(localizations, hasLength(arbCount), reason: key);
    }
  });

  test('ARB locales map to iOS language codes', () {
    expect(appleLanguage('en'), 'en');
    expect(appleLanguage('pt_BR'), 'pt-BR');
    expect(appleLanguage('zh'), 'zh-Hans');
    expect(appleLanguage('zh_Hant'), 'zh-Hant');
  });
}
