// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/browse_center/data/extension_repository/extension_repository.dart';
import 'package:kuchie/src/features/browse_center/domain/extension/extension_model.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_actions.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_mihon_runtime.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/legacy_account_access.dart';
import '../../../../helpers/local_collection_fakes.dart';
import '../../../../helpers/signed_apk_fixture.dart';

String _package(String name) => 'eu.kanade.tachiyomi.extension.en.$name';

/// An extension store and what it lists now: extension name → version.
class _Store {
  _Store(this.host, int seed) : signer = ApkTestSigner(seed);

  final String host;
  final ApkTestSigner signer;
  final versions = <String, String>{};

  /// Extensions whose APK another key signed.
  final resigned = <String, ApkTestSigner>{};

  Uri get index => Uri.parse('https://$host/index.json');

  http.Response answer(Uri url) {
    if (url == index) {
      return http.Response(
        jsonEncode({
          'name': host,
          'signingKey': signer.fingerprint,
          'extensionList': {
            'extensions': [
              for (final MapEntry(key: name, value: version)
                  in versions.entries)
                {
                  'name': name,
                  'packageName': _package(name),
                  'extensionLib': '1.4',
                  'versionName': version,
                  'resources': {'apkUrl': 'https://$host/$name.apk'},
                  'sources': [
                    {'id': '1', 'name': name, 'language': 'en'},
                  ],
                },
            ],
          },
        }),
        200,
      );
    }
    final name = url.pathSegments.last.replaceFirst('.apk', '');
    final version = versions[name];
    if (version == null) return http.Response('', 404);
    return http.Response.bytes(
      signedApk(resigned[name] ?? signer, dex: '$host $name $version'),
      200,
    );
  }
}

class _Runtime extends MihonRuntimeClient {
  /// Packages that fail with an [Error], not an [Exception].
  final broken = <String>{};

  @override
  Future<List<MihonRuntimeSource>> inspect(
    Uint8List apk, {
    required String packageName,
    bool background = false,
  }) async {
    if (broken.contains(packageName)) throw StateError('broken');
    return const [MihonRuntimeSource(id: '1', name: 'Source', language: 'en')];
  }

  @override
  Future<({List<MihonRuntimeManga> items, bool hasMore})> browse(
    Uint8List apk,
    MihonRuntimeSource source, {
    required String query,
    required bool latest,
    required int page,
    List<Map<String, Object?>> filterList = const [],
  }) async => (
    items: const [MihonRuntimeManga(locator: '/manga/1', title: 'Lantern')],
    hasMore: false,
  );

  @override
  Future<List<MihonRuntimeChapter>> chapters(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeManga manga,
  ) async => const [MihonRuntimeChapter(locator: '/chapter/1', title: '1')];

  @override
  Future<List<MihonRuntimePage>> pages(
    Uint8List apk,
    MihonRuntimeSource source,
    MihonRuntimeChapter chapter,
  ) async => [
    MihonRuntimePage(
      url: Uri.parse('https://a.example/1.png'),
      headers: const {},
    ),
  ];
}

class _Credentials extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

