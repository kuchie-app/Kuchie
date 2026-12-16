import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_page_title.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool glass,
    VoidCallback? onCloud,
  }) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppleGlassScope(
          available: glass,
          child: Scaffold(
            appBar: AppBar(
              centerTitle: false,
              title: ApplePageTitle('Library', onCloud: onCloud),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the cloud opens Sync and leaves the title where it was', (
    tester,
  ) async {
    await pump(tester, glass: true);
    expect(find.byIcon(Icons.cloud_outlined), findsNothing);
    final title = tester.getRect(find.text('Library'));

    var opened = 0;
    await pump(tester, glass: true, onCloud: () => opened++);
    expect(tester.getRect(find.text('Library')), title);
    final cloud = tester.getRect(find.byIcon(Icons.cloud_outlined));
    expect(cloud.left - title.right, closeTo(8, 0.5));
    expect(cloud.center.dy, closeTo(title.center.dy, 0.5));

    await tester.tap(find.byTooltip('Sync'));
    expect(opened, 1);
  });

  testWidgets('without glass the cloud is there and opens Sync too', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, glass: false, onCloud: () => opened++);
    expect(find.text('Library'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.cloud_outlined));
    expect(opened, 1);
  });
}
