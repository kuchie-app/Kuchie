import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_preferences.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/features/offline/data/offline_download_providers.dart';
import 'package:kuchie/src/features/settings/data/downloads/delete_chapters_settings_repository.dart';
import 'package:kuchie/src/features/tracking/controller/manga_track_records_controller.dart';
import 'package:kuchie/src/features/tracking/data/local/local_track_store.dart';
import 'package:kuchie/src/features/tracking/data/local/local_tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j0l8AAAAASUVORK5CYII=',
);

/// Local mode has no server: these used to ask the default address and be
/// refused, and "Delete download after reading" was never applied.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late LocalCollectionServices services;
  late ProviderContainer container;
  var asks = 0;

  setUp(() async {
    asks = 0;
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('kuchie-local-delete-test');
    final sources = MockLocalSources();
    when(sources.extensions).thenAnswer((_) async => const []);
    when(sources.sources).thenAnswer((_) async => const []);
    services = fakeLocalCollectionServices(root, sources: sources);
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        localLibraryActiveProvider.overrideWithValue(true),
        ...localCollectionOverrides(services),
        deleteChaptersSettingsRepositoryProvider.overrideWithValue(
          _NoServerDeleteSettings(() => asks++),
        ),
        // The real Local trackers, records kept in memory.
        localTrackerRepositoryProvider.overrideWith(
          (ref) => LocalTrackerRepository(
            ref,
            store: LocalTrackStore(vault: _MemoryVault()),
          ),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    LocalPreferences.instance.deleteAfterReading.value = false;
    await services.catalog.close();
    await root.delete(recursive: true);
  });

  test('the delete setting and track records never ask a server', () async {
    final settings = container.read(
      deleteChaptersSettingsControllerProvider.future,
    );
    expect((await settings).deleteWhileReading, 0);
    // Listened to, so the auto-dispose provider lives until it answers.
    final records = container.listen(
      mangaTrackRecordsProvider(mangaId: 1).future,
      (_, _) {},
    );
    expect(await records.read(), isEmpty);
    records.close();
    expect(asks, 0);
  });

  test('"Delete download after reading" is the Local setting', () async {
    await LocalPreferences.instance.load();
    LocalPreferences.instance.deleteAfterReading.value = true;
    final settings = await container.read(
      deleteChaptersSettingsControllerProvider.future,
    );
    expect(settings.deleteWhileReading, 1);
  });

  test('a read download goes as the reader closes; an import stays', () async {
    final folder = Directory('${root.path}/Imported')..createSync();
    File('${folder.path}/1.png').writeAsBytesSync(_png);
    final imported = await services.catalog.importFolder(folder);
    final saved = await services.catalog.saveRemoteChapter(
      seriesId: 'series',
      title: 'Series',
      chapterId: 'one',
      chapterTitle: 'Chapter 1',
      pages: [Uri.parse('https://example.com/1.png')],
      client: MockClient(
        (_) async => http.Response.bytes(
          _png,
          200,
          headers: {'content-type': 'image/png'},
        ),
      ),
    );
    final registry = container.read(localChapterRegistryProvider);
    registry.register((
      seriesId: saved.id,
      chapterId: 'one',
      title: 'Chapter 1',
      extension: null,
      manga: null,
      chapter: _ListedChapter(),
    ));
    final pending = container.read(pendingReadDeletesProvider.notifier);
    for (final series in [imported, saved]) {
      pending.enqueue((
        mangaId: localLibraryId(series.id),
        chapterId: localChapterNumber(series.id, series.chapters.single.id),
        server: true,
      ));
    }

    await flushPendingReadDeletes(container);

    expect(
      [for (final s in await services.catalog.list()) s.id],
      [imported.id],
    );
  });
}

class _NoServerDeleteSettings implements DeleteChaptersSettingsRepository {
  _NoServerDeleteSettings(this.asked);

  final void Function() asked;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    asked();
    throw const SocketException('Connection refused');
  }
}

class _MemoryVault implements TrackTokenVault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _ListedChapter extends Fake implements LocalSourceChapter {}
