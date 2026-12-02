import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../local_collection/data/local_catalog.dart';
import '../../local_collection/data/local_collection_platform.dart';
import '../../local_collection/data/local_collection_providers.dart';
import '../../local_collection/data/local_download_queue.dart';
import '../../local_collection/data/local_library_bridge.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../data/suwayomi/suwayomi_identity.dart';
import '../data/sync_journal.dart';
import '../domain/sync_change.dart';
import 'server_chapter_pages.dart';

/// Where a server chapter stands on this iPhone.
enum IphoneCopy { none, saving, failed, saved }

/// The Local series a server manga syncs with, and its chapters saved here.
typedef IphoneSeries = ({
  String seriesId,
  String title,
  LocalSeriesSource? source,
  Set<String> saved,
});

/// Keeps chapters the server shows on this iPhone too, in the Local library
/// that opens away from home. Pages come from the server, which has them
/// downloaded or fetches them from its source.
class SaveToIphone {
  SaveToIphone(this._ref);

  final Ref _ref;

  /// The Local series server manga [mangaId] is linked to, if any.
  Future<IphoneSeries?> series(int mangaId) async {
    final services = await _ref.read(localCollectionServicesProvider.future);
    final seriesId = await SyncJournal(
      services.catalog,
    ).localKeyFor('suwayomi', SyncLinkKind.series, '$mangaId');
    if (seriesId == null) return null;
    final series = await services.catalog.find(seriesId);
    if (series == null) return null;
    return (
      seriesId: series.id,
      title: series.title,
      source: series.source,
      saved: {for (final chapter in series.chapters) chapter.id},
    );
  }

  /// Queues [chapters] of server manga [mangaId] for saving here. Returns
  /// how many were queued, or null when the series isn't on this iPhone.
  Future<int?> save(int mangaId, List<ChapterDto> chapters) async {
    final linked = await series(mangaId);
    if (linked == null) return null;
    final services = await _ref.read(localCollectionServicesProvider.future);
    attachServerPages(_ref, services.downloads);
    var queued = 0;
    for (final chapter in chapters) {
      final id = localChapterIdFor(linked.seriesId, chapter.url);
      if (linked.saved.contains(id)) continue;
      await services.downloads.enqueue(
        LocalDownloadRequest(
          seriesId: linked.seriesId,
          title: linked.title,
          chapterId: id,
          chapterTitle: chapter.name.trim().isEmpty ? id : chapter.name,
          pages: const [],
          source: linked.source,
        ),
      );
      queued++;
    }
    return queued;
  }

  /// Deletes this iPhone's copy of [chapters]; the server keeps its own.
  Future<void> remove(int mangaId, List<ChapterDto> chapters) async {
    final linked = await series(mangaId);
    if (linked == null) return;
    final services = await _ref.read(localCollectionServicesProvider.future);
    for (final chapter in chapters) {
      final id = localChapterIdFor(linked.seriesId, chapter.url);
      await services.downloads.remove(linked.seriesId, id);
      if (linked.saved.contains(id)) {
        await services.catalog.removeChapter(linked.seriesId, id);
      }
    }
    _ref.invalidate(iphoneSeriesProvider(mangaId));
  }
}

/// Points the Local download queue at the sync server, so a chapter with
/// no page list takes the server's. The Local screens attach it on their
/// own; the Server screens need it before saving here.
void attachServerPages(Ref ref, LocalDownloadQueue queue) =>
    queue.serverPages = ref.read(currentServerChapterPagesProvider);

final saveToIphoneProvider = Provider<SaveToIphone>(SaveToIphone.new);

/// Whether the Server screens offer Save to iPhone: iOS, with the server's
/// screens showing because sync is on and the server answers.
final saveToIphoneAvailableProvider = Provider<bool>(
  (ref) =>
      supportsLocalCollection &&
      ref.watch(serverCollectionRuntimeEnabledProvider),
);

/// [IphoneSeries] for server manga [mangaId], current after every chapter
/// saved here.
final iphoneSeriesProvider = FutureProvider.autoDispose
    .family<IphoneSeries?, int>((ref, mangaId) async {
      final services = await ref.watch(localCollectionServicesProvider.future);
      final completed = services.downloads.completed;
      void changed() => ref.invalidateSelf();
      completed.addListener(changed);
      ref.onDispose(() => completed.removeListener(changed));
      return ref.read(saveToIphoneProvider).series(mangaId);
    });

/// The copy here of a server chapter: (manga id, chapter url).
final iphoneCopyProvider = Provider.autoDispose
    .family<({IphoneCopy state, double? progress}), (int, String)>((ref, key) {
      const none = (state: IphoneCopy.none, progress: null);
      if (!ref.watch(saveToIphoneAvailableProvider)) return none;
      final linked = ref.watch(iphoneSeriesProvider(key.$1)).value;
      if (linked == null) return none;
      final id = localChapterIdFor(linked.seriesId, key.$2);
      if (linked.saved.contains(id)) {
        return (state: IphoneCopy.saved, progress: null);
      }
      final job = ref.watch(
        localDownloadQueueProvider.select(
          (queue) => queue[(linked.seriesId, id)],
        ),
      );
      if (job == null) return none;
      return switch (job.state) {
        LocalDownloadState.failed => (state: IphoneCopy.failed, progress: null),
        _ => (
          state: IphoneCopy.saving,
          progress: switch (job.total) {
            final total? when total > 0 => job.done / total,
            _ => null,
          },
        ),
      };
    });
