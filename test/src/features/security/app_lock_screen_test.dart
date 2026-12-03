import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/security/app_security.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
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
}
