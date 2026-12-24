import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/security/app_security.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the lock screen says to tap, without a button', (tester) async {
    SharedPreferences.setMockInitialValues({'security.appLock': true});
    addTearDown(() => AppSecurityPreferences.instance.appLock.value = false);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppSecurityGate(child: Text('Library')),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Kuchie is locked'), findsOneWidget);
    expect(find.text('Tap to unlock Kuchie'), findsOneWidget);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
    expect(find.text('Library'), findsNothing);
  });

  // Before Android 11 the PIN is a screen of its own: Kuchie pauses for it,
  // and with this on it asked again each time, so the PIN never opened it.
  testWidgets('only iPhone goes on asking after a pause', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/local_auth');
    final messenger = tester.binding.defaultBinaryMessenger;
    final sticky = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      sticky.add((call.arguments as Map)['stickyAuth']);
      return true;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugAndroidOverride = null;
    });

    for (final android in [true, false]) {
      debugAndroidOverride = android;
      expect(
        await AppSecurityPreferences.instance.verify('Open'),
        AppAuthResult.success,
      );
    }

    expect(sticky, [false, true]);
  });
}
