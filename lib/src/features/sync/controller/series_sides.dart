import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../data/suwayomi/suwayomi_identity.dart';
import '../data/sync_journal.dart';
import '../domain/sync_change.dart';

/// One series, as the server and as this iPhone's copy number it.
class SeriesSides {
  SeriesSides(this._ref);

  final Ref _ref;

  String? _localKey(int mangaId) =>
      _ref.read(localLibraryIndexProvider).value?.series[mangaId]?.id;

  /// Whether [mangaId] of this iPhone's copy is one only the server reads.
  bool needsServer(int mangaId) =>
      isServerOnlySeriesId(_localKey(mangaId) ?? '');

  /// [mangaId] of either side, as the side on screen numbers it now.
  Future<int> current(int mangaId) async =>
      await find(mangaId, onServer: !_ref.read(localLibraryActiveProvider)) ??
      mangaId;

  /// The number the server ([onServer]) or this iPhone's copy gives series
  /// [mangaId] of either; null when it isn't there.
  Future<int?> find(int mangaId, {required bool onServer}) async {
    if (canBeServerId(mangaId) == onServer) return mangaId;
    try {
      final services = await _ref.read(localCollectionServicesProvider.future);
      final journal = SyncJournal(services.catalog);
      if (!onServer) {
        final key = await journal.localKeyFor(
          'suwayomi',
          SyncLinkKind.series,
          '$mangaId',
        );
        final here = key != null && await services.catalog.find(key) != null;
        return here ? localLibraryId(key) : null;
      }
      final key = _localKey(mangaId);
      if (key == null) return null;
      final id =
          serverOnlyRemoteId(key) ??
          await journal.remoteIdFor('suwayomi', SyncLinkKind.series, key);
      return id == null ? null : int.tryParse(id);
    } catch (_) {
      return null;
    }
  }
}

final seriesSidesProvider = Provider<SeriesSides>(SeriesSides.new);
