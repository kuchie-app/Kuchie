import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/graphql/__generated__/account.graphql.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/browse_center/domain/extension/extension_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/widgets/extension_card.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/widgets/extension_list_tile.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final extension = Extension(
    pkgName: 'org.example.reader',
    name: 'Example',
    lang: 'en',
    versionName: '1.4.2',
    versionCodeLong: '2',
    contentWarning: Enum$ContentWarning.SAFE,
    hasUpdate: false,
    iconUrl: '',
    isInstalled: true,
    isObsolete: false,
  );
  final no = find.textContaining('does not have permission');

  for (final (name, row) in [
    ('list', ExtensionListTile(extension: extension)),
    ('grid', ExtensionCard(extension: extension)),
  ]) {
    testWidgets('a $name row says no only once the server did', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      Future<void> mount(AccountAccess access) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(preferences),
              modeAccessProvider.overrideWithValue(access),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: SizedBox(height: 120, child: row)),
            ),
          ),
        );
        await tester.pump();
      }

      await mount(AccountAccess(capability: AccountCapability.unknown));
      expect(no, findsNothing);
      expect(find.textContaining('1.4.2'), findsOneWidget);
      await mount(AccountAccess(capability: AccountCapability.unsupported));
      expect(no, findsNothing);
      await mount(
        AccountAccess(
          capability: AccountCapability.supported,
          user: Fragment$AccountDto(
            id: 2,
            username: 'reader',
            roles: const [Enum$UserRole.USER],
            permissions: const [],
          ),
        ),
      );
      expect(no, findsOneWidget);
    });
  }
}
