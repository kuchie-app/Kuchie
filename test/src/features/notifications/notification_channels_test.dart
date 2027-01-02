import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/notifications/data/local_notification_service.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';

void main() {
  test(
    'every kind of notification has a name of its own in every language',
    () {
      const ids = [
        LocalNotificationService.newChaptersChannelId,
        LocalNotificationService.downloadsChannelId,
        LocalNotificationService.libraryErrorChannelId,
        LocalNotificationService.downloadErrorChannelId,
        LocalNotificationService.backupChannelId,
        LocalNotificationService.appUpdateChannelId,
        LocalNotificationService.extensionUpdateChannelId,
        LocalNotificationService.incognitoChannelId,
      ];
      for (final locale in AppLocalizations.supportedLocales) {
        final texts = lookupAppLocalizations(locale);
        final names = {
          for (final id in ids)
            LocalNotificationService.channelNameOf(id, texts),
          // The running download, listed by DownloadsBridge.kt.
          texts.downloads,
        };
        expect(names, hasLength(ids.length + 1), reason: '$locale: $names');
      }
      expect(
        LocalNotificationService.channelNameOf(
          LocalNotificationService.newChaptersChannelId,
          lookupAppLocalizations(const Locale('id')),
        ),
        'Bab baru',
      );
    },
  );
}
