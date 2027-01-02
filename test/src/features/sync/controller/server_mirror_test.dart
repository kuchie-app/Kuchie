import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_providers.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/features/sync/controller/extension_sync.dart';
import 'package:kuchie/src/features/sync/controller/server_mirror.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine_provider.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_backend.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_reachability.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/local_collection_fakes.dart';

/// The server's extensions on this iPhone: a download the network broke off
/// left the list without it for half an hour, or until Kuchie opened again.
void main() {
  setUpAll(() => registerFallbackValue(_Package()));

  final suggestions = compareExtensions(
    server: const [
      ServerExtension(
        package: 'a.big',
        name: 'big',
        language: 'en',
        installed: true,
        storeIndexUrl: 'https://k/index.pb',
      ),
    ],
    here: const {},
  );

  Future<ServerExtensionsReport> installWith(Object error) {
    final sources = MockLocalSources();
    when(sources.sources).thenAnswer((_) async => const []);
    when(sources.repositories).thenAnswer((_) async => [_Store()]);
    when(
      () => sources.install(any(), background: any(named: 'background')),
    ).thenThrow(error);
    return ExtensionSync(
      engine: _Engine(),
      probe: () async => const SuwayomiUnreachable(),
      backendAt: (_) => throw UnimplementedError(),
      localSources: () async => sources,
    ).installFromServer(suggestions, syncAfter: false);
  }

  test('only what the network broke off counts as unfinished', () async {
    final broken = await installWith(const SocketException('gone'));
    expect(broken.failed.keys, ['big']);
    expect(broken.unfinished, isTrue);
    // Trying again would download and convert the same file for nothing.
    final bad = await installWith(const FormatException('not an extension'));
    expect(bad.failed.keys, ['big']);
    expect(bad.unfinished, isFalse);
  });

  test('unfinished copies go on after the next sync, others wait', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SyncStateStore(prefs).setConnectChoice(ConnectChoice.merge);
    final extensions = _Extensions(suggestions)
      ..report = const ServerExtensionsReport(
        failed: {'big': 'gone'},
        unfinished: true,
      );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        syncEngineProvider.overrideWithValue(_Engine()),
        extensionSyncProvider.overrideWithValue(extensions),
      ],
    );
    addTearDown(container.dispose);
    final mirror = container.read(serverMirrorProvider);
    await mirror.maintain();
    await mirror.maintain();
    expect(extensions.asked, 2);

    extensions.report = const ServerExtensionsReport(installed: ['big']);
    await mirror.maintain();
    await mirror.maintain();
    expect(extensions.asked, 3, reason: 'complete: again in half an hour');
  });

  test('the library here is done once a later sync brought the rest', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SyncStateStore(prefs);
    await store.setConnectChoice(ConnectChoice.merge);
    await store.recordSuccess(DateTime.utc(2026, 12, 24));
    final catalog = _Catalog();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        syncEngineProvider.overrideWithValue(_Engine()),
        extensionSyncProvider.overrideWithValue(
          _Extensions(suggestions)..report = const ServerExtensionsReport(),
        ),
        localCollectionServicesProvider.overrideWith(
          (ref) async => _Services(catalog),
        ),
      ],
    );
    addTearDown(container.dispose);
    final mirror = container.read(serverMirrorProvider);
    mirror.progress.value = const MirrorProgress(library: MirrorStep.failed);
    await store.setSeriesErrors({'a': SyncSeriesError.interrupted.name});
    await mirror.maintain();
    expect(mirror.progress.value.library, MirrorStep.failed);
    // A series whose source fails is no reason to call the copy unfinished.
    await store.setSeriesErrors({'a': SyncSeriesError.requestFailed.name});
    await mirror.maintain();
    expect(mirror.progress.value.library, MirrorStep.done);
    expect(mirror.progress.value.librarySeries, 1);
  });

  group('extensions copied from the server', () {
    late _Engine engine;
    late _Extensions extensions;
    late ServerMirror mirror;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = SyncStateStore(prefs);
      await store.setConnectChoice(ConnectChoice.merge);
      await store.recordSuccess(DateTime.utc(2026, 12, 24));
      engine = _Engine();
      extensions = _Extensions(suggestions);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          syncEngineProvider.overrideWithValue(engine),
          extensionSyncProvider.overrideWithValue(extensions),
          localCollectionServicesProvider.overrideWith(
            (ref) async => _Services(_Catalog()),
          ),
        ],
      );
      addTearDown(container.dispose);
      mirror = container.read(serverMirrorProvider);
    });

    const brokenOff = ServerExtensionsReport(
      failed: {'store': 'gone', 'big': 'gone'},
      unfinished: true,
    );
    const installed = ServerExtensionsReport(installed: ['big']);

    test('have their series read again once, and only once installed', () {
      fakeAsync((async) {
        extensions.report = brokenOff;
        mirror.start();
        async.flushMicrotasks();
        expect(engine.syncs, [true], reason: 'nothing new to read');
        expect(mirror.progress.value.extensionsInstalled, 0);

        engine.syncs.clear();
        extensions.report = installed;
        mirror.start();
        async.flushMicrotasks();
        expect(engine.syncs, [true, false]);
        expect(mirror.progress.value.extensionsInstalled, 1);
      });
    });

    test('are not done while the network broke some off', () {
      fakeAsync((async) {
        extensions.report = const ServerExtensionsReport(
          installed: ['small'],
          failed: {'big': 'gone'},
          unfinished: true,
        );
        mirror.start();
        async.flushMicrotasks();
        expect(mirror.progress.value.extensions, MirrorStep.failed);
        expect(mirror.progress.value.extensionsInstalled, 1);

        extensions.report = installed;
        async.elapse(const Duration(minutes: 1));
        expect(mirror.progress.value.extensions, MirrorStep.done);
        expect(mirror.progress.value.extensionsInstalled, 2);
      });
    });

    test('are done when only a store left one out', () {
      fakeAsync((async) {
        extensions.report = const ServerExtensionsReport(
          failed: {'odd': 'not signed'},
        );
        mirror.start();
        async.flushMicrotasks();
        expect(mirror.progress.value.extensions, MirrorStep.done);
      });
    });

    test('that the network broke off go on by themselves, later each time, '
        'until they are here', () {
      fakeAsync((async) {
        extensions.report = brokenOff;
        mirror.maintain();
        async.elapse(const Duration(seconds: 59));
        expect(extensions.asked, 1);
        async.elapse(const Duration(seconds: 1));
        expect(extensions.asked, 2);
        async.elapse(const Duration(minutes: 1));
        expect(extensions.asked, 2);
        async.elapse(const Duration(minutes: 1));
        expect(extensions.asked, 3);
        expect(engine.syncs, isEmpty);
        extensions.report = installed;
        async.elapse(const Duration(minutes: 4));
        expect(extensions.asked, 4);
        expect(engine.syncs, [false]);
        async.elapse(const Duration(hours: 2));
        expect(extensions.asked, 4);
      });
    });
  });
}

