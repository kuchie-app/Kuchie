import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../global_providers/global_providers.dart';
import '../../../utils/page_cache_names.dart';
import '../../../utils/webui_meta/webui_meta_codec.dart';
import '../../../utils/webui_meta/webui_settings.dart';
import '../../library/domain/category/category_model.dart';
import '../../manga_book/data/manga_book/manga_book_repository.dart';
import '../../manga_book/domain/chapter/chapter_bookmarks.dart';
import '../../manga_book/domain/chapter/chapter_model.dart';
import '../../manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import '../../manga_book/domain/chapter_batch/chapter_batch_model.dart';
import '../../manga_book/domain/chapter_page/chapter_page_model.dart';
import '../../manga_book/domain/manga/manga_edits.dart';
import '../../manga_book/domain/manga/manga_model.dart';
import '../../manga_book/domain/manga/source_group.dart';
import '../../sync/controller/server_chapter_pages.dart';
import '../../sync/controller/server_mode.dart';
import '../../sync/controller/server_only_series.dart';
import '../../sync/data/suwayomi/suwayomi_identity.dart';
import 'chapter_page_resolver.dart';
import 'files/drawn_pages.dart';
import 'files/files_beside_server.dart';
import 'files/local_document.dart';
import 'files/native_import_support.dart';
import 'local_catalog.dart';
import 'local_collection_providers.dart';
import 'local_collection_services.dart';
import 'local_cover_keeper.dart';
import 'local_history_bridge.dart';
import 'local_library_bridge.dart';
import 'local_sources.dart';
import 'local_updates_bridge.dart';

/// The series pages' repository in Local mode: the same calls the Server
/// screens make, answered by this iPhone's catalog and extensions.
class LocalMangaBookRepository extends MangaBookRepository {
  LocalMangaBookRepository(this._ref, super.client);

  final Ref _ref;

  /// Extension listings found per series, so a page asks the source once.
  final _sources =
      <String, ({LocalExtension extension, LocalSourceManga manga})>{};
  final _chapters = <String, List<LocalSourceChapter>>{};

  /// Series whose list came from the copy saved on an earlier visit, not
  /// from the source this session; the series page checks them behind it.
  final _savedListings = <int>{};

  /// Whether [mangaId]'s chapters are the saved copy, still to be checked
  /// with the source.
  bool showsSavedChapters(int mangaId) => _savedListings.contains(mangaId);

  /// Series whose source gave no answer the last time it was asked for new
  /// chapters; callers got the chapters known here instead.
  final _failedChecks = <int>{};

  /// Whether the last check of [mangaId] for new chapters failed.
  bool chapterCheckFailed(int mangaId) => _failedChecks.contains(mangaId);

  /// The cover of a series the Library already lists, without waiting: the
  /// list draws its covers itself and leaves the link out of its rows.
  String? listedCoverUrl(int mangaId) {
    final series = _ref.read(localLibraryIndexProvider).value?.series[mangaId];
    final catalog = _ref.read(localCollectionServicesProvider).value?.catalog;
    return series == null || catalog == null
        ? null
        : localSeriesCoverUrl(series, catalog.keptCover);
  }

  /// The source's full details (author, status, description), per series.
  final _details = <String, LocalSourceManga>{};

  Future<LocalSourceManga?> _fullDetails(
    LocalCollectionServices services,
    LocalSeries series,
    ({LocalExtension extension, LocalSourceManga manga}) source, {
    bool fresh = false,
  }) async {
    final known = _details[series.id];
    if (!fresh && known != null) return known;
    return _askingDetails[series.id] ??= _askDetails(services, series, source)
        .whenComplete(() {
          _askingDetails.remove(series.id);
        });
  }

  /// Details the source is being asked for, so the page and its chapter list
  /// share one request.
  final _askingDetails = <String, Future<LocalSourceManga?>>{};

  /// Series whose page opened without the source's details. An extension
  /// answers one request at a time and may take half a minute to list
  /// hundreds of chapters, so their chapters are asked for after the details.
  final _detailsFirst = <int>{};

  /// Marks the page of [mangaId] as open and still without details.
  void wantDetails(int mangaId) {
    _detailsFirst.add(mangaId);
    _detailsWanted.add(mangaId);
  }

  final _detailsWanted = <int>{};

  /// Whether a page asked for the details of [mangaId] and none came yet.
  bool wantsDetails(int mangaId) =>
      _detailsWanted.contains(mangaId) && !hasDetails(mangaId);

  Future<LocalSourceManga?> _askDetails(
    LocalCollectionServices services,
    LocalSeries series,
    ({LocalExtension extension, LocalSourceManga manga}) source,
  ) async {
    try {
      final details = _details[series.id] = await services.sources.mangaDetails(
        source.extension.id,
        source.manga,
      );
      unawaited(services.sources.saveDetails(series.id, details));
      // The Library and History show the kept copy; keep one if there's
      // none yet.
      unawaited(
        keepLocalSourceCover(services, series.id, details, replace: false),
      );
      return details;
    } on Object {
      return _details[series.id];
    }
  }

