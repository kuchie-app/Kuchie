import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';

/// More lists Sync and Tracking one under the other; Indonesian, Japanese and
/// Korean had the same word for both.
void main() {
  test('Sync and Tracking have a name of their own in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final texts = lookupAppLocalizations(locale);
      expect(texts.tracking, isNot(texts.sync), reason: '$locale');
      expect(texts.trackers, isNot(texts.sync), reason: '$locale');
    }
  });
}