class _Catalog extends Fake implements LocalCatalog {
  @override
  Future<List<LocalSyncSeries>> syncSeries() async => const [
    LocalSyncSeries(id: 'a', title: 'A', inLibrary: true),
    LocalSyncSeries(id: 'b', title: 'B', inLibrary: false),
  ];
}

class _Services extends Fake implements LocalCollectionServices {
  _Services(this.catalog);

  @override
  final LocalCatalog catalog;
}

class _Engine extends Fake implements SyncEngine {
  /// Each sync asked for, true when by hand.
  final syncs = <bool>[];

  @override
  bool get enabled => true;

  @override
  Future<SyncReport> sync({bool manual = false}) async {
    syncs.add(manual);
    return const SyncReport(SyncOutcome.synced);
  }
}

class _Extensions extends Fake implements ExtensionSync {
  _Extensions(this._suggestions);

  final ExtensionSuggestions _suggestions;
  late ServerExtensionsReport report;
  int asked = 0;

  @override
  Future<ExtensionSuggestions?> suggestions() async {
    asked++;
    return _suggestions;
  }

  @override
  Future<ServerExtensionsReport> installFromServer(
    ExtensionSuggestions suggestions, {
    void Function(String step)? onStep,
    void Function(int done, int total)? onProgress,
    bool syncAfter = true,
    bool extensions = true,
  }) async => report;
}

class _Package extends Fake implements LocalSourcePackage {
  @override
  String get id => 'a.big';

  @override
  Set<String> get sourceIds => const {};
}

class _Store extends Fake implements LocalSourceRepository {
  @override
  List<LocalSourcePackage> get packages => [_Package()];

  @override
  String? get signingKey => null;
}
