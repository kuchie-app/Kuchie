// Searching the extension list and installing from it replace its rows. The
// page once stayed blank after either, until Kuchie was opened again.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/legacy.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/extension/extension_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/extension_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/fake_extension_repository.dart';
import '../../../../../helpers/legacy_account_access.dart';
import '../../../../../helpers/unreachable_server_stubs.dart';

Extension _ext({required String pkg, required String name}) => Extension(
  hasUpdate: false,
  iconUrl: '',
  isInstalled: false,
  contentWarning: Enum$ContentWarning.SAFE,
  isObsolete: false,
  lang: 'en',
  name: name,
  pkgName: pkg,
  versionCodeLong: '1',
  versionName: '1.0',
);

void main() {
  testWidgets('searching and installing keep the extension list on screen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shown = StateProvider<Map<String, List<Extension>>>(
      (ref) => {
        'en': [
          for (var i = 0; i < 300; i++) _ext(pkg: 'pkg$i', name: 'Reader $i'),
          _ext(pkg: 'dex', name: 'Dex'),
        ],
      },
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        extensionRepositoryProvider.overrideWithValue(
          FakeExtensionRepository(),
        ),
        extensionMapFilteredProvider.overrideWith(
          (ref) => AsyncData(ref.watch(shown)),
        ),
        ...unreachableServerStubs,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ExtensionScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reader 0'), findsOne);

    for (final (query, name) in [
      ('dex', 'Dex'),
      ('reader 29', 'Reader 290'),
      ('', 'Reader 3'),
    ]) {
      container.read(extensionQueryProvider.notifier).update(query);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: query);
      expect(find.text(name).hitTestable(), findsOne, reason: query);
    }

    // Installed, a row leaves its language for the group on top.
    container.read(shown.notifier).update((map) {
      final [first, ...rest] = map['en']!;
      return {
        'installed': [first],
        'en': rest,
      };
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Reader 0').hitTestable(), findsOne);
    expect(find.text('Reader 1').hitTestable(), findsOne);
  });
}
