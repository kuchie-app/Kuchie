// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_platform.dart';
import 'package:kuchie/src/features/offline/data/server_reachability.dart';
import 'package:kuchie/src/features/offline/presentation/server_unreachable_banner.dart';
import 'package:kuchie/src/features/sync/controller/server_mode.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows a banner only while the server is unreachable', (
    tester,
  ) async {
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: ServerUnreachableBanner()),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Reachable by default → nothing shown.
    expect(find.byType(MaterialBanner), findsNothing);

    container.read(serverUnreachableProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(find.byType(MaterialBanner), findsOneWidget);
    expect(find.text("Can't reach your server"), findsOneWidget);
    expect(find.text('Connection settings'), findsOneWidget);

    // Recovering hides it again.
    container.read(serverUnreachableProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(find.byType(MaterialBanner), findsNothing);
  });

  testWidgets('a connected server is asked once more before it says so', (
    tester,
  ) async {
    final watcher = _Watcher();
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localCopyStandsByProvider.overrideWithValue(true),
          serverAwayWatcherProvider.overrideWithValue(watcher),
        ],
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: ServerUnreachableBanner()),
            );
          },
        ),
      ),
    );
    container.read(serverUnreachableProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(find.byType(MaterialBanner), findsNothing);
    expect(watcher.asked, 1);
    watcher.answer.complete(false);
    await tester.pumpAndSettle();
    expect(find.byType(MaterialBanner), findsOneWidget);
    expect(watcher.asked, 1);
  });
}

class _Watcher extends Fake implements ServerAwayWatcher {
  final answer = Completer<bool>();
  int asked = 0;

  @override
  Future<bool> check() {
    asked++;
    return answer.future;
  }
}
