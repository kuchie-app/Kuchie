// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/data/source_repository/source_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/source/source_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_actions.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/fake_extension_repository.dart';
import '../../../../../helpers/legacy_account_access.dart';

class _CountingSourceRepository extends SourceRepository {
  _CountingSourceRepository()
    : super(dummyGraphQLClient(), permissions: legacyAccountPermissions);

  int listCalls = 0;

  @override
  Future<List<SourceDto>?> getSourceList() async {
    listCalls++;
    return <SourceDto>[];
  }
}

void main() {
  late FakeExtensionRepository extensions;
  late _CountingSourceRepository sources;
  late ProviderContainer container;

  setUp(() async {
    extensions = FakeExtensionRepository();
    sources = _CountingSourceRepository();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    container = ProviderContainer(
      overrides: [
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        authCredentialsStoreProvider.overrideWith(ActionTestCredentials.new),
        extensionRepositoryProvider.overrideWithValue(extensions),
        sourceRepositoryProvider.overrideWithValue(sources),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    // Browse keeps the Sources tab alive behind the Extensions tab, so the
    // source list holds a listener for the whole session. That's what made the
    // stale list survive every tab switch (#344).
    container.listen(sourceListProvider, (previous, next) {});
    container.listen(sourceLanguageFilterProvider, (previous, next) {});
  });

  tearDown(() => container.dispose());

  Future<int> sourceFetchesAfter(Future<void> Function() action) async {
    await container.read(sourceListProvider.future);
    final before = sources.listCalls;
    await action();
    await container.read(sourceListProvider.future);
    return sources.listCalls - before;
  }

  test(
    'update-all updates one extension at a time and keeps going after a failure',
    () async {
      final repository = _GatedExtensionRepository()..failing.add('b');
      repository.autoOpen = true;
      await expectLater(
        repository.updateAllExtensions(const ['a', 'b', 'c']),
        throwsA('b failed'),
      );
      expect(repository.calls, ['update a', 'update b', 'update c']);
    },
  );

  test(
    'update-all shows which extension is updating and which wait, to the end',
    () async {
      final repository = _GatedExtensionRepository();
      final progress = ProviderContainer(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
          authCredentialsStoreProvider.overrideWith(ActionTestCredentials.new),
          extensionRepositoryProvider.overrideWithValue(repository),
          sourceRepositoryProvider.overrideWithValue(sources),
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
        ],
      );
      addTearDown(progress.dispose);
      final states = <ExtensionBulkUpdate>[];
      progress.listen(
        extensionBulkUpdateProgressProvider,
        (_, next) => states.add(next),
      );
      await progress.read(authCredentialsStoreProvider.future);

      final run = progress.read(extensionActionsProvider).updateAll(const [
        'a',
        'b',
      ]);
      await pumpEventQueue();
      var bulk = progress.read(extensionBulkUpdateProgressProvider);
      expect(bulk.current, 'a');
      expect(bulk.waiting, ['b']);
      expect((bulk.position, bulk.total), (1, 2));

      // A second Update all while one runs does nothing.
      await progress.read(extensionActionsProvider).updateAll(const ['c']);
      expect(repository.calls, ['update a']);

      repository.open('a');
      await pumpEventQueue();
      bulk = progress.read(extensionBulkUpdateProgressProvider);
      expect(bulk.current, 'b');
      expect(bulk.waiting, isEmpty);
      expect(bulk.done, {'a'});
      expect((bulk.position, bulk.total), (2, 2));

      repository.open('b');
      await run;
      expect(repository.calls, ['update a', 'update b']);
      expect(progress.read(extensionBulkUpdateProgressProvider).running, false);
      expect(
        states.where((state) => state.done.length == 2),
        isNotEmpty,
        reason: 'both rows say Updated before the list reloads',
      );
    },
  );

  test(
    'a refresh the person asks for makes the stores be asked again',
    () async {
      final repository = _GatedExtensionRepository();
      final refreshing = ProviderContainer(
        overrides: [
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
          authCredentialsStoreProvider.overrideWith(ActionTestCredentials.new),
          extensionRepositoryProvider.overrideWithValue(repository),
          sourceRepositoryProvider.overrideWithValue(sources),
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
        ],
      );
      addTearDown(refreshing.dispose);
      await refreshing.read(authCredentialsStoreProvider.future);
      final actions = refreshing.read(extensionActionsProvider);

      // Opening the tab may use recent store listings.
      await actions.refreshList();
      expect(repository.storeRefreshesForgotten, 0);

      // The refresh button and pulling down ask the stores now.
      await actions.refreshList(force: true);
      expect(repository.storeRefreshesForgotten, 1);
    },
  );

  test('reinstalling removes the extension before putting it back', () async {
    final actions = container.read(extensionActionsProvider);
    final refetches = await sourceFetchesAfter(
      () => actions.reinstall('com.example.ext'),
    );

    expect(extensions.calls, <String>[
      'uninstall com.example.ext',
      'install com.example.ext',
    ]);
    expect(
      refetches,
      1,
      reason: 'the rebuilt extension re-registers its sources server-side',
    );
  });
}

/// Holds each update until the test opens it, so the progress in between can
/// be checked.
class _GatedExtensionRepository extends FakeExtensionRepository {
  final Map<String, Completer<void>> _gates = {};
  final Set<String> failing = {};
  bool autoOpen = false;
  int storeRefreshesForgotten = 0;

  @override
  void forgetStoreRefresh() => storeRefreshesForgotten++;

  void open(String pkgName) => _gates[pkgName]!.complete();

  @override
  Future<void> updateExtension(String pkgName) async {
    calls.add('update $pkgName');
    if (!autoOpen) await (_gates[pkgName] = Completer<void>()).future;
    if (failing.contains(pkgName)) throw '$pkgName failed';
  }
}

class ActionTestCredentials extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}
