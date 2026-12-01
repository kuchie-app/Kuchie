import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../constants/db_keys.dart';
import '../../../global_providers/global_providers.dart';
import '../../local_collection/data/local_catalog.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_collection_services.dart';
import '../../local_collection/data/local_sources.dart';
import '../data/suwayomi/suwayomi_backend.dart';
import '../data/suwayomi/suwayomi_identity.dart';
import '../data/suwayomi/suwayomi_sync_client.dart';
import 'sync_engine_provider.dart';

/// Turns "Needs server" series into regular ones on this iPhone when sync
/// is not connected (after Disconnect) and their extension is installed
/// here. Connected, the sync engine does it with the server's help.
class PlaceholderAdopter {
  PlaceholderAdopter(this._ref);

  final Ref _ref;
  Future<int>? _running;

  /// Bumps whenever series were adopted, so open screens reload them.
  final adoptions = ValueNotifier<int>(0);

  /// Adopts what it can; returns how many series became regular.
  Future<int> run() => _running ??= _run().whenComplete(() => _running = null);

  Future<int> _run() async {
    if (_ref.read(syncEngineProvider).connected) return 0;
    final services = await _ref.read(localCollectionServicesProvider.future);
    final placeholders = [
      for (final series in await services.catalog.syncSeries())
        if (series.inLibrary && isServerOnlySeriesId(series.id)) series,
    ];
    if (placeholders.isEmpty) return 0;
    final installed = <String, LocalExtension>{
      for (final source in await services.sources.sources())
        if (source.enabled) ?suwayomiSourceIdOf(source.id): source,
    };
    if (installed.isEmpty) return 0;
    // Series made before Kuchie 2.1.1 lack the server's source id; the
    // server, if it still answers, has it.
    final missing = [
      for (final series in placeholders)
        if (parseServerOnlyLocator(series.source?.locator ?? '').sourceId ==
            null)
          series,
    ];
    final lookedUp = missing.isEmpty
        ? const <String, String>{}
        : await _lookUp();
    var adopted = 0;
    for (final series in placeholders) {
      final parsed = parseServerOnlyLocator(series.source?.locator ?? '');
      final sourceId =
          parsed.sourceId ?? lookedUp[serverOnlyRemoteId(series.id) ?? ''];
      final source = sourceId == null ? null : installed[sourceId];
      if (sourceId == null || source == null) continue;
      try {
        await _adopt(services, series, source, sourceId, parsed.url);
        adopted++;
      } catch (_) {
        // Next time; the placeholder stays meanwhile.
      }
    }
    if (adopted > 0) adoptions.value += adopted;
    return adopted;
  }

  Future<void> _adopt(
    LocalCollectionServices services,
    LocalSyncSeries series,
    LocalExtension source,
    String sourceId,
    String url,
  ) {
    final mangaId = localMangaIdFor(sourceId, url);
    final reference = source.id == builtInShinigamiPackage
        ? services.sources.legacySeriesReference(source.id, mangaId)
        : null;
    return services.catalog.adoptSyncPlaceholder(
      series.id,
      seriesId: localSourceSeriesId(source, mangaId),
      source: LocalSeriesSource(
        sourceId: source.id,
        mangaId: mangaId,
        locator: reference?.locator ?? url,
        sourceName: source.name,
      ),
    );
  }

  /// Server manga id → source id, from the server last connected, if it
  /// answers. Read only.
  Future<Map<String, String>> _lookUp() async {
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      final address =
          prefs.getString(DBKeys.serverExternalUrl.name) ??
          prefs.getString(DBKeys.serverUrl.name);
      if (address == null || address.isEmpty) return const {};
      final backend = SuwayomiBackend(
        _ref.read(suwayomiSyncClientProvider).at(address),
      );
      final library = await backend.library().timeout(
        const Duration(seconds: 15),
      );
      return {for (final series in library) series.id: series.sourceId};
    } catch (_) {
      return const {};
    }
  }
}

final placeholderAdopterProvider = Provider<PlaceholderAdopter>((ref) {
  final adopter = PlaceholderAdopter(ref);
  ref.onDispose(adopter.adoptions.dispose);
  return adopter;
});
