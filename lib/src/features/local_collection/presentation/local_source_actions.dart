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

/// Queues the numbered chapters [refs] for saving on this device, finding
/// the source listing of those the screen that numbered them did not have.
/// Returns how many could not be queued.
Future<int> enqueueLocalChapterRefs(
  LocalCollectionServices services,
  Iterable<LocalChapterRef> refs,
) async {
  final listed = <LocalListedChapter>[];
  final unlisted = <String, List<LocalChapterRef>>{};
  for (final ref in refs) {
    if ((ref.extension, ref.manga, ref.chapter) case (
      final extension?,
      final manga?,
      final chapter?,
    )) {
      listed.add((
        extension: extension,
        manga: manga,
        seriesId: ref.seriesId,
        chapter: chapter,
      ));
    } else {
      (unlisted[ref.seriesId] ??= []).add(ref);
    }
  }
  var failed = await enqueueLocalChapters(services, listed);
  // Each series is looked up once, however many of its chapters are asked.
  for (final MapEntry(key: seriesId, value: refs) in unlisted.entries) {
    try {
      failed += await _enqueueUnlisted(services, seriesId, {
        for (final ref in refs) ref.chapterId,
      });
    } catch (_) {
      failed += refs.length;
    }
  }
  return failed;
}

Future<int> _enqueueUnlisted(
  LocalCollectionServices services,
  String seriesId,
  Set<String> chapterIds,
) async {
  final series = await services.catalog.find(seriesId);
  if (series == null) throw StateError('The series is no longer here.');
  final saved = {for (final chapter in series.chapters) chapter.id};
  final wanted = chapterIds.difference(saved);
  if (wanted.isEmpty) return 0;
  final reference = localSeriesReference(series);
  if (reference == null) throw StateError('The source is unavailable.');
  final selection = await services.sources.resolveSeries(
    reference,
    series.title,
  );
  final id = selection.extension.id;
  final found = <String, LocalSourceChapter>{};
  void look(List<LocalSourceChapter>? chapters) {
    for (final chapter in chapters ?? const <LocalSourceChapter>[]) {
      if (wanted.contains(chapter.id)) {
        found.putIfAbsent(chapter.id, () => chapter);
      }
    }
  }

  // The saved list first: a long one takes the site half a minute.
  look(await services.sources.savedChapters(id, selection.manga));
  if (found.length < wanted.length) {
    try {
      look(await services.sources.chapters(id, selection.manga));
    } catch (_) {
      if (found.isEmpty) rethrow;
    }
  }
  return wanted.length -
      found.length +
      await enqueueLocalChapters(services, [
        for (final chapterId in wanted)
          if (found[chapterId] case final chapter?)
            (
              extension: selection.extension,
              manga: selection.manga,
              seriesId: series.id,
              chapter: chapter,
            ),
      ]);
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
  final wanted = <LocalListedChapter>[
    for (final chapter in ordered)
      if (!saved.contains(chapter.id))
        (
          extension: selection.extension,
          manga: selection.manga,
          seriesId: series.id,
          chapter: chapter,
        ),
  ];
  final failed = await enqueueLocalChapters(services, wanted);
  if (failed > 0) throw StateError('$failed chapters could not be queued.');
  return wanted.length;
}

/// A chapter with the listing its source gave it.
typedef LocalListedChapter = ({
  LocalExtension extension,
  LocalSourceManga manga,
  String seriesId,
  LocalSourceChapter chapter,
});

/// Queues [chapters] for saving on this device, all at once; returns how
/// many could not be.
Future<int> enqueueLocalChapters(
  LocalCollectionServices services,
  List<LocalListedChapter> chapters,
) async {
  LocalDownloadRequest request(
    LocalListedChapter item, {
    List<Uri> pages = const [],
  }) => LocalDownloadRequest(
    seriesId: item.seriesId,
    title: item.manga.title,
    chapterId: item.chapter.id,
    chapterTitle: item.chapter.title,
    source: services.sources.seriesReference(
      item.manga,
      sourceName: item.extension.name,
    ),
    pages: pages,
    runtimeChapter: switch (item.chapter.runtimeLocator) {
      final locator? => (sourceId: item.extension.id, locator: locator),
      null => null,
    },
  );

  var failed = 0;
  final ready = [
    for (final item in chapters)
      if (item.chapter.runtimeLocator != null) request(item),
  ];
  try {
    await services.downloads.enqueueAll(ready);
  } catch (_) {
    failed += ready.length;
  }
  // These sources give a chapter's pages before it can wait in the queue.
  for (final item in chapters) {
    if (item.chapter.runtimeLocator != null) continue;
    try {
      await services.downloads.enqueue(
        request(
          item,
          pages: await services.sources.pages(item.extension.id, item.chapter),
        ),
      );
    } catch (_) {
      failed++;
    }
  }
  return failed;
}