  /// Each series' page on its source's site, as its extension gives it.
  final _pages = <String, Uri>{};

  /// The page of series [mangaId] on its source's site, asked once; null when
  /// its extension isn't here or has none.
  Future<Uri?> webPage(int mangaId) async {
    final series = await _series(mangaId);
    if (series == null) return null;
    if (_pages[series.id] ?? series.source?.webUrl case final known?) {
      return known;
    }
    final services = await _services;
    final source = await _source(services, series);
    if (source == null) return null;
    try {
      final page = await services.sources.mangaPage(
        source.extension.id,
        source.manga,
      );
      if (page != null) _pages[series.id] = page;
      return page;
    } on Object {
      return null;
    }
  }

  /// Each chapter's page on its source's site, as its extension gives it.
  final _chapterPages = <int, Uri?>{};

  /// The page of chapter [chapterId] on its source's site, asked once; null
  /// when its extension isn't here or has none.
  Future<Uri?> chapterWebPage(int chapterId) async {
    if (_chapterPages.containsKey(chapterId)) return _chapterPages[chapterId];
    final ref = _registry[chapterId];
    final extension = ref?.extension;
    final chapter = ref?.chapter;
    if (extension == null || chapter == null) return null;
    try {
      final services = await _services;
      final page = await services.sources.chapterPage(extension.id, chapter);
      return _chapterPages[chapterId] = page;
    } on Object {
      return null;
    }
  }

  Future<LocalCollectionServices> get _services =>
      _ref.read(localCollectionServicesProvider.future);
  LocalChapterRegistry get _registry => _ref.read(localChapterRegistryProvider);

  /// Called once the catalog changed, so open Library screens reload.
  /// Saved reading progress waits while a reader is open (see
  /// [LocalReaderSession]).
  void _changed({bool reading = false}) {
    if (reading && LocalReaderSession._open > 0) {
      LocalReaderSession._pending = _changed;
      return;
    }
    _ref.read(localLibraryActionsProvider).changed?.call();
    _ref.invalidate(localLibraryIndexProvider);
  }

  Future<LocalSeries?> _series(int mangaId) async =>
      (await _ref.read(localLibraryIndexProvider.future)).series[mangaId] ??
      _ref.read(localBrowsedSeriesProvider)[mangaId]?.series ??
      // Read but never saved here: History still knows its source.
      (await _ref.read(localHistoryIndexProvider.future)).series[mangaId];

  /// A series read but never saved, after a restart: History still knows
  /// it, though it is neither in the library nor browsed this time.
  Future<LocalSeries?> _readSeries(String seriesId) async => (await _ref.read(
    localHistoryIndexProvider.future,
  )).series[localLibraryId(seriesId)];

  /// The series' extension listing; null offline or when it isn't here.
  Future<({LocalExtension extension, LocalSourceManga manga})?> _source(
    LocalCollectionServices services,
    LocalSeries series, {
    bool fresh = false,
  }) async {
    final known =
        _sources[series.id] ??
        switch (_ref.read(localBrowsedSeriesProvider)[localLibraryId(
          series.id,
        )]) {
          final browsed? => (
            extension: browsed.extension,
            manga: browsed.manga,
          ),
          null => null,
        };
    if (!fresh && known != null) return known;
    final reference = localSeriesReference(series);
    if (reference == null) return null;
    try {
      final found = await services.sources.resolveSeries(
        reference,
        series.title,
      );
      return _sources[series.id] = (
        extension: found.extension,
        manga: found.manga,
      );
    } on Object {
      return _sources[series.id];
    }
  }

  /// The name of the extension series [mangaId] needs and this device lacks,
  /// so its page can say why there are no chapters; null when it has it.
  Future<String?> missingExtension(int mangaId) async {
    final reference = (await _series(mangaId))?.source;
    if (reference == null) return null;
    // A "Needs server" title keeps the server's number for its source.
    final serverSource = parseServerOnlyLocator(reference.locator).sourceId;
    for (final installed in await (await _services).sources.sources()) {
      if (installed.id == reference.sourceId ||
          (serverSource != null &&
              suwayomiSourceIdOf(installed.id) == serverSource)) {
        return null;
      }
    }
    return reference.sourceName;
  }

  /// Whether [mangaId] was imported from the reader's own files.
  Future<bool> isFile(int mangaId) async =>
      (await _series(mangaId))?.isFile ?? false;

  /// How many chapters of [mangaId] are marked read, so a page whose
  /// extension is missing can say that progress is kept.
  Future<int> keptReads(int mangaId) async {
    final series = await _series(mangaId);
    if (series == null) return 0;
    final marks = await (await _services).catalog.chapterMarks(series.id);
    return marks.values.where((mark) => mark.read).length;
  }

  /// Whether only the sync server reads [mangaId]: no extension here has its
  /// source, so its chapters come from the server.
  Future<bool> readByServerOnly(int mangaId) async {
    final series = await _series(mangaId);
    return series != null && isServerOnlySeriesId(series.id);
  }

  // Per-series preferences the Server screens keep as manga meta (sort,
  // reader mode, scanlators), kept on this iPhone.
  String _metaKey(String seriesId) => 'local.mangaMeta.$seriesId';

