// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

import '../../manga_book/domain/manga/manga_edits.dart';
import '../../settings/data/backup/mihon_backup_codec.dart';
import '../../sync/data/suwayomi/suwayomi_identity.dart';
import 'local_catalog.dart';
import 'local_collection_services.dart';
import 'local_sources.dart';

// The Local collection as a Mihon backup, and a Mihon backup merged into it.
// Kuchie ids are the SHA-256 of Mihon's URLs, so the two map without a
// lookup; a source this iPhone lacks becomes a placeholder that turns into
// the regular series once its extension is installed.

/// An installed Mihon source, by what Kuchie calls it.
typedef LocalMihonSource = ({String localId, String name, Uri origin});

/// A chapter as its source lists it, with the URL Mihon keys it by.
typedef LocalMihonChapterRef = ({
  String id,
  String url,
  String name,
  String? scanlator,
  double? number,
  DateTime? uploadDate,
});

/// What a Mihon backup needs from the extensions on this iPhone.
abstract interface class LocalMihonSources {
  /// Enabled Mihon sources, by Mihon source id.
  Future<Map<int, LocalMihonSource>> installed();

  /// The chapters of [series]: the list last fetched, or with [fetch] the
  /// source's own. Null when there is none.
  Future<List<LocalMihonChapterRef>?> chapters(
    LocalMihonSeries series, {
    required bool fetch,
  });
}

class LocalSourcesForMihon implements LocalMihonSources {
  LocalSourcesForMihon(this._sources);

  final LocalSources _sources;
  Future<List<LocalExtension>>? _enabled;

  Future<List<LocalExtension>> _list() => _enabled ??= _sources.sources().then(
    (all) => [
      for (final source in all)
        if (source.enabled) source,
    ],
  );

  @override
  Future<Map<int, LocalMihonSource>> installed() async => {
    for (final source in await _list())
      ?int.tryParse(suwayomiSourceIdOf(source.id) ?? ''): (
        localId: source.id,
        name: source.name,
        origin: source.catalogOrigin,
      ),
  };

  @override
  Future<List<LocalMihonChapterRef>?> chapters(
    LocalMihonSeries series, {
    required bool fetch,
  }) async {
    final reference = series.source;
    if (reference == null) return null;
    final extension = (await _list())
        .where((source) => source.id == reference.sourceId)
        .firstOrNull;
    if (extension == null) return null;
    try {
      final manga = _sources
          .restoreSeries(extension, reference, series.title)
          .manga;
      final listed = fetch
          ? await _sources
                .chapters(extension.id, manga)
                .timeout(const Duration(seconds: 60))
          : await _sources.savedChaptersOf(extension, manga);
      if (listed == null) return null;
      return [
        for (final chapter in listed)
          if (chapter.runtimeLocator case final locator?)
            mihonChapterRef(
              id: chapter.id,
              locator: locator,
              title: chapter.title,
              number: chapter.number,
              uploadDate: chapter.uploadDate,
            ),
      ];
    } on Object {
      return null;
    }
  }
}

const _chapterMarker = '|kuchie-chapter|';

/// A runtime chapter locator as Mihon keeps the chapter: its URL, and the
/// name and scanlator Kuchie keeps after it.
LocalMihonChapterRef mihonChapterRef({
  required String id,
  required String locator,
  required String title,
  double? number,
  DateTime? uploadDate,
}) {
  var fields = const <String, Object?>{};
  final marker = locator.lastIndexOf(_chapterMarker);
  if (marker >= 0) {
    try {
      final decoded = jsonDecode(
        utf8.decode(
          base64Url.decode(
            base64Url.normalize(
              locator.substring(marker + _chapterMarker.length),
            ),
          ),
        ),
      );
      if (decoded is Map<String, Object?>) fields = decoded;
    } on FormatException {
      // The URL alone still finds the chapter.
    }
  }
  final name = fields['name'];
  final scanlator = fields['scanlator'];
  return (
    id: id,
    url: stableLocator(locator),
    name: name is String && name.isNotEmpty ? name : title,
    scanlator: scanlator is String && scanlator.isNotEmpty ? scanlator : null,
    number: number,
    uploadDate: uploadDate,
  );
}

/// A Mihon backup of the Local collection, and what didn't fit in it.
class LocalMihonExport {
  const LocalMihonExport({
    required this.bytes,
    required this.manga,
    required this.skipped,
    required this.chaptersWithoutLink,
  });

  final Uint8List bytes;
  final int manga;

  /// Library series Mihon has no source for: imported files and Kuchie's
  /// own repository.
  final int skipped;

