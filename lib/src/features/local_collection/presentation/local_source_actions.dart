import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routes/router_config.dart';
import '../../manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import '../data/local_catalog.dart';
import '../data/local_collection_services.dart';
import '../data/local_cover_keeper.dart';
import '../data/local_download_queue.dart';
import '../data/local_library_bridge.dart';
import '../data/local_sources.dart';

Future<void> openLocalSourceManga(
  BuildContext context,
  LocalCollectionServices services,
  LocalExtension extension,
  LocalSourceManga manga,
) async {
  final seriesId = localSourceSeriesId(extension, manga.id);
  final mangaId = localLibraryId(seriesId);
  final container = ProviderScope.containerOf(context, listen: false);
  final saved = await services.catalog.find(seriesId);
  container.read(localBrowsedSeriesProvider)[mangaId] = (
    series:
        saved ??
        LocalSeries(
          id: seriesId,
          title: manga.title,
          chapters: const [],
          inLibrary: false,
          source: services.sources.seriesReference(
            manga,
            sourceName: extension.name,
          ),
        ),
    extension: extension,
    manga: manga,
  );
  if (!context.mounted) return;
  // Source covers often need the source's headers, so keep a copy here the
  // series page can show, then show it there.
  unawaited(
    keepLocalSourceCover(services, seriesId, manga, replace: false).then((_) {
      if (container.read(localLibraryActiveProvider)) {
        container.invalidate(mangaWithIdProvider(mangaId: mangaId));
      }
    }),
  );
  // The same series page as Server mode.
  await MangaRoute(mangaId: mangaId).push<void>(context);
}

/// Queues the numbered chapter [ref] for saving on this device, finding its
/// source listing when the screen that numbered it did not have one.
Future<void> enqueueLocalChapterRef(
  LocalCollectionServices services,
  LocalChapterRef ref,
) async {
  if ((ref.extension, ref.manga, ref.chapter) case (
    final extension?,
    final manga?,
    final chapter?,
  )) {
    return enqueueLocalChapterDownload(
      services,
      extension,
      manga,
      ref.seriesId,
      chapter,
    );
  }
  final series = await services.catalog.find(ref.seriesId);
  if (series == null) throw StateError('The series is no longer here.');
  if (series.chapters.any((chapter) => chapter.id == ref.chapterId)) return;
  final reference = localSeriesReference(series);
  if (reference == null) throw StateError('The source is unavailable.');
  final selection = await services.sources.resolveSeries(
    reference,
    series.title,
  );
  final id = selection.extension.id;
  LocalSourceChapter? find(List<LocalSourceChapter>? listed) =>
      listed?.where((item) => item.id == ref.chapterId).firstOrNull;
  // The saved list first: a long one takes the site half a minute.
  final chapter =
      find(await services.sources.savedChapters(id, selection.manga)) ??
      find(await services.sources.chapters(id, selection.manga));
  if (chapter == null) throw StateError('The chapter is no longer listed.');
  await enqueueLocalChapterDownload(
    services,
    selection.extension,
    selection.manga,
    series.id,
    chapter,
  );
}

/// Queues every chapter of [series] not yet saved on this device; returns
/// how many were queued.
Future<int> enqueueLocalSeriesDownloads(
  LocalCollectionServices services,
  LocalSeries series,
) async {
  final reference = localSeriesReference(series);
  if (reference == null) throw StateError('The source is unavailable.');
  final selection = await services.sources.resolveSeries(
    reference,
    series.title,
  );
  final saved = {for (final chapter in series.chapters) chapter.id};
  final available = await services.sources.chapters(
    selection.extension.id,
    selection.manga,
  );
  // Oldest first, as chapters are read.
  final ordered = selection.extension.chaptersNewestFirst
      ? available.reversed
      : available;
  var queued = 0;
  for (final chapter in ordered) {
    if (saved.contains(chapter.id)) continue;
    await enqueueLocalChapterDownload(
      services,
      selection.extension,
      selection.manga,
      series.id,
      chapter,
    );
    queued++;
  }
  return queued;
}

/// Queues [chapter] of [manga] for saving on this device.
Future<void> enqueueLocalChapterDownload(
  LocalCollectionServices services,
  LocalExtension extension,
  LocalSourceManga manga,
  String seriesId,
  LocalSourceChapter chapter,
) async {
  final locator = chapter.runtimeLocator;
  final pages = locator == null
      ? await services.sources.pages(extension.id, chapter)
      : const <Uri>[];
  await services.downloads.enqueue(
    LocalDownloadRequest(
      seriesId: seriesId,
      title: manga.title,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      source: services.sources.seriesReference(
        manga,
        sourceName: extension.name,
      ),
      pages: pages,
      runtimeChapter: locator == null
          ? null
          : (sourceId: extension.id, locator: locator),
    ),
  );
}