  Map<String, String> _meta(String seriesId) {
    final raw = _ref
        .read(sharedPreferencesProvider)
        .getString(_metaKey(seriesId));
    if (raw == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } on Object {
      return {};
    }
  }

  Future<void> _writeMeta(String seriesId, Map<String, String> meta) => _ref
      .read(sharedPreferencesProvider)
      .setString(_metaKey(seriesId), jsonEncode(meta));

  @override
  Future<MangaDto?> getManga({required int mangaId}) async {
    final series = await _series(mangaId);
    if (series == null) return null;
    final services = await _services;
    final details = await services.catalog.libraryDetailsOf(series.id);
    // The page shows what this iPhone knows at once, the details saved on an
    // earlier visit too; the source's own follow when it answers.
    final source = _sources[series.id] ?? _browsed(series.id);
    final full = _details[series.id];
    final saved = full == null
        ? await services.sources.savedDetails(series.id)
        : null;
    final json = localMangaJson(
      series,
      id: mangaId,
      categoryIds: [
        for (final name in series.categories) localCategoryId(name),
      ],
      details: details,
      extension: source?.extension,
    );
    final manga = full ?? source?.manga;
    json
      ..['realUrl'] ??= _pages[series.id]?.toString()
      ..['author'] = saved?.author ?? manga?.author
      ..['artist'] = saved?.artist ?? manga?.artist
      ..['description'] = saved?.description ?? manga?.description
      ..['genre'] =
          saved?.genres ??
          manga?.genres ??
          series.source?.genres ??
          const <String>[]
      ..['status'] = switch (saved?.status ?? manga?.status) {
        1 => 'ONGOING',
        2 => 'COMPLETED',
        3 => 'LICENSED',
        _ => 'UNKNOWN',
      }
      ..['thumbnailUrl'] =
          localSeriesCoverUrl(series, services.catalog.keptCover) ??
          // Opened from Browse: the listing's cover, which may be http.
          manga?.cover?.toString();
    (json['user'] as Map<String, dynamic>)['inLibrary'] = series.inLibrary;
    // Per-series preferences, after rating and tags.
    final meta = json['meta'] as List<dynamic>;
    for (final MapEntry(:key, :value) in _meta(series.id).entries) {
      if (key == webUiKey('notes')) continue;
      meta.add({'__typename': 'MangaMetaType', 'key': key, 'value': value});
    }
    // Notes only for the series page: the library list stays light.
    final notes = (await services.catalog.seriesMeta(series.id)).notes;
    if (notes.isNotEmpty) {
      meta.add({
        '__typename': 'MangaMetaType',
        'key': webUiKey('notes'),
        'value': notes,
      });
    }
    return MangaDto.fromJson(json);
  }

  ({LocalExtension extension, LocalSourceManga manga})? _browsed(
    String seriesId,
  ) =>
      switch (_ref.read(localBrowsedSeriesProvider)[localLibraryId(seriesId)]) {
        final browsed? => (extension: browsed.extension, manga: browsed.manga),
        null => null,
      };

  /// Whether the source's details of series [mangaId] are known.
  bool hasDetails(int mangaId) => _detailsById.contains(mangaId);
  final _detailsById = <int>{};

  /// Asks the source for the series' details; true once they're known. The
  /// series page shows what this iPhone knows meanwhile.
  Future<bool> loadDetails(int mangaId) async {
    final series = await _series(mangaId);
    if (series == null) return false;
    final services = await _services;
    // From Files: there is no source to ask.
    if (localSeriesReference(series) == null && _browsed(series.id) == null) {
      return false;
    }
    // Right after launch the extension runtime may still be starting.
    for (final wait in const [
      Duration.zero,
      Duration(seconds: 2),
      Duration(seconds: 5),
    ]) {
      await Future<void>.delayed(wait);
      final source = await _source(services, series);
      if (source == null) continue;
      // Known before WebView is tapped; nothing is asked of the site.
      unawaited(webPage(mangaId));
      if (await _fullDetails(services, series, source) == null) continue;
      _detailsById.add(mangaId);
      return true;
    }
    return false;
  }