  /// Read or bookmarked chapters whose URL no list here had.
  final int chaptersWithoutLink;
}

/// The Mihon source id and manga URL of [source], or null when Mihon has no
/// source for it.
({int sourceId, String url})? mihonKeyOf(LocalSeriesSource? source) {
  if (source == null) return null;
  if (source.sourceId == serverOnlySourceId) {
    final (:sourceId, :url) = parseServerOnlyLocator(source.locator);
    final id = int.tryParse(sourceId ?? '');
    return id == null || url.isEmpty ? null : (sourceId: id, url: url);
  }
  final key = suwayomiKeyOf(
    sourceId: source.sourceId,
    mangaId: source.mangaId,
    locator: source.locator,
  );
  final id = int.tryParse(key?.sourceId ?? '');
  return id == null || key!.url.isEmpty ? null : (sourceId: id, url: key.url);
}

const _mihonStatus = {
  'ONGOING': 1,
  'COMPLETED': 2,
  'LICENSED': 3,
  'PUBLISHING_FINISHED': 4,
  'CANCELLED': 5,
  'ON_HIATUS': 6,
};

/// Builds the Mihon backup. Chapter URLs come from what a Mihon import
/// kept, then the lists kept here; only series still missing some are asked
/// of their source, one at a time, with [onProgress] counting them, until
/// [stopped] says so: [LocalMihonStopped] then ends it without a backup.
/// Categories keep [categoryOrder], the order the reader dragged them into;
/// the rest follow by name, as the Library shows them.
Future<LocalMihonExport> exportLocalMihon(
  LocalCatalog catalog,
  LocalMihonSources sources, {
  void Function(int done, int total)? onProgress,
  bool Function()? stopped,
  List<String> categoryOrder = const [],
  DateTime? now,
}) async {
  final snapshot = await catalog.mihonSnapshot();
  final installed = await sources.installed();
  final names = {
    for (final MapEntry(key: id, value: source) in installed.entries)
      source.localId: (id: id, name: source.name),
  };
  final known = snapshot.categories.toSet();
  final ordered = [
    for (final name in categoryOrder)
      if (known.contains(name)) name,
    for (final name in snapshot.categories)
      if (!categoryOrder.contains(name)) name,
  ];
  final orders = {for (final (index, name) in ordered.indexed) name: index + 1};
  final exported = <(LocalMihonSeries, ({int sourceId, String url}))>[];
  var skipped = 0;
  for (final series in snapshot.series) {
    final key = mihonKeyOf(series.source);
    if (key == null) {
      if (series.inLibrary) skipped++;
      continue;
    }
    exported.add((series, key));
  }

  bool marked(LocalMihonChapter state) =>
      state.read || state.bookmarked || state.lastReadAt != null;
  bool covers(List<LocalMihonChapterRef>? refs, LocalMihonSeries series) {
    if (refs == null) return false;
    final ids = {for (final ref in refs) ref.id};
    return series.chapters.entries.every(
      (entry) => !marked(entry.value) || ids.contains(entry.key),
    );
  }

  // What a Mihon import named fills in what no list has, so a backup
  // needn't ask the source again, or can't: its extension isn't here.
  List<LocalMihonChapterRef>? withKept(
    List<LocalMihonChapterRef>? listed,
    LocalMihonSeries series,
  ) {
    if (series.links.isEmpty) return listed;
    final ids = {for (final ref in listed ?? const []) ref.id};
    final kept = <LocalMihonChapterRef>[
      for (final MapEntry(key: id, value: link) in series.links.entries)
        if (!ids.contains(id))
          (
            id: id,
            url: link.url,
            name: link.name,
            scanlator: link.scanlator,
            number: link.number,
            uploadDate: null,
          ),
    ]..sort((a, b) => (b.number ?? -1).compareTo(a.number ?? -1));
    return [...?listed, ...kept];
  }

  final lists = <String, List<LocalMihonChapterRef>?>{};
  final toFetch = <LocalMihonSeries>[];
  for (final (series, _) in exported) {
    if (!series.chapters.values.any(marked)) continue;
    // What an import kept is enough when it names every marked chapter, and
    // reading each series' saved list is slow in a library of hundreds.
    final kept = withKept(null, series);
    if (covers(kept, series)) {
      lists[series.id] = kept;
      continue;
    }
    final saved = withKept(
      await sources.chapters(series, fetch: false),
      series,
    );
    lists[series.id] = saved;
    if (!covers(saved, series) && names.containsKey(series.source?.sourceId)) {
      toFetch.add(series);
    }
  }
  onProgress?.call(0, toFetch.length);
  for (final (index, series) in toFetch.indexed) {
    if (stopped?.call() ?? false) throw const LocalMihonStopped();
    final fetched = await sources.chapters(series, fetch: true);
    if (fetched != null) lists[series.id] = withKept(fetched, series);
    onProgress?.call(index + 1, toFetch.length);
  }
  if (stopped?.call() ?? false) throw const LocalMihonStopped();

  final addedAt = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final usedSources = <int, String>{};
  var withoutLink = 0;
  final manga = <MihonManga>[];
  for (final (series, key) in exported) {
    final source = series.source!;
    usedSources.putIfAbsent(
      key.sourceId,
      () => names[source.sourceId]?.name ?? source.sourceName ?? '',
    );
    final edits = series.meta.edits;
    final hidden = {
      for (final genre
          in decodeTagList(edits[MangaEditKey.hiddenGenres.key]) ?? const [])
        genre.toLowerCase(),
    };
    final genres = <String>[];
    final seen = <String>{};
    for (final genre in [...source.genres, ...series.meta.tags]) {
      final lower = genre.toLowerCase();
      if (hidden.contains(lower) || !seen.add(lower)) continue;
      genres.add(genre);
    }

    final refs = lists[series.id] ?? const <LocalMihonChapterRef>[];
    final listed = {for (final ref in refs) ref.id};
    withoutLink += series.chapters.entries
        .where((entry) => marked(entry.value) && !listed.contains(entry.key))
        .length;
    final chapters = <MihonChapter>[];
    final history = <MihonHistory>[];
    for (final (order, ref) in refs.indexed) {
      final state = series.chapters[ref.id];
      chapters.add(
        MihonChapter(
          url: ref.url,
          name: ref.name,
          scanlator: ref.scanlator,
          read: state?.read ?? false,
          bookmark: state?.bookmarked ?? false,
          lastPageRead: state?.progress ?? 0,
          dateFetch: addedAt,
          dateUpload: ref.uploadDate?.millisecondsSinceEpoch ?? 0,
          chapterNumber: ref.number ?? -1,
          sourceOrder: order,
        ),
      );
      if (state?.lastReadAt case final lastRead?) {
        history.add(MihonHistory(url: ref.url, lastRead: lastRead));
      }
    }
    final title = edits[MangaEditKey.title.key];
    manga.add(
      MihonManga(
        source: key.sourceId,
        url: key.url,
        title: title == null || title.trim().isEmpty ? series.title : title,
        author: edits[MangaEditKey.author.key],
        artist: edits[MangaEditKey.artist.key],
        description: edits[MangaEditKey.description.key],
        status: _mihonStatus[edits[MangaEditKey.status.key]] ?? 0,
        genre: genres,
        thumbnailUrl: source.cover?.toString(),
        dateAdded: series.inLibrary ? addedAt : 0,
        chapters: chapters,
        categories: [for (final name in series.categories) ?orders[name]],
        favorite: series.inLibrary,
        history: history,
        notes: series.meta.notes,
      ),
    );
  }
  final backup = MihonBackup(
    manga: manga,
    categories: [
      for (final MapEntry(key: name, value: order) in orders.entries)
        MihonCategory(name: name, order: order),
    ],
    sources: [
      for (final MapEntry(key: id, value: name) in usedSources.entries)
        MihonSource(sourceId: id, name: name),
    ],
  );
  return LocalMihonExport(
    bytes: await compute(encodeMihonBackupFile, backup),
    manga: manga.length,
    skipped: skipped,
    chaptersWithoutLink: withoutLink,
  );
}

