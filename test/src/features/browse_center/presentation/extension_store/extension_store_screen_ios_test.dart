import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/browse_center/data/extension_store_repository/extension_store_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/extension_store/extension_store_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension_store/extension_store_screen.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../helpers/legacy_account_access.dart';

/// Extension stores in the iOS Settings style: the old list (a row per
/// store, small buttons under its name) in one group, the same actions.
void main() {
  final stores = [
    ExtensionStore(
      indexUrl: 'https://example.com/a/index.min.json',
      name: 'Store A',
      contactWebsite: 'https://example.com',
      contactDiscord: 'https://discord.gg/example',
    ),
    ExtensionStore(
      indexUrl: 'https://example.org/b/index.min.json',
      name: 'Store B',
      contactWebsite: '',
    ),
  ];

  Future<void> pump(WidgetTester tester, {double height = 1600}) async {
    tester.view.physicalSize = Size(800, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
          extensionStoreListProvider.overrideWith(
            (ref) async => (stores: stores, totalCount: stores.length),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExtensionStoreScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('one group, a row per store, its buttons under the name', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(SettingsGroupCard), findsOneWidget);
    expect(find.text('Store A'), findsOneWidget);
    expect(find.text('Store B'), findsOneWidget);
    final a = find.byKey(ValueKey('extension-store-${stores[0].indexUrl}'));
    final b = find.byKey(ValueKey('extension-store-${stores[1].indexUrl}'));
    // Website and Discord only where the store has them; copy and remove
    // on every store.
    int buttons(Finder row) => find
        .descendant(of: row, matching: find.byType(IconButton))
        .evaluate()
        .length;
    expect(buttons(a), 4);
    expect(buttons(b), 2);
    expect(find.byType(SettingsActionRow), findsNothing);
  });

  testWidgets('Remove still asks first', (tester) async {
    await pump(tester);
    final remove = find.byKey(
      ValueKey('extension-store-remove-${stores[1].indexUrl}'),
    );
    final error = Theme.of(tester.element(remove)).colorScheme.error;
    expect(tester.widget<IconButton>(remove).color, error);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.textContaining('Store B'), findsWidgets);
    expect(find.byType(ElevatedButton), findsOneWidget);
  });

  testWidgets('its rows go on up behind the bar', (tester) async {
    await pump(tester, height: 200);
    final row = find.text('Store A');
    expect(tester.getTopLeft(row).dy, greaterThan(kToolbarHeight));
    await tester.drag(find.byType(SettingsGroupCard), const Offset(0, -60));
    await tester.pump();
    expect(tester.getTopLeft(row).dy, lessThan(kToolbarHeight));
    expect(row.hitTestable(), findsNothing);
    expect(find.text('Extension stores').hitTestable(), findsOneWidget);
  });
}