  Future<List<ChapterDto>> _chapterList(
    int mangaId, {
    bool fresh = false,
    bool knownOnly = false,
  }) async {
    final series = await _series(mangaId);
    if (series == null) return const [];
    final services = await _services;
    final marks = await services.catalog.chapterMarks(series.id);
    final bookmarkPages = await services.catalog.bookmarkPages(series.id);
    final online = await services.catalog.remoteReads(series.id);
    final saved = {for (final chapter in series.chapters) chapter.id: chapter};
    final source = await _source(services, series, fresh: fresh);
    // Chapters that are only on this device have no source to ask.
    var failed = source == null && localSeriesReference(series) != null;
    List<LocalSourceChapter>? listed = fresh ? null : _chapters[series.id];
    if (source != null && listed == null && !fresh) {
      // A series opened before shows its saved list at once; the source can
      // take seconds to list hundreds of chapters.
      final lastListing = await services.sources.savedChapters(
        source.extension.id,
        source.manga,
      );
      if (lastListing != null) {
        listed = _chapters[series.id] = lastListing;
        _savedListings.add(mangaId);
      }
    }
    if (source != null && listed == null && !knownOnly) {
      if (_detailsFirst.remove(mangaId)) {
        await _fullDetails(services, series, source);
      }
      try {
        final answer = await services.sources.chapters(
          source.extension.id,
          source.manga,
          onFreshness: (fromCache) => failed = fromCache,
        );
        final known = _chapters[series.id];
        if (answer.isEmpty && (known?.isNotEmpty ?? false)) {
          // Taken down there, or a page the extension no longer understands:
          // Mihon keeps the list and calls the check failed, too.
          failed = true;
          listed = known;
        } else {
          listed = _chapters[series.id] = answer;
          _savedListings.remove(mangaId);
        }
      } on Object {
        failed = true;
        listed = _chapters[series.id];
      }
    }
    // Oldest first, as the server orders by source order.
    final ordered = listed == null
        ? null
        : source!.extension.chaptersNewestFirst
        ? listed.reversed.toList()
        : listed;
    final rows = <ChapterDto>[];
    final registry = _registry;
    void add({
      required String chapterId,
      required String title,
      double? number,
      DateTime? uploaded,
      LocalSourceChapter? sourceChapter,
    }) {
      final kept = saved[chapterId];
      final mark = marks[chapterId];
      // A chapter both saved and read online keeps the later read, as sync does.
      var read = online[chapterId];
      final keptReadAt = kept?.lastReadAt;
      if (read != null &&
          keptReadAt != null &&
          !read.lastReadAt.isAfter(keptReadAt)) {
        read = null;
      }
      final pageCount = kept?.length ?? read?.pageCount ?? 0;
      // Without a page count a finished chapter looks part-way through a
      // re-read; getChapter still resumes at its page.
      final page = pageCount == 0 && (mark?.read ?? false)
          ? 0
          : read?.progress ?? kept?.progress ?? 0;
      final lastReadAt = read?.lastReadAt ?? keptReadAt;
      final id = registry.register((
        seriesId: series.id,
        chapterId: chapterId,
        title: title,
        extension: source?.extension,
        manga: source?.manga,
        chapter: sourceChapter,
      ));
      rows.add(
        ChapterDto.fromJson({
          '__typename': 'ChapterType',
          'chapterNumber': number ?? rows.length + 1,
          'fetchedAt': '0',
          'id': id,
          'user': {
            '__typename': 'ChapterUserType',
            'isBookmarked': mark?.bookmarked ?? kept?.bookmarked ?? false,
            'isDownloaded': kept != null,
            'isRead': mark?.read ?? false,
            'lastPageRead': page,
            'lastReadAt': '${lastReadAt?.millisecondsSinceEpoch ?? 0}',
          },
          'mangaId': mangaId,
          'name': title,
          'pageCount': pageCount,
          'realUrl': null,
          'scanlator': null,
          'sourceOrder': rows.length + 1,
          'uploadDate': '${uploaded?.millisecondsSinceEpoch ?? 0}',
          'url': chapterId,
          // Its place in the list stands in for the number it lacks.
          'meta': [
            for (final key in [
              if (number == null) unnumberedChapterMetaKey,
              if (kept?.isBook ?? false) bookChapterMetaKey,
            ])
              {'__typename': 'ChapterMetaType', 'key': key, 'value': 'true'},
            if (bookmarkPages[chapterId] case final pages?)
              {
                '__typename': 'ChapterMetaType',
                'key': bookmarkPagesMetaKey,
                'value': pages,
              },
          ],
        }),
      );
    }

    if (ordered != null) {
      for (final chapter in ordered) {
        add(
          chapterId: chapter.id,
          title: chapter.title,
          number: chapter.number,
          uploaded: chapter.uploadDate,
          sourceChapter: chapter,
        );
      }
    } else if (knownOnly
            ? null
            : await _serverOnlyChapters(series, fresh: fresh)
        case final serverOnly?) {
      // No extension here reads it: the sync server lists its chapters.
      failed = false;
      for (final chapter in serverOnly) {
        add(chapterId: chapter.id, title: chapter.title);
      }
    } else {
      failed = failed || isServerOnlySeriesId(series.id);
      // Offline or from Files: the chapters saved here.
      for (final chapter in series.chapters) {
        add(chapterId: chapter.id, title: chapter.title);
      }
    }
    if (fresh) {
      failed ? _failedChecks.add(mangaId) : _failedChecks.remove(mangaId);
    }
    return rows;
  }

  /// The chapters the sync server lists for a series no extension here
  /// reads; null for other series, or while the server can't be reached.
  Future<List<ServerOnlySeriesChapter>?> _serverOnlyChapters(
    LocalSeries series, {
    required bool fresh,
  }) async {
    if (!isServerOnlySeriesId(series.id)) return null;
    final serverOnly = _ref.read(serverOnlySeriesProvider);
    try {
      if (fresh) await serverOnly.refresh(series.id);
      return await serverOnly.chapters(series.id);
    } on Object {
      return null;
    }
  }

