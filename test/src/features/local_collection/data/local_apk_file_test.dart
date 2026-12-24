// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_actions.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_controller.dart';
import 'package:kuchie/src/features/browse_center/presentation/source/controller/source_controller.dart';
import 'package:kuchie/src/features/local_collection/data/apk_manifest.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_mihon_runtime.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/legacy_account_access.dart';
import '../../../../helpers/local_collection_fakes.dart';
import '../../../../helpers/picked_file.dart';
import '../../../../helpers/signed_apk_fixture.dart';

const _package = 'eu.kanade.tachiyomi.extension.en.example';
final _store = Uri.parse('https://store.example/index.json');

/// Records which APKs had their code loaded.
class _Runtime extends MihonRuntimeClient {
  final loaded = <String>[];

  @override
  Future<List<MihonRuntimeSource>> inspect(
    Uint8List apk, {
    required String packageName,
    bool background = false,
  }) async {
    loaded.add(packageName);
    return const [
      MihonRuntimeSource(id: '1234', name: 'Example', language: 'en'),
    ];
  }
}

class _Credentials extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

class _Context extends Fake implements BuildContext {}

void main() {
  final storeKey = ApkTestSigner(1);
  final stranger = ApkTestSigner(2);
  late Directory root;
  late http.Client client;
  late _Runtime runtime;
  late LocalSources sources;
  // The version and APK the store offers.
  late String storeVersion;
  late Uint8List storeApk;

  Uint8List apk(
    ApkTestSigner signer, {
    String version = '1.4.2',
    String package = _package,
    Map<String, Object>? metaData,
  }) => signedApk(
    signer,
    manifest: metaData == null
        ? extensionManifest(package: package, version: version)
        : extensionManifest(
            package: package,
            version: version,
            metaData: metaData,
          ),
  );

  Future<File> file(Uint8List bytes, [String name = 'example.apk']) =>
      File('${root.path}/$name').writeAsBytes(bytes);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kuchie-apk-file-');
    storeVersion = '1.4.9';
    storeApk = apk(storeKey, version: storeVersion);
    client = MockClient((request) async {
      if (request.url.path.endsWith('.apk')) {
        return http.Response.bytes(storeApk, 200);
      }
      return http.Response(
        jsonEncode({
          'name': 'Store',
          'signingKey': storeKey.fingerprint,
          'extensionList': {
            'extensions': [
              {
                'name': 'Example',
                'packageName': _package,
                'extensionLib': '1.4',
                'versionName': storeVersion,
                'resources': {'apkUrl': 'https://store.example/a.apk'},
                'sources': [
                  {'id': '1234', 'name': 'Example', 'language': 'en'},
                ],
              },
            ],
          },
        }),
        200,
      );
    });
    runtime = _Runtime();
    sources = LocalSources(root, client: client, runtime: runtime);
  });

  tearDown(() async {
    client.close();
    runtime.close();
    // Installing looks for series waiting for the extension behind the
    // answer; that may still be opening the catalog in the folder.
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

  group('an APK from a file', () {
    test('installs when a saved store signed it, named by itself', () async {
      await sources.addRepository(_store);
      final installed = await sources.importFile(
        // As some phones name a download.
        await file(apk(storeKey), 'Example.APK'),
      );
      expect(installed.packageId, _package);
      expect(installed.repository, isNull);

      // Read back as the next launch does.
      final reopened = LocalSources(root, client: client, runtime: runtime);
      final source = (await reopened.sources()).single;
      expect(source.packageName, 'Example');
      expect(source.version, '1.4.2');
      expect(source.packageLanguage, 'en');
      expect(source.isNsfw, isFalse);
      expect(source.id, '$_package:1234');
    });

    test('with another signer runs only once the reader trusts it', () async {
      final picked = await file(apk(stranger));
      await expectLater(
        sources.importFile(picked),
        throwsA(
          isA<LocalSourceUntrustedException>()
              .having((e) => e.signer, 'signer', stranger.fingerprint)
              .having((e) => e.name, 'name', 'Example')
              .having((e) => e.version, 'version', '1.4.2')
              .having((e) => e.store, 'store', isNull),
        ),
      );
      await expectLater(
        sources.importFile(picked, trustSigner: storeKey.fingerprint),
        throwsA(isA<LocalSourceUntrustedException>()),
      );
      expect(runtime.loaded, isEmpty);
      expect(await sources.extensions(), isEmpty);

      await sources.importFile(picked, trustSigner: stranger.fingerprint);
      expect((await sources.extensions()).single.packageId, _package);
      // Trust covers this version only, as for a store's APK.
      await sources.importFile(picked);
      await expectLater(
        sources.importFile(await file(apk(stranger, version: '1.4.3'))),
        throwsA(isA<LocalSourceUntrustedException>()),
      );
    });

    test('changed after signing is refused before it runs', () async {
      await sources.addRepository(_store);
      final tampered = apk(storeKey);
      // Past the 30-byte local header and the 11-byte "classes.dex" name.
      tampered[45] ^= 1;
      await expectLater(
        sources.importFile(await file(tampered)),
        throwsA(
          isA<LocalSourceSecurityException>().having(
            (error) => error,
            'untrusted',
            isNot(isA<LocalSourceUntrustedException>()),
          ),
        ),
      );
      expect(runtime.loaded, isEmpty);
      expect(await sources.extensions(), isEmpty);
    });

    test('that is no manga extension Kuchie can run is refused', () async {
      await sources.addRepository(_store);
      for (final (reason, bytes) in [
        ('not an archive', utf8.encode('hello')),
        ('empty', Uint8List(0)),
        ('no compiled manifest', signedApk(storeKey)),
        ('old extension-lib', apk(storeKey, version: '1.2.5')),
        ('no version code', apk(storeKey, version: '1.4')),
        ('ordinary app', apk(storeKey, metaData: {'other': 'x'})),
        (
          'a name too long to show',
          apk(
            storeKey,
            metaData: {
              'tachiyomi.extension.class': '.Example',
              'tachiyomix.name': 'x' * 161,
            },
          ),
        ),
        (
          'anime',
          apk(storeKey, package: 'eu.kanade.tachiyomi.animeextension.en.a'),
        ),
        ('a path as its ID', apk(storeKey, package: 'eu.kanade/../../x')),
      ]) {
        await expectLater(
          sources.importFile(await file(bytes)),
          throwsFormatException,
          reason: reason,
        );
      }
      expect(runtime.loaded, isEmpty);
      expect(await sources.extensions(), isEmpty);
    });

    test('is NSFW when its store would say so', () async {
      await sources.addRepository(_store);
      for (final (metaData, nsfw) in [
        ({'tachiyomi.extension.nsfw': 1}, true),
        ({'tachiyomi.extension.nsfw': 0}, false),
        // Mixed: flagged for older apps, not NSFW in the store.
        (
          {'tachiyomi.extension.nsfw': 1, 'tachiyomix.contentWarning': 1},
          false,
        ),
        ({'tachiyomi.extension.nsfw': 1, 'tachiyomix.contentWarning': 2}, true),
      ]) {
        await sources.importFile(
          await file(
            apk(
              storeKey,
              metaData: {'tachiyomi.extension.class': '.Example', ...metaData},
            ),
          ),
        );
        final installed = (await sources.extensions()).single;
        expect(installed.isNsfw, nsfw, reason: '$metaData');
        await sources.uninstall(_package);
      }
    });

    test('and a store\'s own never replace each other', () async {
      final repo = await sources.addRepository(_store);
      await sources.importFile(await file(apk(storeKey)));
      await expectLater(
        sources.install(repo.packages.single),
        throwsStateError,
      );
      expect((await sources.extensions()).single.version, '1.4.2');
      // A newer file does update it.
      await sources.importFile(await file(apk(storeKey, version: '1.4.3')));
      expect((await sources.extensions()).single.version, '1.4.3');

      await sources.uninstall(_package);
      await sources.install(repo.packages.single);
      await expectLater(
        sources.importFile(await file(apk(storeKey, version: '1.4.10'))),
        throwsStateError,
      );
      final kept = (await sources.extensions()).single;
      expect(kept.version, '1.4.9');
      expect(kept.repository, _store);
    });

    test('its manifest reads the same in UTF-8', () {
      final manifest = readApkManifest(
        signedApk(
          storeKey,
          manifest: extensionManifest(
            package: _package,
            version: '1.4.2',
            label: 'Tachiyomi: 漫画',
            metaData: {'tachiyomi.extension.nsfw': 1},
            utf8Strings: true,
          ),
        ),
      );
      expect(manifest.packageName, _package);
      expect(manifest.versionName, '1.4.2');
      expect(manifest.label, 'Tachiyomi: 漫画');
      expect(manifest.metaData, {'tachiyomi.extension.nsfw': '1'});
    });

    test('a cut-off manifest is refused, never read past its end', () {
      final whole = extensionManifest(package: _package, version: '1.4.2');
      for (var length = 0; length < whole.length; length++) {
        final cut = signedApk(
          storeKey,
          manifest: Uint8List.sublistView(whole, 0, length),
        );
        try {
          readApkManifest(cut);
        } on FormatException {
          // Refused; cut between two chunks it still reads.
        }
      }
    });
  });

  group('the install button in Local mode', () {
    late ProviderContainer container;

    setUp(() async {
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
      addTearDown(container.dispose);
      container.listen(extensionProvider, (_, _) {});
      container.listen(sourceListProvider, (_, _) {});
    });

    Future<void> pick(Uint8List bytes) async {
      final picked = await file(bytes);
      await container
          .read(extensionActionsProvider)
          .installFile(_Context(), file: PickedTestFile(picked));
    }

    test('puts its sources in Browse, apart from a store that lists the '
        'same ID', () async {
      await sources.addRepository(_store);
      await pick(apk(storeKey));

      final browse = await container.read(sourceListProvider.future);
      expect(browse!.single.name, 'Example');

      // The store has 1.4.9; that is not an update of this one.
      final listed = (await container.read(extensionProvider.future))!.single;
      expect(listed.pkgName, _package);
      expect(listed.isInstalled, isTrue);
      expect(listed.versionName, '1.4.2');
      expect(listed.hasUpdate, isFalse);
      expect(listed.extensionStore, isNull);
    });

    test('Reinstall never removes it', () async {
      await sources.addRepository(_store);
      await pick(apk(storeKey));
      await expectLater(
        container.read(extensionActionsProvider).reinstall(_package),
        throwsStateError,
      );
      expect((await sources.extensions()).single.version, '1.4.2');

      // One from its store still reinstalls.
      await sources.uninstall(_package);
      await sources.install((await sources.repositories()).single.packages[0]);
      await container.read(extensionActionsProvider).reinstall(_package);
      expect((await sources.extensions()).single.repository, _store);
    });

    test('asks about an unknown signer and installs only on yes', () async {
      final asked = <LocalSourceUntrustedException>[];
      var answer = false;
      container
          .read(localLibraryActionsProvider)
          .trustExtension = (extension) async {
        asked.add(extension);
        return answer;
      };
      await expectLater(
        pick(apk(stranger)),
        throwsA(isA<LocalSourceSecurityException>()),
      );
      expect(await sources.extensions(), isEmpty);
      answer = true;
      await pick(apk(stranger));
      expect((await sources.extensions()).single.packageId, _package);
      expect(asked, hasLength(2));
    });
  });
}
