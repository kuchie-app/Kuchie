import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:http/http.dart' as http;

import 'local_catalog.dart';
import 'local_collection_services.dart';
import 'local_library_bridge.dart';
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
  final url = manga.cover;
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
    return await catalog.saveSourceCover(seriesId, response.bodyBytes);
  } on Exception {
    // History falls back to the source cover link and the placeholder.
    return false;
  }
}

/// Asks the source for [book]'s details and keeps its genres and cover. An
/// unchanged cover is fetched again only when [sameCover] is set. The old
/// cover stays when the new one can't be fetched. True when a cover was kept.
Future<bool> refreshLocalDetails(
  LocalCollectionServices services,
  LocalSeries book,
  LocalExtension extension,
  LocalSourceManga manga, {
  bool sameCover = false,
}) async {
  final details = await services.sources.mangaDetails(extension.id, manga);
  unawaited(services.sources.saveDetails(book.id, details));
  final known = book.source?.cover;
  final kept =
      (sameCover ||
          details.cover != known ||
          services.catalog.keptCover(book.id) == null) &&
      await keepLocalSourceCover(services, book.id, details);
  final fresh = services.sources.seriesReference(details);
  final cover = kept ? fresh.cover : known;
  if (cover != known || !listEquals(fresh.genres, book.source?.genres)) {
    await services.catalog.setSourceDetails(
      book.id,
      cover: cover,
      genres: fresh.genres,
    );
  }
  return kept;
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
      final reference = localSeriesReference(book);
      if (reference == null) continue;
      try {
        final found = await services.sources.resolveSeries(
          reference,
          book.title,
        );
        var manga = found.manga;
        if (manga.cover == null) {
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

/// A series whose cover wasn't found is asked again after this long, not
/// at every launch: a large library kept the extension runtime busy for
/// the whole session, while the reader waited on it.
const localCoverRetry = Duration(days: 3);

/// Most series asked for a cover per launch.
const localCoversPerLaunch = 150;

/// Of [missing], the series to ask this launch: those not asked within
/// [localCoverRetry], longest-waiting first, at most [localCoversPerLaunch].
/// Notes them as asked in [attempts].
Future<List<LocalSeries>> localCoversToAsk(
  List<LocalSeries> missing,
  File attempts, {
  DateTime? now,
}) async {
  final at = now ?? DateTime.now();
  var asked = <String, int>{};
  try {
    asked = Map<String, int>.from(
      jsonDecode(await attempts.readAsString()) as Map,
    );
  } on Object {
    // Never asked yet, or unreadable: every series is due.
  }
  final due = at.subtract(localCoverRetry).millisecondsSinceEpoch;
  String key(LocalSeries book) => '${localLibraryId(book.id)}';
  final chosen = [
    for (final book in missing)
      if ((asked[key(book)] ?? 0) <= due) book,
  ]..sort((a, b) => (asked[key(a)] ?? 0).compareTo(asked[key(b)] ?? 0));
  final batch = chosen.take(localCoversPerLaunch).toList();
  // Only series still missing are worth remembering.
  final keep = {for (final book in missing) key(book)};
  asked.removeWhere((id, _) => !keep.contains(id));
  for (final book in batch) {
    asked[key(book)] = at.millisecondsSinceEpoch;
  }
  try {
    await attempts.parent.create(recursive: true);
    await attempts.writeAsString(jsonEncode(asked));
  } on Object {
    // Asked again next launch.
  }
  return batch;
}