  @override
  Future<List<ChapterDto>?> getStoredChapterList(int mangaId) =>
      _chapterList(mangaId);

  @override
  Future<Map<int, List<ChapterDto>>> getKnownChapters(
    List<int> mangaIds,
  ) async => {
    for (final id in mangaIds) id: await _chapterList(id, knownOnly: true),
  };

  @override
  Future<List<ChapterDto>?> getChapterList(int mangaId) =>
      _chapterList(mangaId, fresh: true);

  @override
  Future<List<ChapterDto>?> getMangaAndChapterList(int mangaId) async {
    // A manual refresh asks the source for its details again too.
    final series = await _series(mangaId);
    if (series != null) _details.remove(series.id);
    return _chapterList(mangaId, fresh: true);
  }

  @override
  Future<ChapterDto?> getChapter({required int chapterId}) async {
    final ref = _registry[chapterId];
    if (ref == null) return null;
    final rows = await _chapterList(localLibraryId(ref.seriesId));
    for (final row in rows) {
      if (row.id != chapterId) continue;
      if (row.user.isDownloaded) return row;
      // Read online: the reader resumes where History left it.
      final page = await (await _services).catalog.remoteProgress(
        ref.seriesId,
        ref.chapterId,
      );
      return page <= row.user.lastPageRead
          ? row
          : row.copyWith(user: row.user.copyWith(lastPageRead: page));
    }
    return null;
  }

  /// Online chapters open in the shared reader as files fetched on demand, and
  /// stay until the app closes, so reading one again fetches nothing. Only the
  /// last ones read: see [_trimPreviews].
  final _previews = <int, ({LocalPreviewPages pages, Directory directory})>{};
  final _http = http.Client();

  Future<List<LocalSourcePage>> _onlinePages(
    LocalCollectionServices services,
    LocalSeries series,
    LocalChapterRef ref,
  ) async {
    var extension = ref.extension;
    var chapter = ref.chapter;
    if (extension == null || chapter == null) {
      final source = await _source(services, series);
      if (source != null) {
        extension = source.extension;
        LocalSourceChapter? find(List<LocalSourceChapter>? listed) =>
            listed?.where((item) => item.id == ref.chapterId).firstOrNull;
        final id = source.extension.id;
        // The saved list first: a long one takes the site half a minute.
        chapter =
            find(_chapters[series.id]) ??
            find(await services.sources.savedChapters(id, source.manga)) ??
            find(
              _chapters[series.id] = await services.sources.chapters(
                id,
                source.manga,
              ),
            );
      }
    }
    // The sync server first, then the extension here, as the Local reader.
    return ChapterPageResolver(
      sources: services.sources,
      server: _ref.read(serverChapterPagesProvider),
      serverTimeout: chapter == null
          ? const Duration(seconds: 30)
          : const Duration(seconds: 3),
    ).pages(
      seriesId: series.id,
      chapterId: ref.chapterId,
      extensionId: extension?.id,
      chapter: chapter,
    );
  }

  /// The PDFs open last, whose pages are drawn when the reader gets there:
  /// two, as going to the next chapter opens it beside the last.
  final _drawing = <String, DrawnPages>{};

  void _prepareDrawing(LocalChapter chapter, LocalDocument document) {
    if (_drawing.containsKey(chapter.id)) return;
    while (_drawing.length > 1) {
      final oldest = _drawing.remove(_drawing.keys.first)!..close();
      for (final page in oldest.pages) {
        localPagePreparers.remove(page.uri.toString());
      }
    }
    final drawn = _drawing[chapter.id] = DrawnPages(
      document: document,
      pages: chapter.pages,
      support: const NativeImportSupport(),
      password: () => NativeImportSupport.passwordOf(chapter.id),
    );
    for (final page in chapter.pages) {
      localPagePreparers[page.uri.toString()] = drawn.prepare;
    }
  }

  /// Six chapters stay whatever their length; more as long as they have few
  /// pages, about as many as fit in 200 MB.
  Future<void> _trimPreviews() async {
    int pages() => _previews.values.fold(
      0,
      (count, preview) => count + preview.pages.chapter.pages.length,
    );
    while (_previews.length > 6 && pages() > 400) {
      await _forget(_previews.keys.first);
    }
  }

  Future<void> _forget(int chapterId) async {
    final preview = _previews.remove(chapterId);
    if (preview == null) return;
    for (final page in preview.pages.chapter.pages) {
      localPagePreparers.remove(page.uri.toString());
      pageCacheNames.remove(page.uri.toString());
    }
    try {
      await preview.directory.delete(recursive: true);
    } on FileSystemException {
      // The system clears its temporary folder too.
    }
  }

