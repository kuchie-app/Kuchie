// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/local_collection_fakes.dart';
import '../../../../helpers/signed_apk_fixture.dart';

/// The first visit to Extensions shows the saved list at once; the stores'
/// newer list replaces it when it comes.
void main() {
  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('ext-list'));
  tearDown(() => root.delete(recursive: true));

  test('saved list first, the stores\' answer after', () async {
    final index = Uri.parse('https://store.example/index.json');
    final signer = ApkTestSigner(1);
    String body(String version) => jsonEncode({
      'name': 'Store',
      'signingKey': signer.fingerprint,
      'extensionList': {
        'extensions': [
          {
            'name': 'Example',
            'packageName': 'eu.kanade.tachiyomi.extension.en.example',
            'extensionLib': '1.6',
            'versionName': version,
            'resources': {'apkUrl': 'https://store.example/a.apk'},
            'sources': [
              {'id': '1', 'name': 'Example', 'language': 'en'},
            ],
          },
        ],
      },
    });
    var version = '1.6.1';
    Completer<void>? slow;
    final client = MockClient((request) async {
      if (request.url != index) return http.Response('', 404);
      await slow?.future;
      return http.Response(body(version), 200);
    });
    addTearDown(client.close);
    final sources = LocalSources(root, client: client);
    await sources.addRepository(index);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWithValue(true),
        ...localCollectionOverrides(
          fakeLocalCollectionServices(root, sources: sources),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(extensionRepositoryProvider).forgetStoreRefresh();
    container.listen(extensionProvider, (_, _) {});

    // The store is slow: the saved list shows without waiting for it.
    version = '1.6.2';
    slow = Completer();
    final first = await container
        .read(extensionProvider.future)
        .timeout(const Duration(seconds: 2));
    expect(first!.single.versionName, '1.6.1');

    slow.complete();
    // The store's answer replaces it once saved; under load that can take
    // longer than a fixed wait.
    var updated = await container.read(extensionProvider.future);
    for (var i = 0; i < 40 && updated?.single.versionName != '1.6.2'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      updated = await container.read(extensionProvider.future);
    }
    expect(updated!.single.versionName, '1.6.2');
  });
}
