// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/offline/data/offline_database.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/offline/data/offline_server_identity_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/fake_page_store.dart';
import '../../../../helpers/offline_test_db.dart';

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async => const AuthCredentialsState();
}

void main() {
  late OfflineDatabase db;
  late FakePageStore pages;

  setUp(() {
    db = testOfflineDatabase();
    pages = FakePageStore();
  });
  tearDown(() => db.close());

  Future<OfflineServerMismatch?> mismatch() async {
    // Downloads of the server used before, and another one connected now.
    SharedPreferences.setMockInitialValues({
      DBKeys.offlineCatalogServerId.name: 'old-server',
    });
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        offlineEnabledProvider.overrideWith((ref) => true),
        serverInstanceIdProvider.overrideWith((ref) async => 'new-server'),
        authCredentialsStoreProvider.overrideWith(_Session.new),
        offlineDatabaseProvider.overrideWithValue(db),
        offlinePageStoreProvider.overrideWithValue(pages),
      ],
    );
    addTearDown(container.dispose);
    return container.read(offlineServerMismatchProvider.future);
  }

  Future<void> chapter({
    OfflineDeviceState state = OfflineDeviceState.none,
    bool progressDirty = false,
  }) async {
    await db.upsertMangaMetadata(
      id: 1,
      title: 'Seen on the old server',
      updatedAt: DateTime(2026),
    );
    await db
        .into(db.offlineChapters)
        .insert(
          OfflineChaptersCompanion.insert(
            id: const Value(10),
            mangaId: 1,
            name: 'Chapter 1',
            chapterIndex: 1,
            updatedAt: DateTime(2026),
            deviceState: Value(state),
            progressDirty: Value(progressDirty),
          ),
        );
  }

  test('titles copied from the old server alone are no downloads', () async {
    await chapter();
    expect(await db.hasCatalogData(), isTrue);
    expect(await mismatch(), isNull);
  });

  test('downloads of the old server are still reported', () async {
    await chapter(state: OfflineDeviceState.downloaded);
    expect((await mismatch())?.catalogServer, 'old-server');
  });

  test('reading not yet sent to the old server is still reported', () async {
    await chapter(progressDirty: true);
    expect((await mismatch())?.currentServer, 'new-server');
  });

  test('pages on disk are reported even without a catalog row', () async {
    await db.upsertMangaMetadata(
      id: 1,
      title: 'Seen on the old server',
      updatedAt: DateTime(2026),
    );
    pages.committed[10] = {0: 3};
    expect(await mismatch(), isNotNull);
  });
}