  @override
  Future<ChapterPagesDto?> getChapterPages({required int chapterId}) async {
    final ref = _registry[chapterId];
    if (ref == null) return null;
    final services = await _services;
    final series =
        await services.catalog.find(ref.seriesId) ??
        _ref
            .read(localBrowsedSeriesProvider)[localLibraryId(ref.seriesId)]
            ?.series ??
        await _readSeries(ref.seriesId);
    if (series == null) return null;
    List<String> pages;
    final kept = series.chapters.where((c) => c.id == ref.chapterId);
    if (kept.isNotEmpty) {
      final chapter = kept.first;
      pages = [for (final page in chapter.pages) page.uri.toString()];
      if (chapter.document case final document?) {
        _prepareDrawing(chapter, document);
      }
    } else {
      final known = _previews[chapterId];
      final LocalPreviewPages preview;
      if (known != null) {
        preview = known.pages;
        // Read again: now the last one to go.
        _previews
          ..remove(chapterId)
          ..[chapterId] = known;
      } else {
        final online = await _onlinePages(services, series, ref);
        final directory = await Directory.systemTemp.createTemp(
          'kuchie-reader-',
        );
        preview = LocalPreviewPages(
          directory: directory,
          chapterId: ref.chapterId,
          title: ref.title,
          urls: [for (final page in online) page.url],
          headers: [for (final page in online) page.headers],
          client: _http,
          isCancelled: () => !_previews.containsKey(chapterId),
        );
        _previews[chapterId] = (pages: preview, directory: directory);
        await _trimPreviews();
      }
      pages = [for (final page in preview.chapter.pages) page.uri.toString()];
      for (final page in pages) {
        localPagePreparers[page] = preview.prepare;
      }
    }
    // Read online or downloaded, page i keeps one name: its translation is
    // found again after the temporary folder or the app's container moves.
    for (var i = 0; i < pages.length; i++) {
      pageCacheNames[pages[i]] = localPageCacheName(
        ref.seriesId,
        ref.chapterId,
        i,
      );
    }
    return ChapterPagesDto.fromJson({
      '__typename': 'FetchChapterPagesPayload',
      'chapter': {
        '__typename': 'ChapterType',
        'id': chapterId,
        'pageCount': pages.length,
      },
      'syncConflict': null,
      'pages': pages,
    });
  }

