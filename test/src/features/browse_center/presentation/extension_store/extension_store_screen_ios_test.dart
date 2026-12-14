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

/// Extension stores in the iOS Settings style: a group per store, its
/// buttons as rows, the same actions as before.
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

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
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

  testWidgets('a group per store, with its actions as rows', (tester) async {
    await pump(tester);
    for (final store in stores) {
      expect(
        find.byKey(ValueKey('extension-store-${store.indexUrl}')),
        findsOneWidget,
      );
    }
    expect(find.text('Store A'), findsOneWidget);
    expect(find.text('Store B'), findsOneWidget);
    final a = find.byKey(ValueKey('extension-store-${stores[0].indexUrl}'));
    final b = find.byKey(ValueKey('extension-store-${stores[1].indexUrl}'));
    // No small icon buttons in a store's group.
    expect(
      find.descendant(of: a, matching: find.byType(IconButton)),
      findsNothing,
    );
    // Website and Discord only where the store has them.
    int rows(Finder group) => find
        .descendant(of: group, matching: find.byType(SettingsActionRow))
        .evaluate()
        .length;
    expect(rows(a), 4);
    expect(rows(b), 2);
  });

  testWidgets('Remove still asks first', (tester) async {
    await pump(tester);
    final remove = find.byKey(
      ValueKey('extension-store-remove-${stores[1].indexUrl}'),
    );
    expect(tester.widget<SettingsActionRow>(remove).destructive, isTrue);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.textContaining('Store B'), findsWidgets);
    expect(find.byType(ElevatedButton), findsOneWidget);
  });
}
