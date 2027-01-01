import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/widgets/install_extension_file.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension_store/widgets/add_store_dialog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../helpers/legacy_account_access.dart';

/// Typing a store URL on iOS turned githubusercontent into "github user
/// content" and the dialog showed a raw FormatException.
void main() {
  test('a web address needs http(s), a host and no spaces', () {
    expect(isWebAddress('https://example.com/repo/index.min.json'), isTrue);
    expect(isWebAddress('http://192.168.1.2:8080/index.json'), isTrue);
    expect(isWebAddress('https://raw.github user content.com/x'), isFalse);
    expect(isWebAddress('example.com/index.json'), isFalse);
    expect(isWebAddress('ftp://example.com/index.json'), isFalse);
    expect(isWebAddress('https://'), isFalse);
  });

  testWidgets('the URL field never autocorrects, a bad URL says why', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AddStoreDialog(existingUrls: {})),
        ),
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);

    await tester.enterText(find.byType(TextField), 'https://raw.github user');
    await tester.pump();
    final l10n = AppLocalizations.of(tester.element(find.byType(TextField)))!;
    await tester.tap(find.text(l10n.add));
    await tester.pump();
    expect(find.text(l10n.syncYomiHostInvalid), findsOneWidget);
    expect(find.textContaining('FormatException'), findsNothing);
  });

  // Local mode asked the sync server's account, and was locked without it.
  for (final local in [true, false]) {
    testWidgets(
      'stores and APK files ${local ? 'need no' : 'wait for the'} account in '
      '${local ? 'Local' : 'Server'} mode',
      (tester) async {
        late bool installs;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localLibraryActiveProvider.overrideWithValue(local),
              // Signed in once, but the server can't be reached.
              settledAccountAccessProvider.overrideWithValue(
                AccountAccess(capability: AccountCapability.unknown),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Consumer(
                builder: (context, ref, _) {
                  installs =
                      installExtensionAction(context, ref).menu
                          .singleWhere(
                            (item) => item.id == 'install-extension-file',
                          )
                          .onSelected !=
                      null;
                  return const Scaffold(body: AddStoreDialog(existingUrls: {}));
                },
              ),
            ),
          ),
        );
        await tester.enterText(
          find.byType(TextField),
          'https://example.com/index.min.json',
        );
        await tester.pump();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(TextField)),
        )!;
        final add = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(l10n.add),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        expect(add.enabled, local);
        expect(installs, local);
      },
    );
  }
}