  @override
  Future<void> putChapter({
    required int chapterId,
    required ChapterChange patch,
  }) => modifyBulkChapters(ChapterBatch(ids: [chapterId], patch: patch));

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) async {
    final services = await _services;
    final patch = batch.patch;
    final bySeries = <String, List<String>>{};
    for (final id in batch.ids) {
      final ref = _registry[id];
      if (ref != null) (bySeries[ref.seriesId] ??= []).add(ref.chapterId);
    }
    for (final MapEntry(key: series, value: chapters) in bySeries.entries) {
      if (patch.isRead != null || patch.isBookmarked != null) {
        await services.catalog.setChapterMarks(
          series,
          chapters,
          read: patch.isRead,
          bookmarked: patch.isBookmarked,
        );
      }
      if (patch.lastPageRead case final page?) {
        final book =
            await services.catalog.find(series) ??
            _ref
                .read(localBrowsedSeriesProvider)[localLibraryId(series)]
                ?.series ??
            await _readSeries(series);
        final saved = {for (final c in book?.chapters ?? const []) c.id};
        for (final chapter in chapters) {
          if (saved.contains(chapter)) {
            await services.catalog.setProgress(series, chapter, page);
          } else if (book != null) {
            // Read online: History keeps it, as the Local reader did.
            await services.catalog.recordRemoteRead(
              series: book,
              chapterId: chapter,
              chapterTitle:
                  _registry[localChapterNumber(series, chapter)]?.title ??
                  chapter,
              progress: page,
              pageCount: _previews[localChapterNumber(series, chapter)]
                  ?.pages
                  .chapter
                  .pages
                  .length,
            );
          }
        }
      }
    }
    _changed(reading: patch.lastPageRead != null);
  }

  @override
  Future<Set<int>> changeBookmarks({
    required int chapterId,
    Set<int> add = const {},
    Set<int> remove = const {},
  }) async {
    final ref = _registry[chapterId];
    if (ref == null) throw StateError('No such chapter on this device.');
    final now = await (await _services).catalog.changeBookmarks(
      ref.seriesId,
      ref.chapterId,
      add: add,
      remove: remove,
    );
    _changed();
    return now;
  }

  /// They go with the chapter's bookmark here.
  @override
  Future<void> deleteBookmarkPages(List<int> chapterIds) async {}

  /// Keeps where a book was left; [finished], it is read to its end.
  Future<void> saveBookPlace(
    String seriesId,
    String chapterId, {
    required String place,
    required int percent,
    required bool finished,
  }) async {
    final catalog = (await _services).catalog;
    if (finished) {
      await catalog.setChapterMarks(seriesId, [chapterId], read: true);
    }
    await catalog.setProgress(
      seriesId,
      chapterId,
      finished ? bookProgressEnd : percent,
      place: place,
    );
    _changed(reading: true);
  }

  /// Whether the source lists [chapterId], so it can be downloaded again.
  /// False for chapters imported from Files.
  bool canDownloadAgain(int chapterId) => _registry[chapterId]?.chapter != null;

  /// Marks every chapter of [mangaId] unread, back at its first page.
  Future<void> resetReading(int mangaId) async {
    final series = await _series(mangaId);
    if (series == null) return;
    await (await _services).catalog.resetReading(series.id);
    _changed();
  }

  @override
  Future<void> deleteChapters(List<int> chapterIds) async {
    final services = await _services;
    for (final id in chapterIds) {
      final ref = _registry[id];
      if (ref == null) continue;
      await services.catalog.removeChapter(ref.seriesId, ref.chapterId);
    }
    _changed();
  }

  Future<void> _setInLibrary(int mangaId, bool inLibrary) async {
    final series = await _series(mangaId);
    if (series == null) return;
    await (await _services).catalog.setInLibrary(
      seriesId: series.id,
      title: series.title,
      inLibrary: inLibrary,
      source: series.source,
    );
    _changed();
  }

  @override
  Future<MangaDto?> addMangaToLibrary(int mangaId) async {
    await _setInLibrary(mangaId, true);
    return getManga(mangaId: mangaId);
  }

  @override
  Future<List<int>> addMangasToLibrary(List<int> mangaIds) async {
    for (final id in mangaIds) {
      await _setInLibrary(id, true);
    }
    return mangaIds;
  }

  @override
  Future<void> removeMangaFromLibrary(int mangaId) async {
    await _setInLibrary(mangaId, false);
    // Library → Remove from categories when removed, as a server does.
    final metas = await _ref.read(webUiSettingsProvider.future);
    final forget = readWebUiValue(metas, 'removeMangaFromCategories');
    if (forget != null && decodeWebUiBool(forget)) {
      await updateMangasCategories([mangaId], clearCategories: true);
    }
  }

  @override
  Future<List<CategoryDto>?> getMangaCategoryList({
    required int mangaId,
  }) async {
    final index = await _ref.read(localLibraryIndexProvider.future);
    final series = index.series[mangaId];
    if (series == null) return const [];
    return [
      for (final category in index.categories)
        if (series.categories.contains(category.name)) category,
    ];
  }

  @override
  Future<void> addMangaToCategory(int mangaId, int categoryId) =>
      updateMangasCategories([mangaId], addTo: [categoryId]);

  @override
  Future<void> removeMangaFromCategory(int mangaId, int categoryId) =>
      updateMangasCategories([mangaId], removeFrom: [categoryId]);

  @override
  Future<void> updateMangasCategories(
    List<int> mangaIds, {
    List<int> addTo = const [],
    List<int> removeFrom = const [],
    bool clearCategories = false,
  }) async {
    final index = await _ref.read(localLibraryIndexProvider.future);
    await updateLocalSeriesCategories(
      await _services,
      index,
      mangaIds,
      addTo: addTo,
      removeFrom: clearCategories
          ? [for (final category in index.categories) category.id]
          : removeFrom,
    );
    _changed();
  }

  @override
  Future<void> patchMangaMeta({
    required int mangaId,
    required String key,
    required dynamic value,
  }) async {
    final series = await _series(mangaId);
    if (series == null) return;
    final catalog = (await _services).catalog;
    final text = '$value';
    // Rating, tags and notes are the catalog's; they sync with the server.
    if (key == 'flutter_rating') {
      await catalog.setRating(series.id, int.tryParse(text) ?? 0);
    } else if (key == 'flutter_tags') {
      final decoded = jsonDecode(text);
      await catalog.setTags(series.id, [
        if (decoded is List)
          for (final tag in decoded) '$tag',
      ]);
    } else if (key == webUiKey('notes')) {
      await catalog.setNotes(series.id, text);
    } else if (key == MangaMetaKeys.customCover.key) {
      final uri = Uri.tryParse(text);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        // A cover picked online is kept like a photo, so it shows offline.
        await _setCoverFromWeb(catalog, series.id, uri);
      } else {
        await catalog.setCover(
          series.id,
          uri != null && uri.scheme == 'file' ? File(uri.toFilePath()) : null,
        );
      }
    } else if (seriesOwnMetaKeys.contains(key)) {
      final stored = await catalog.seriesMeta(series.id);
      await catalog.setEdits(series.id, {...stored.edits, key: text});
    } else {
      await _writeMeta(series.id, {..._meta(series.id), key: text});
    }
    _changed();
  }

  @override
  Future<void> deleteMangaMeta({
    required int mangaId,
    required String key,
  }) async {
    final series = await _series(mangaId);
    if (series == null) return;
    final catalog = (await _services).catalog;
    if (key == MangaMetaKeys.customCover.key || key == photoCoverMetaKey) {
      await catalog.setCover(series.id, null);
    } else if (key == 'flutter_rating') {
      await catalog.setRating(series.id, 0);
    } else if (key == 'flutter_tags') {
      await catalog.setTags(series.id, const []);
    } else if (key == webUiKey('notes')) {
      await catalog.setNotes(series.id, '');
    } else if (seriesOwnMetaKeys.contains(key)) {
      final stored = await catalog.seriesMeta(series.id);
      await catalog.setEdits(series.id, {...stored.edits}..remove(key));
    } else {
      await _writeMeta(series.id, {..._meta(series.id)}..remove(key));
    }
    _changed();
  }

  Future<void> _setCoverFromWeb(
    LocalCatalog catalog,
    String seriesId,
    Uri uri,
  ) async {
    final response = await _http.get(uri).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw HttpException('Cover download failed (${response.statusCode})');
    }
    final directory = await Directory.systemTemp.createTemp('kuchie-cover-');
    try {
      final extension = switch (uri.pathSegments.lastOrNull?.split('.')) {
        [_, ..., final ext] when ext.length <= 4 => '.$ext',
        _ => '.jpg',
      };
      final file = File('${directory.path}/cover$extension');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      await catalog.setCover(seriesId, file);
    } finally {
      await directory.delete(recursive: true);
    }
  }

  /// One catalog write for the edits, so sync records them once.
  @override
  Future<void> saveMangaMeta({
    required int mangaId,
    required Map<String, String?> values,
  }) async {
    final series = await _series(mangaId);
    if (series == null) return;
    final catalog = (await _services).catalog;
    final rest = <String, String?>{};
    Map<String, String>? edits;
    for (final MapEntry(:key, :value) in values.entries) {
      if (!seriesOwnMetaKeys.contains(key)) {
        rest[key] = value;
        continue;
      }
      edits ??= {...(await catalog.seriesMeta(series.id)).edits};
      if (value == null) {
        edits.remove(key);
      } else {
        edits[key] = value;
      }
    }
    if (edits != null) await catalog.setEdits(series.id, edits);
    for (final MapEntry(:key, :value) in rest.entries) {
      if (value == null) {
        await deleteMangaMeta(mangaId: mangaId, key: key);
      } else {
        await patchMangaMeta(mangaId: mangaId, key: key, value: value);
      }
    }
    if (edits != null) _changed();
  }

  @override
  Future<void> deleteMangaMetaKeys({
    required int mangaId,
    required List<String> keys,
  }) => saveMangaMeta(
    mangaId: mangaId,
    values: {for (final key in keys) key: null},
  );

  @override
  Future<void> clearCustomCover({required int mangaId, String? photo}) =>
      deleteMangaMeta(mangaId: mangaId, key: MangaMetaKeys.customCover.key);

  /// Local covers are one per series; a link replaced it already.
  @override
  Future<void> clearPhotoCover({required int mangaId, String? photo}) async {}

  /// Kept with the catalog, like every Local cover.
  @override
  Future<void> setCoverFromFile({
    required int mangaId,
    required File image,
    String? previousPhoto,
  }) async {
    final series = await _series(mangaId);
    if (series == null) return;
    await (await _services).catalog.setCover(series.id, image);
    _changed();
  }

  @override
  Future<void> deleteMangaMetas({
    required Iterable<int> mangaIds,
    required String key,
  }) async {
    for (final id in mangaIds) {
      await deleteMangaMeta(mangaId: id, key: key);
    }
  }
}

