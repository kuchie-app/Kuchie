import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/misc/readable_error.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<String> shown(WidgetTester tester, Object error, String locale) async {
    late String text;
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            text = readableError(context, error);
            return const SizedBox();
          },
        ),
      ),
    );
    return text;
  }

  testWidgets('a state a reader can act on is in the reader\'s language', (
    tester,
  ) async {
    final error = StateError('Extension is missing or disabled.');
    expect(await shown(tester, error, 'en'), error.message);
    expect(
      await shown(tester, error, 'id'),
      'Ekstensi tidak ada atau dinonaktifkan.',
    );
    expect(
      await shown(tester, error, 'de'),
      'Die Erweiterung fehlt oder ist deaktiviert.',
    );
  });

  testWidgets('what is written for the code never shows', (tester) async {
    for (final message in ['No element', 'Missing account settings', '']) {
      expect(
        await shown(tester, StateError(message), 'en'),
        'Could not complete the action. Try again.',
      );
    }
  });

  testWidgets('every state of the Local extensions has its own text', (
    tester,
  ) async {
    final messages = RegExp(r"StateError\(\s*'([^'$]+)',?\s*\)")
        .allMatches(
          File(
            'lib/src/features/local_collection/data/local_sources.dart',
          ).readAsStringSync(),
        )
        .map((match) => match.group(1)!)
        .toSet();
    expect(messages.length, greaterThan(10));
    for (final message in messages) {
      expect(
        await shown(tester, StateError(message), 'en'),
        isNot('Could not complete the action. Try again.'),
        reason: message,
      );
    }
  });
}
