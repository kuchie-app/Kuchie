import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_providers.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/presentation/local_mode_screens.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/downloads_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Local extends Notifier<bool> {
  @override
  bool build() => true;

  void show({required bool local}) => state = local;
}

final _local = NotifierProvider<_Local, bool>(_Local.new);

void main() {
  test('Downloads opened from More is a page under More, not the tab', () {
    expect(const MoreDownloadsRoute().location, '/more/downloads');
    expect(const DownloadsRoute().location, '/downloads');
    // Not a sync server tool: Local mode opens it too.
    expect(isSyncServerToolLocation('/more/downloads'), isFalse);
  });

  testWidgets('it stays open through a switch, and follows it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        graphQlClientProvider.overrideWithValue(
          GraphQLClient(
            link: Link.function((_, [_]) => const Stream.empty()),
            cache: GraphQLCache(),
          ),
        ),
        localLibraryActiveProvider.overrideWith((ref) => ref.watch(_local)),
        localCollectionServicesProvider.overrideWith(
          (ref) => Completer<LocalCollectionServices>().future,
        ),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const DownloadsRoute().build(context, state),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LocalDownloadsScreen), findsOneWidget);

    container.read(_local.notifier).show(local: false);
    await tester.pump();
    expect(find.byType(LocalDownloadsScreen), findsNothing);
    expect(find.byType(DownloadsScreen), findsOneWidget);

    container.read(_local.notifier).show(local: true);
    await tester.pump();
    expect(find.byType(LocalDownloadsScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