/// See [LocalMangaBookRepository.missingExtension]; null in Server mode.
final missingExtensionProvider = FutureProvider.autoDispose
    .family<String?, int>((ref, mangaId) async {
      // Asked again once an extension is installed.
      ref.watch(localLibraryIndexProvider);
      return ref
          .watch(mangaBookRepositoryProvider)
          .onDevice(mangaId)
          ?.missingExtension(mangaId);
    });

/// See [LocalMangaBookRepository.keptReads]; 0 in Server mode.
final keptReadsProvider = FutureProvider.autoDispose.family<int, int>((
  ref,
  mangaId,
) async {
  final repository = ref.watch(mangaBookRepositoryProvider).onDevice(mangaId);
  return repository == null ? 0 : repository.keptReads(mangaId);
});

/// A series only the sync server reads, while that server doesn't answer:
/// its chapters wait for the server, which no extension here can stand in
/// for. False in Server mode.
final chaptersNeedServerProvider = FutureProvider.autoDispose.family<bool, int>(
  (ref, mangaId) async {
    ref.watch(serverModeProvider);
    final mode = ref.read(serverModeProvider.notifier);
    final repository = ref.watch(mangaBookRepositoryProvider);
    if (repository is! LocalMangaBookRepository || !mode.wanted || !mode.away) {
      return false;
    }
    return repository.readByServerOnly(mangaId);
  },
);

/// What is kept on this device, also while a server answers for the rest.
final localFilesRepositoryProvider = Provider<LocalMangaBookRepository>(
  (ref) => LocalMangaBookRepository(ref, ref.watch(graphQlClientProvider)),
);

/// Readers open now. While one is, saved reading progress does not reload
/// the Library and the lists behind the reader: with thousands of series
/// that cost a moment after every page. They catch up once reading ends.
abstract final class LocalReaderSession {
  static var _open = 0;
  static void Function()? _pending;
  static Timer? _settle;

  static void opened() {
    _open++;
    _settle?.cancel();
  }

  static void closed() {
    if (_open > 0) _open--;
    _settle?.cancel();
    // Nothing saved while reading: nothing to catch up on.
    if (_pending == null) return;
    // Changing chapter closes one reader and opens the next right away.
    _settle = Timer(const Duration(milliseconds: 500), () {
      if (_open > 0) return;
      final pending = _pending;
      _pending = null;
      pending?.call();
    });
  }
}
