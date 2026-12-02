import 'dart:async';

import 'package:http/http.dart' as http;

import 'local_catalog.dart';
import 'local_collection_services.dart';
import 'local_sources.dart';

/// Saves the source's cover for History and the library while the runtime
/// that serves it is running. Proxied covers stop loading after a restart.
/// True once a cover is kept.
Future<bool> keepLocalSourceCover(
  LocalCollectionServices services,
  String seriesId,
  LocalSourceManga manga, {
  bool replace = true,
}) async {
  final url = manga.cover ?? manga.coverFallback;
  if (url == null) return false;
  final catalog = services.catalog;
  try {
    if (!replace && await catalog.keptCoverIsImage(seriesId)) return true;
    final response = await http
        .get(url, headers: manga.coverHeaders)
        .timeout(const Duration(seconds: 20));
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 ||
        type.startsWith('text/') ||
        type.contains('json')) {
      return false;
    }
    await catalog.saveSourceCover(seriesId, response.bodyBytes);
    return catalog.keptCover(seriesId) != null;
  } on Exception {
    // History falls back to the source cover link and the placeholder.
    return false;
  }
}

/// Library series without a usable cover: none was ever kept (series that
/// came from a backup or a server that couldn't fetch it), or a page was
/// kept instead of an image.
Future<List<LocalSeries>> localSeriesMissingCovers(LocalCatalog catalog) async {
  await catalog.loadKeptCovers();
  final missing = <LocalSeries>[];
  for (final series in await catalog.list()) {
    if (!series.inLibrary || series.customCover != null) continue;
    if (series.source == null) continue;
    if (catalog.keptCover(series.id) == null) {
      missing.add(series);
    } else if (!await catalog.keptCoverIsImage(series.id)) {
      await catalog.removeSourceCover(series.id);
      missing.add(series);
    }
  }
  return missing;
}

/// Asks each series' source for its cover and keeps it, [parallel] at a
/// time; returns how many were kept. Series whose extension isn't here, or
/// whose source doesn't answer, keep their placeholder until next time.
Future<int> fillMissingLocalCovers(
  LocalCollectionServices services,
  List<LocalSeries> series, {
  int parallel = 2,
  bool Function()? stopped,
}) async {
  var next = 0;
  var kept = 0;
  Future<void> worker() async {
    while (next < series.length && !(stopped?.call() ?? false)) {
      final book = series[next++];
      final reference = localSeriesReference(services.sources, book);
      if (reference == null) continue;
      try {
        final found = await services.sources.resolveSeries(
          reference,
          book.title,
        );
        var manga = found.manga;
        if (manga.cover == null && manga.coverFallback == null) {
          manga = await services.sources.mangaDetails(
            found.extension.id,
            manga,
          );
        }
        if (await keepLocalSourceCover(services, book.id, manga)) kept++;
      } on Object {
        // The extension is missing or the site is down; try another launch.
      }
    }
  }

  await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
  return kept;
}
