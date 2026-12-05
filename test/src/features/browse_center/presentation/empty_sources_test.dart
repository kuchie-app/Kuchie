import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/extension/extension_model.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/extension_screen.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/source_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/fake_extension_repository.dart';

/// A new install has no extensions, so its Sources page offered only a
/// Refresh that could never find anything.
void main() {
  testWidgets('no sources leads to Extensions', (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: SourceScreen()),
        ),
        GoRoute(
          path: const BrowseExtensionRoute().location,
          builder: (_, _) => const Text('Extensions page'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          sourceListProvider.overrideWith((ref) async => <SourceDto>[]),
          sourceMapFilteredAndQueriedProvider.overrideWithValue(
            const AsyncData(<String, List<SourceDto>>{}),
          ),
          pinnedSourcesProvider.overrideWithValue(const <SourceDto>[]),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No sources found'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    await tester.tap(find.text('Extensions'));
    await tester.pumpAndSettle();
    expect(find.text('Extensions page'), findsOneWidget);
  });

  testWidgets('no extensions leads to the extension stores', (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: ExtensionScreen()),
        ),
        GoRoute(
          path: const ExtensionStoreRoute().location,
          builder: (_, _) => const Text('Stores page'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          extensionRepositoryProvider.overrideWithValue(
            FakeExtensionRepository(),
          ),
          extensionMapFilteredAndQueriedProvider.overrideWithValue(
            const AsyncData(<String, List<Extension>>{}),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No extensions found'), findsOneWidget);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ExtensionScreen)),
    )!;
    await tester.tap(find.text(l10n.extensionStores));
    await tester.pumpAndSettle();
    expect(find.text('Stores page'), findsOneWidget);
  });
}
