import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/sync/controller/connect_analysis.dart';
import 'package:kuchie/src/features/sync/controller/sync_library_sizes.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/presentation/suwayomi_connect_flow.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('"All set" counts the series the server holds now', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    // An empty server when connecting, then this iPhone's 47 series sent.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          syncLibrarySizesProvider.overrideWith(
            (ref) async => (library: 47, server: 47),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ConnectProgress(
                analysis: const ConnectAnalysis(
                  serverAddress: 'http://127.0.0.1:14567',
                  localCount: 47,
                  remoteCount: 0,
                  match: SeriesMatch(links: {}, onlyLocal: [], onlyRemote: []),
                ),
                onOpen: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('47 series'), findsOneWidget);
    expect(find.text('0 series'), findsNothing);
  });
}
