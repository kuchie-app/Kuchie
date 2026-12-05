import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/navigation_bar_data.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import 'package:kuchie/src/features/offline/data/offline_nav_status.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_page_title.dart';
import 'package:kuchie/src/widgets/shell/top_tabs.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a tab page shows the tabs, a page on top its own title', (
    tester,
  ) async {
    final picked = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionUpdateBadgeCountProvider.overrideWith((ref) => 0),
          downloadsPausedBadgeProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => TopTabsScope(
            tabs: TopTabs(
              tabs: NavigationBarData.navList.take(3).toList(),
              selectedIndex: 0,
              onSelected: picked.add,
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(title: const ApplePageTitle('Root', cloud: true)),
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const ApplePageTitle('On top')),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Root'), findsNothing);
    // It would move the tabs on the pages that have it.
    expect(find.byIcon(Icons.cloud_outlined), findsNothing);
    await tester.tap(find.text('Updates'));
    expect(picked, [1]);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('On top'), findsOneWidget);
    expect(find.text('Updates'), findsNothing);
  });
}