/// A Mihon backup the reader stopped while its sources were asked.
class LocalMihonStopped implements Exception {
  const LocalMihonStopped();
}

/// What a Mihon import brought in.
class LocalMihonImportResult {
  const LocalMihonImportResult({
    required this.library,
    required this.added,
    required this.historyOnly,
    required this.missingSources,
    required this.waiting,
    required this.trackers,
    this.categories = const [],
  });

  /// Manga of the backup's library.
  final int library;

  /// Of [library], those new to the Library here.
  final int added;

  /// Manga outside the backup's library, brought in for History.
  final int historyOnly;

  /// Names of the sources this iPhone lacks.
  final List<String> missingSources;

  /// Series waiting for an extension from [missingSources].
  final int waiting;

  /// Trackers in the backup; Kuchie keeps none.
  final int trackers;

  /// The backup's categories, in its order.
  final List<String> categories;
}

/// Reads [bytes] as a Mihon backup, off the UI thread.
Future<MihonBackup> readMihonBackup(Uint8List bytes) =>
    compute(decodeMihonBackupFile, bytes);

/// Merges [backup] into [catalog]. See [LocalCatalog.importMihon] for what a
/// merge keeps.
Future<LocalMihonImportResult> importLocalMihon(
  LocalCatalog catalog,
  LocalMihonSources sources,
  MihonBackup backup,
) async {
  final installed = await sources.installed();
  final sourceNames = {
    for (final source in backup.sources) source.sourceId: source.name,
  };
  // Manga name their categories by order. Suwayomi lists its built-in
  // Default at order 0 beside a category of the user's there, and that one
  // is the category meant.
  final categories = <int, String>{};
  for (final category in backup.categories) {
    final name = category.name.trim();
    if (name.isEmpty) continue;
    if (category.order == 0 && name == 'Default') {
      categories.putIfAbsent(0, () => name);
    } else {
      categories[category.order] = name;
    }
  }
  final imports = <LocalMihonImport>[];
  final missing = <String>{};
  var waiting = 0, library = 0, historyOnly = 0, trackers = 0;
  for (final manga in backup.manga) {
    trackers += manga.trackingCount;
    final url = manga.url;
    if (url.isEmpty) continue;
    final history = {for (final entry in manga.history) entry.url: entry};
    final chapters = <LocalMihonImportChapter>[
      for (final chapter in manga.chapters)
        if (chapter.url.isNotEmpty &&
            (chapter.read ||
                chapter.bookmark ||
                (history[chapter.url]?.lastRead ?? 0) > 0))
          (
            id: kuchieLocatorId(chapter.url),
            title: chapter.name.trim().isEmpty ? chapter.url : chapter.name,
            read: chapter.read,
            bookmarked: chapter.bookmark,
            progress: chapter.lastPageRead.clamp(0, 1 << 31),
            lastReadAt: history[chapter.url]?.lastRead,
          ),
    ];
    if (!manga.favorite && chapters.isEmpty) continue;
    final marked = {for (final chapter in chapters) chapter.id};

    final mangaId = kuchieLocatorId(url);
    final here = installed[manga.source];
    final name = here?.name ?? _sourceName(sourceNames[manga.source], manga);
    final thumbnail = Uri.tryParse(manga.thumbnailUrl ?? '');
    final String seriesId;
    final LocalSeriesSource draft;
    if (here != null) {
      seriesId = localSeriesIdFor(
        origin: here.origin,
        sourceId: here.localId,
        mangaId: mangaId,
      );
      draft = LocalSeriesSource(
        sourceId: here.localId,
        mangaId: mangaId,
        locator: url,
        cover: thumbnail,
        genres: manga.genre,
        sourceName: name,
      );
    } else {
      final locator = serverOnlyLocator('${manga.source}', url);
      seriesId = keptServerOnlySeriesId(locator);
      draft = LocalSeriesSource(
        sourceId: serverOnlySourceId,
        mangaId: mangaId,
        locator: locator,
        cover: thumbnail,
        genres: manga.genre,
        sourceName: name,
      );
    }
    // As the catalog reads it back, which drops what it would refuse.
    final source = LocalSeriesSource.fromJson(
      jsonDecode(jsonEncode(draft.toJson())),
    );
    if (source == null) continue;
    if (here == null) {
      missing.add(name);
      waiting++;
    }
    if (manga.favorite) {
      library++;
    } else {
      historyOnly++;
    }
    imports.add(
      LocalMihonImport(
        id: seriesId,
        title: manga.title.trim().isEmpty ? url : manga.title.trim(),
        source: source,
        inLibrary: manga.favorite,
        categories: [for (final order in manga.categories) ?categories[order]],
        notes: manga.notes,
        chapters: chapters,
        links: {
          for (final chapter in manga.chapters)
            if (chapter.url.isNotEmpty &&
                marked.contains(kuchieLocatorId(chapter.url)))
              kuchieLocatorId(chapter.url): (
                url: chapter.url,
                name: chapter.name.trim().isEmpty ? chapter.url : chapter.name,
                scanlator: chapter.scanlator,
                number: chapter.chapterNumber < 0
                    ? null
                    : chapter.chapterNumber,
              ),
        },
      ),
    );
  }
  final added = await catalog.importMihon(imports);
  return LocalMihonImportResult(
    library: library,
    added: added,
    historyOnly: historyOnly,
    missingSources: missing.toList()..sort(),
    waiting: waiting,
    trackers: trackers,
    categories: [
      for (final order in categories.keys.toList()..sort()) categories[order]!,
    ],
  );
}

String _sourceName(String? name, MihonManga manga) =>
    name != null && name.trim().isNotEmpty
    ? name.trim()
    : 'Source ${manga.source}';
