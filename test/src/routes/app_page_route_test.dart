import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/security/security_settings_screen.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/navigation.dart';
import 'package:material_ui/material_ui.dart';

/// Pages opened without go_router ran under the camera of a closed iPhone Duo.
void main() {
  Future<void> open(WidgetTester tester, FakeViewPadding safe) async {
    tester.view
      ..physicalSize = const Size(466, 678)
      ..devicePixelRatio = 1
      ..padding = safe
      ..viewPadding = safe;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SizedBox(),
      ),
    );
    navigator.currentState!.push(
      AppPageRoute<void>(
        builder: (_) => const SettingsListPage(
          title: 'Page',
          children: [
            SettingsGroupCard(
              children: [ListTile(title: Text('Row'), trailing: Text('On'))],
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a page stays clear of the side a phone keeps', (tester) async {
    await open(tester, const FakeViewPadding(right: 84, bottom: 34));
    final card = tester.getRect(find.byType(SettingsGroupCard));
    expect(card.right, 466 - 84);
    expect(card.left, 0);
    // Once, not once more in every row.
    expect(tester.getRect(find.text('On')).right, greaterThan(466 - 84 - 50));
  });

  testWidgets('other phones keep the full width', (tester) async {
    await open(tester, const FakeViewPadding(top: 59, bottom: 34));
    expect(tester.getRect(find.byType(SettingsGroupCard)).width, 466);
  });
}