/// Two stores that list the same extension IDs, in Local mode.
void main() {
  late Directory root;
  late http.Client client;
  late _Runtime runtime;
  late LocalSources sources;
  late _Store a;
  late _Store b;
  late ProviderContainer container;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-two-stores-');
    a = _Store('a.example', 1);
    b = _Store('b.example', 2);
    client = MockClient(
      (request) async =>
          (request.url.host == a.host ? a : b).answer(request.url),
    );
    runtime = _Runtime();
    sources = LocalSources(root, client: client, runtime: runtime);
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        authCredentialsStoreProvider.overrideWith(_Credentials.new),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        localLibraryActiveProvider.overrideWithValue(true),
        ...localCollectionOverrides(
          fakeLocalCollectionServices(root, sources: sources),
        ),
      ],
    );
    container.listen(extensionRepositoryProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    client.close();
    runtime.close();
    // Work behind an answer may still be writing in the folder.
    for (var attempt = 0; ; attempt++) {
      try {
        await root.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt == 10) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  });

  ExtensionRepository repository() =>
      container.read(extensionRepositoryProvider);

  /// Saves what both stores list now.
  Future<void> readStores() async {
    await sources.addRepository(a.index);
    await sources.addRepository(b.index);
  }

  /// Installs [names] at 1.4.1 from store A, before B is known.
  Future<void> installFromA(List<String> names) async {
    a.versions.addAll({for (final name in names) name: '1.4.1'});
    final store = await sources.addRepository(a.index);
    for (final package in store.packages) {
      await sources.install(package);
    }
  }

  Future<Extension> listed([String name = 'example']) async {
    final list = await repository().getExtensionListStream();
    // Never twice, whichever stores list it.
    return list!.singleWhere((e) => e.pkgName == _package(name));
  }

  Future<LocalExtension> installed([String name = 'example']) async =>
      (await sources.extensions()).singleWhere(
        (e) => e.packageId == _package(name),
      );

  test('another store\'s newer version is no update', () async {
    await installFromA(['example']);
    b.versions['example'] = '1.4.9';
    await readStores();

    final extension = await listed();
    expect(extension.isInstalled, isTrue);
    expect(extension.versionName, '1.4.1');
    expect(extension.hasUpdate, isFalse);
    expect(extension.extensionStore?.indexUrl, a.index.toString());
    expect(await repository().getExtensionUpdateCount(), 0);
  });

  test('its own store\'s update shows and installs, also when another '
      'store lists a higher version', () async {
    await installFromA(['example']);
    a.versions['example'] = '1.4.2';
    b.versions['example'] = '1.4.9';
    await readStores();

    expect((await listed()).hasUpdate, isTrue);
    expect((await listed()).extensionStore?.indexUrl, a.index.toString());
    expect(await repository().getExtensionUpdateCount(), 1);

    await container.read(extensionActionsProvider).update(_package('example'));
    expect((await installed()).version, '1.4.2');
    expect((await installed()).repository, a.index);
    expect((await listed()).hasUpdate, isFalse);
  });

  test('a title open before an update still lists and reads its chapters '
      'after it', () async {
    await installFromA(['example']);
    final id = (await sources.sources()).single.id;
    final manga = (await sources.browse(id)).single;
    final chapter = (await sources.chapters(id, manga)).single;

    a.versions['example'] = '1.4.2';
    await readStores();
    await container.read(extensionActionsProvider).update(_package('example'));
    expect((await installed()).version, '1.4.2');

    expect(await sources.chapters(id, manga), hasLength(1));
    expect(await sources.chapterPages(id, chapter), hasLength(1));
  });

  test('stays its own store\'s once that store stops listing it or is '
      'removed', () async {
    await installFromA(['example']);
    a.versions.clear();
    b.versions['example'] = '1.4.9';
    await readStores();
    Future<void> check() async {
      final extension = await listed();
      expect(extension.isInstalled, isTrue);
      expect(extension.versionName, '1.4.1');
      expect(extension.hasUpdate, isFalse);
      expect(extension.extensionStore?.indexUrl, a.index.toString());
      await expectLater(
        repository().updateExtension(_package('example')),
        throwsStateError,
      );
      expect((await installed()).version, '1.4.1');
    }

    await check();
    await sources.removeRepository(a.index);
    await check();
  });

  test(
    'not installed, the newest over all stores shows and installs',
    () async {
      a.versions['example'] = '1.4.1';
      b.versions['example'] = '1.4.9';
      await readStores();

      final extension = await listed();
      expect(extension.isInstalled, isFalse);
      expect(extension.versionName, '1.4.9');
      expect(extension.hasUpdate, isFalse);
      expect(extension.extensionStore?.indexUrl, b.index.toString());

      await repository().installExtension(_package('example'));
      expect((await installed()).version, '1.4.9');
      expect((await installed()).repository, b.index);
    },
  );

  test('Reinstall takes it from its own store again', () async {
    await installFromA(['example']);
    b.versions['example'] = '1.4.9';
    await readStores();

    await container
        .read(extensionActionsProvider)
        .reinstall(_package('example'));
    expect((await installed()).version, '1.4.1');
    expect((await installed()).repository, a.index);

    // With its own store gone, another that lists it takes over.
    await sources.removeRepository(a.index);
    await container
        .read(extensionActionsProvider)
        .reinstall(_package('example'));
    expect((await installed()).version, '1.4.9');
    expect((await installed()).repository, b.index);

    // With no store left it stays.
    await sources.removeRepository(b.index);
    await expectLater(
      container.read(extensionActionsProvider).reinstall(_package('example')),
      throwsStateError,
    );
    expect((await installed()).version, '1.4.9');
  });

  test('Update all goes on after one that fails, then says so', () async {
    final names = ['first', 'broken', 'missing', 'last'];
    await installFromA(names);
    a.versions.addAll({for (final name in names) name: '1.4.2'});
    b.versions.addAll({for (final name in names) name: '1.4.9'});
    await readStores();
    runtime.broken.add(_package('broken'));
    // Its APK is gone from the store.
    a.versions.remove('missing');

    final started = <String>[];
    final done = <String>[];
    await expectLater(
      repository().updateAllExtensions(
        [for (final name in names) _package(name)],
        onStart: started.add,
        onDone: done.add,
      ),
      throwsA(
        isA<StateError>().having((e) => e.message, 'the first', 'broken'),
      ),
    );
    expect(started, [for (final name in names) _package(name)]);
    expect(done, started);
    expect(
      {for (final name in names) name: (await installed(name)).version},
      {
        'first': '1.4.2',
        'broken': '1.4.1',
        'missing': '1.4.1',
        'last': '1.4.2',
      },
    );
    for (final name in names) {
      expect((await installed(name)).repository, a.index);
    }
  });

  test('Update all leaves one with an unknown signer for its own Update, '
      'without an error', () async {
    await installFromA(['resigned', 'last']);
    a.versions.addAll({'resigned': '1.4.2', 'last': '1.4.2'});
    a.resigned['resigned'] = ApkTestSigner(3);
    await readStores();

    await repository().updateAllExtensions([
      _package('resigned'),
      _package('last'),
    ]);
    expect((await installed('resigned')).version, '1.4.1');
    expect((await installed('last')).version, '1.4.2');
    expect((await listed('resigned')).hasUpdate, isTrue);
  });
}
