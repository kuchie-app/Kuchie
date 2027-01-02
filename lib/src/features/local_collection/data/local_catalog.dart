import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:pointycastle/digests/sha256.dart';
import 'package:uuid/uuid.dart';

import '../../../utils/discard_folder.dart';
import '../../../utils/versioned_file_image.dart';
import '../../manga_book/domain/chapter/chapter_bookmarks.dart';
import '../../manga_book/domain/manga/manga_edits.dart'
    show MangaEditKey, rightToLeftMetaKey;
import '../../sync/domain/sync_change.dart';
import '../../sync/domain/sync_records.dart'
    show ChapterState, SeriesMeta, categoryKey;
import 'files/file_kind.dart';
import 'files/file_staging.dart';
import 'files/import_support.dart';
import 'files/local_document.dart';
import 'files/stage_item.dart';
import 'local_cover_thumbnail.dart';
import 'local_library_bridge.dart' show canBeServerId, localLibraryId;
import 'shinigami_id_migration.dart';

const _maxPages = maxImportPages;
const _maxPageBytes = maxImportPageBytes;
const _maxChapterBytes = maxImportBytes;
const _maxBackupBytes = 64 * 1024 * 1024;
const _transferTimeout = Duration(seconds: 30);
const _insertChange =
    'INSERT INTO sync_changes (kind, key, op, changed_at) VALUES (?, ?, ?, ?)';
const _imageTypes = {
  'image/jpeg',
  'image/png',
  'image/gif',
  'image/webp',
  'image/bmp',
  'image/avif',
};

/// Types image hosts send for a picture without naming it. Like Mihon, the
/// page is then judged by its first bytes.
const _unnamedTypes = {
  null,
  '',
  'application/octet-stream',
  'binary/octet-stream',
  'application/binary',
};

class LocalSeriesSource {
  const LocalSeriesSource({
    required this.sourceId,
    required this.mangaId,
    required this.locator,
    this.cover,
    this.genres = const [],
    this.sourceName,
    this.webUrl,
  });

  final String sourceId;
  final String mangaId;
  final String locator;
  final Uri? cover;
  final List<String> genres;
  final String? sourceName;

  /// The series' page on its source's site, where no extension here knows it.
  final Uri? webUrl;

  static LocalSeriesSource? fromJson(Object? data) => switch (data) {
    {
      'sourceId': final String source,
      'mangaId': final String manga,
      'locator': final String locator,
    }
        when source.isNotEmpty &&
            source.length <= 160 &&
            manga.isNotEmpty &&
            manga.length <= 128 &&
            locator.isNotEmpty &&
            locator.length <= 32768 =>
      LocalSeriesSource(
        sourceId: source,
        mangaId: manga,
        locator: locator,
        cover: _safeCover((data as Map)['cover']),
        genres: _safeGenres(data['genres']),
        sourceName: _safeFormatText(data['sourceName']),
        webUrl: _safeCover(data['webUrl']),
      ),
    _ => null,
  };

  Map<String, Object> toJson({bool includeCover = true}) => {
    'sourceId': sourceId,
    'mangaId': mangaId,
    'locator': locator,
    if (includeCover && cover != null) 'cover': cover.toString(),
    if (genres.isNotEmpty) 'genres': _safeGenres(genres),
    'sourceName': ?_safeFormatText(sourceName),
    'webUrl': ?webUrl?.toString(),
  };

  static String? _safeFormatText(Object? value) =>
      value is String && value.isNotEmpty && value.length <= 256 ? value : null;

  static List<String> _safeGenres(Object? value) => value is List
      ? List.unmodifiable(value.take(128).map(_safeFormatText).nonNulls)
      : const [];

  static Uri? _safeCover(Object? value) {
    if (value is! String || value.length > 8192) return null;
    final uri = Uri.tryParse(value);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty &&
            !uri.hasFragment
        ? uri
        : null;
  }
}

class LocalSeries {
  LocalSeries({
    required this.id,
    required this.title,
    required List<LocalChapter> chapters,
    List<String> categories = const [],
    this.inLibrary = true,
    this.source,
    this.customCover,
  }) : chapters = List.unmodifiable(chapters),
       categories = List.unmodifiable(categories);

  final String id;
  final String title;
  final List<LocalChapter> chapters;
  final List<String> categories;
  final bool inLibrary;
  final LocalSeriesSource? source;

  /// Whether it was imported from the reader's own files; no source has it.
  bool get isFile => source == null;

  /// A cover the user picked; shown before the source cover and pages.
  final File? customCover;
}

/// A series' rating, tags and bookmarked chapters, for the library.
typedef LocalLibraryDetails = ({
  int rating,
  List<String> tags,

  /// The reader's edits to title, author and the like, by meta key.
  Map<String, String> edits,
  int bookmarks,
  Set<String> readChapters,
});

/// Read and bookmark state for a chapter, saved on this iPhone or not.
/// [pages] says which pages are bookmarked, as [bookmarkPagesMetaKey] has it.
typedef LocalChapterMarks = ({bool read, bool bookmarked, String? pages});

class LocalChapter {
  LocalChapter({
    required this.id,
    required this.title,
    required List<File> pages,
    this.progress = 0,
    this.bookmarked = false,
    this.lastReadAt,
    this.document,
    this.folder,
  }) : pages = List.unmodifiable(pages);

  final String id;
  final String title;

  /// Its page pictures; none for a book. A PDF's are drawn when they are
  /// needed, so these files may not be there yet.
  final List<File> pages;

  /// The last page read, or how much of a book in percent.
  final int progress;
  final bool bookmarked;
  final DateTime? lastReadAt;

  /// The file an imported book or PDF is kept as.
  final LocalDocument? document;

  /// Where it is saved; null for a chapter that isn't.
  final Directory? folder;

  bool get isBook => document?.kind.isBook ?? false;

  /// How many steps [progress] has: pages, or percents of a book.
  int get length => isBook ? bookProgressEnd + 1 : pages.length;

  /// A picture to stand in for a cover.
  File? get cover => document?.cover ?? (isBook ? null : pages.firstOrNull);
}

/// The pages drawn from the PDF kept in [storage]. The system may clear
/// them; they are drawn again.
Directory drawnPagesFolder(String storage) =>
    Directory(p.join(drawnPagesRoot(Directory.systemTemp).path, storage));

Directory drawnPagesRoot(Directory temporary) =>
    Directory(p.join(temporary.path, 'kuchie-drawn'));

/// Personal details for a series, kept even when nothing of it is saved.
class LocalSeriesMeta {
  const LocalSeriesMeta({
    this.rating = 0,
    this.notes = '',
    this.tags = const [],
    this.cover,
    this.edits = const {},
  });

  /// 0 means unrated; otherwise 1–5 stars.
  final int rating;
  final String notes;
  final List<String> tags;

  /// A cover the user picked, stored with the catalog.
  final File? cover;

  /// The reader's edits to title, author and the like, by meta key; they
  /// sync with the server like rating and tags.
  final Map<String, String> edits;
}

/// A chapter's reading state as a Mihon backup carries it. [title] is null
/// when only its marks are known here.
typedef LocalMihonChapter = ({
  String? title,
  bool read,
  bool bookmarked,
  int progress,
  int? lastReadAt,
});

/// A chapter as a Mihon backup named it, kept for the next backup.
typedef LocalMihonLink = ({
  String url,
  String name,
  String? scanlator,
  double? number,
});

/// A series a Mihon backup takes from the catalog: in the Library, or only
/// in History.
class LocalMihonSeries {
  const LocalMihonSeries({
    required this.id,
    required this.title,
    required this.inLibrary,
    this.source,
    this.categories = const [],
    this.meta = const LocalSeriesMeta(),
    this.chapters = const {},
    this.links = const {},
  });

  final String id;
  final String title;
  final bool inLibrary;

  /// Null for imported files.
  final LocalSeriesSource? source;
  final List<String> categories;
  final LocalSeriesMeta meta;

  /// By chapter id.
  final Map<String, LocalMihonChapter> chapters;

  /// Chapters a Mihon import named, by chapter id.
  final Map<String, LocalMihonLink> links;
}

/// A series to merge in from a Mihon backup, its ids already Kuchie's.
class LocalMihonImport {
  const LocalMihonImport({
    required this.id,
    required this.title,
    required this.source,
    required this.inLibrary,
    this.categories = const [],
    this.notes = '',
    this.chapters = const [],
    this.links = const {},
  });

  final String id;
  final String title;
  final LocalSeriesSource source;

  /// False for a series the backup keeps for its History only.
  final bool inLibrary;
  final List<String> categories;
  final String notes;

  final List<LocalMihonImportChapter> chapters;

  /// Chapters to keep by their Mihon URL, by chapter id, so a later backup
  /// names them without asking the source, even one that isn't here.
  final Map<String, LocalMihonLink> links;
}

typedef LocalMihonImportChapter = ({
  String id,
  String title,
  bool read,
  bool bookmarked,
  int progress,
  int? lastReadAt,
});

/// A chapter read straight from a source, kept for History without its pages.
class LocalRemoteRead {
  const LocalRemoteRead({
    required this.seriesId,
    required this.seriesTitle,
    required this.chapterId,
    required this.chapterTitle,
    required this.progress,
    required this.lastReadAt,
    this.source,
    this.pageCount,
  });

  final String seriesId;
  final String seriesTitle;
  final LocalSeriesSource? source;
  final String chapterId;
  final String chapterTitle;
  final int progress;

  /// Null for reads from before it was kept, and those sync brought here.
  final int? pageCount;
  final DateTime lastReadAt;
}

class LocalTransferCancelled implements Exception {
  const LocalTransferCancelled();
}

/// Downloads only pages requested by the reader into its temporary directory.
class LocalPreviewPages {
  LocalPreviewPages({
    required Directory directory,
    required String chapterId,
    required String title,
    required List<Uri> urls,
    required List<Map<String, String>> headers,
    required http.Client client,
    required bool Function() isCancelled,
    int progress = 0,
  }) : _urls = List.unmodifiable(urls),
       _headers = headers
           .map(Map<String, String>.unmodifiable)
           .toList(growable: false),
       _client = client,
       _isCancelled = isCancelled,
       chapter = LocalChapter(
         id: chapterId,
         title: title,
         pages: List.generate(
           urls.length,
           (index) => File(p.join(directory.path, _pageName(index, '.image'))),
         ),
         progress: progress,
       ) {
    _validatePageList(_urls);
    _validatePageHeaders(_urls, _headers);
  }

  final LocalChapter chapter;
  final List<Uri> _urls;
  final List<Map<String, String>> _headers;
  final http.Client _client;
  final bool Function() _isCancelled;
  late final _indexByUri = {
    for (final (index, page) in chapter.pages.indexed)
      page.uri.toString(): index,
  };
  final _inFlight = <String, Future<File>>{};
  int _bytes = 0;

  Future<File> prepare(String fileUri) {
    final index = _indexByUri[fileUri];
    if (index == null) {
      return Future.error(ArgumentError('Unknown preview page.'));
    }
    final file = chapter.pages[index];
    return _inFlight.putIfAbsent(file.path, () async {
      try {
        _checkCancellation(_isCancelled);
        if (await file.exists()) return file;
        await file.parent.create(recursive: true);
        final remaining = _maxChapterBytes - _bytes;
        final downloaded = await _downloadPage(
          _urls[index],
          file,
          _client,
          remaining,
          _isCancelled,
          headers: _headers[index],
        );
        _checkCancellation(_isCancelled);
        if (_bytes + downloaded > _maxChapterBytes) {
          await file.delete();
          throw const FormatException('Chapter is too large.');
        }
        _bytes += downloaded;
        return file;
      } finally {
        unawaited(_inFlight.remove(file.path));
      }
    });
  }

  Future<void> settle() => Future.wait<void>([
    for (final future in _inFlight.values)
      future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
  ]);
}

/// Runs [body] so that the catalog writes it makes stay out of the sync
/// outbox. The sync engine applies remote changes through it.
Future<T> runApplyingRemote<T>(Future<T> Function() body) =>
    runZoned(body, zoneValues: {_applyingRemote: true});

const _applyingRemote = #kuchieSyncApplying;

/// A device-owned library with no dependency on a server or authenticated session.
class LocalCatalog {
  LocalCatalog(this._root);

  final Directory _root;

  /// Whether writes add entries to the sync outbox (`sync_changes`). Set by
  /// the sync controller while a sync method is on.
  bool journalEnabled = false;

  /// Keeps reading progress out of the outbox while incognito mode is on.
  /// The reader already skips progress then; marks the reader sets by hand
  /// still sync.
  bool incognito = false;

  /// Drops what is kept elsewhere for a PDF that was deleted: its password.
  Future<void> Function(String chapterId)? onPdfRemoved;

  final _metadata = _SerialOperations();
  final _transfers = <String, _SerialOperations>{};
  late final Future<_CatalogDatabase> _database = _open();
  Directory get _pages => Directory(p.join(_root.path, 'pages'));
  Directory get _imports => Directory(p.join(_root.path, 'imports'));
  Directory get _downloads => Directory(p.join(_root.path, 'downloads'));
  Directory get _covers => Directory(p.join(_root.path, 'covers'));
  Directory get _sourceCovers =>
      Directory(p.join(_root.path, 'covers', 'source'));

  /// What Updates last listed, so it opens with that.
  File get updatesFile => File(p.join(_root.path, 'updates.json'));

  /// Where the source's own cover for [seriesId] is kept on this iPhone.
  ///
  /// Extensions that need cookies or a referrer serve covers through the
  /// runtime's loopback proxy, whose address changes every launch, so History
  /// and the library show this copy instead. The file may not exist.
  File sourceCoverFile(String seriesId) =>
      File(p.join(_sourceCovers.path, '${_hash(seriesId)}.img'));

  /// Names of the kept source covers, read once so lists never touch the
  /// disk while they build or scroll.
  Set<String>? _keptCovers;

  /// Fires when a source cover is kept, for lists to repaint; sync keeps
  /// the server's covers in the background.
  Stream<void> get keptCoverAdded => _keptCoverAdded.stream;
  final _keptCoverAdded = StreamController<void>.broadcast(sync: true);
  Future<void>? _keptCoversLoading;

  /// Reads which source covers are kept; [keptCover] answers from memory.
  Future<void> loadKeptCovers() => _keptCoversLoading ??= () async {
    final names = <String>{};
    try {
      if (await _sourceCovers.exists()) {
        await for (final entry in _sourceCovers.list()) {
          if (entry is File && entry.path.endsWith('.img')) {
            names.add(p.basename(entry.path));
          }
        }
      }
    } on FileSystemException {
      // No covers are known; History falls back to source links.
    }
    _keptCovers = {...?_keptCovers, ...names};
  }();

  /// The kept source cover of [seriesId], without disk access, or null when
  /// there is none or [loadKeptCovers] has not finished yet.
  File? keptCover(String seriesId) {
    final file = sourceCoverFile(seriesId);
    return _keptCovers?.contains(p.basename(file.path)) ?? false ? file : null;
  }

  /// Keeps [bytes] as the source cover for [seriesId], replacing any older one.
  /// The folder of source covers kept for History and the library.
  Directory get sourceCoverDirectory => _sourceCovers;

  /// Deletes every kept source cover; History and the library fall back to
  /// the source link or the first saved page.
  /// Whether the kept source cover of [seriesId] is an image file; false
  /// when it is missing or a page kept by mistake.
  Future<bool> keptCoverIsImage(String seriesId) async {
    RandomAccessFile? file;
    try {
      file = await sourceCoverFile(seriesId).open();
      return looksLikeImage(await file.read(16));
    } on FileSystemException {
      return false;
    } finally {
      await file?.close();
    }
  }

  /// Forgets the kept source cover of [seriesId].
  Future<void> removeSourceCover(String seriesId) async {
    final file = sourceCoverFile(seriesId);
    _keptCovers?.remove(p.basename(file.path));
    try {
      await file.delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  Future<void> clearSourceCovers() async {
    _keptCovers?.clear();
    await discardFolder(_sourceCovers);
  }

  /// True once the cover is kept; anything but an image leaves the old one.
  Future<bool> saveSourceCover(String seriesId, Uint8List bytes) async {
    // A site's error or Cloudflare page is no cover.
    if (bytes.length > _maxCoverBytes || !looksLikeImage(bytes)) return false;
    final target = sourceCoverFile(seriesId);
    await target.parent.create(recursive: true);
    final partial = File('${target.path}.partial');
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(target.path);
    // Lists draw covers small; keep no more than they need.
    await shrinkCoverFile(target);
    (_keptCovers ??= {}).add(p.basename(target.path));
    VersionedFileImage.replaced(target);
    _keptCoverAdded.add(null);
    return true;
  }

  Future<_CatalogDatabase> _open() async {
    await _pages.create(recursive: true);
    await _imports.create(recursive: true);
    final database = _CatalogDatabase(
      NativeDatabase.createInBackground(
        File(p.join(_root.path, 'catalog.sqlite')),
        // Background sync runs in its own isolate: wait for its lock instead
        // of failing a commit.
        setup: (database) => database.execute('PRAGMA busy_timeout = 10000'),
      ),
    );
    try {
      await _recover(database);
      for (final MapEntry(key: old, value: id)
          in database.movedSeries.entries) {
        final cover = sourceCoverFile(old);
        if (await cover.exists()) await cover.rename(sourceCoverFile(id).path);
      }
      return database;
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  Future<void> _recover(_CatalogDatabase db) async {
    final pending = await db
        .customSelect('SELECT * FROM chapters WHERE ready = 0')
        .get();
    for (final row in pending) {
      final storage = row.read<String>('storage');
      final document = LocalDocument.decode(
        row.readNullable<String>('document'),
        p.join(_pages.path, storage),
      );
      final filenames = document == null
          ? _decodePageNames(row.read<String>('page_names'))
          : [p.basename(document.file.path)];
      final allPagesExist = await Future.wait(
        filenames.map(
          (name) => File(p.join(_pages.path, storage, name)).exists(),
        ),
      );
      if (allPagesExist.isNotEmpty && allPagesExist.every((exists) => exists)) {
        await db.customStatement(
          'UPDATE chapters SET ready = 1 WHERE storage = ?',
          [storage],
        );
      } else {
        await db.customStatement('DELETE FROM chapters WHERE storage = ?', [
          storage,
        ]);
      }
    }
    await _removeEmptySeries(db);
    final stored = (await db.customSelect('SELECT storage FROM chapters').get())
        .map((row) => row.read<String>('storage'))
        .toSet();
    await for (final entity in _pages.list(followLinks: false)) {
      if (entity is Directory && !stored.contains(p.basename(entity.path))) {
        await entity.delete(recursive: true);
      }
    }
    await for (final entity in _imports.list(followLinks: false)) {
      if (entity is Directory) await entity.delete(recursive: true);
    }
  }

  Future<void> close() => _metadata.run(() async => (await _database).close());

  /// Runs [action] in one transaction on the catalog database, queued behind
  /// other catalog writes. Only the sync journal uses it, for its own tables.
  Future<T> withSyncTables<T>(
    Future<T> Function(DatabaseConnectionUser db) action,
  ) => _metadata.run(() async {
    final db = await _database;
    return db.transaction(() => action(db));
  });

  /// Records that the reader settings of [seriesId] changed. They live in
  /// SharedPreferences, so `LocalSeriesReaderMeta` calls this after a write.
  Future<void> recordReaderMetaChange(String seriesId) => _metadata.run(
    () => _touching(const <String>[], () async {
      if (!_journals()) return;
      final db = await _database;
      await db.transaction(
        () => _journal(db, SyncRecordKind.readerMeta, [seriesId]),
      );
    }),
  );

  bool _journals({bool progress = false}) =>
      journalEnabled &&
      Zone.current[_applyingRemote] != true &&
      !(progress && incognito);

  // Called inside the transaction of the write it records.
  Future<void> _journal(
    _CatalogDatabase db,
    SyncRecordKind kind,
    Iterable<String> keys, {
    SyncChangeOp op = SyncChangeOp.upsert,
    bool progress = false,
  }) async {
    if (!_journals(progress: progress)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.batch((batch) {
      for (final key in keys) {
        batch.customStatement(_insertChange, [
          kind.storedName,
          key,
          op.name,
          now,
        ]);
      }
    });
  }

  /// Every series. Kept between calls: after writes that noted their series
  /// (marks, progress, a download) only those are read again, so a library
  /// of thousands is not read in full after each change.
  Future<List<LocalSeries>> list() => _metadata.run(() async {
    final db = await _database;
    final stamp = await _changeCount(db);
    final kept = _keptList;
    if (kept != null && kept.stamp == stamp) return List.of(kept.series);
    final changed = kept == null ? null : _changedSince(kept.stamp, stamp);
    final List<LocalSeries> series;
    if (kept != null && changed != null && changed.length <= _patchLimit) {
      final fresh = {
        for (final book
            in changed.isEmpty
                ? const <LocalSeries>[]
                : await _list(db, only: changed))
          book.id: book,
      };
      var reorder = false;
      series = [
        for (final book in kept.series)
          if (!changed.contains(book.id))
            book
          else if (fresh.remove(book.id) case final now?)
            () {
              if (now.title != book.title) reorder = true;
              return now;
            }(),
      ];
      if (fresh.isNotEmpty) {
        series.addAll(fresh.values);
        reorder = true;
      }
      if (reorder) series.sort(_byTitle);
    } else {
      series = await _list(db);
    }
    _keptList = (stamp: stamp, series: series);
    return List.of(series);
  });

  ({int stamp, List<LocalSeries> series})? _keptList;
  ({int stamp, Map<String, LocalLibraryDetails> details})? _keptDetails;

  /// Writes and the series each changed, newest last.
  final _changeLog = <({int before, int after, Set<String> series})>[];

  /// More changed series than this: one full read is quicker.
  static const _patchLimit = 400;

  Future<int> _changeCount(_CatalogDatabase db) async =>
      (await db.customSelect('SELECT total_changes() AS n').getSingle())
          .read<int>('n');

  /// Runs [write], queued in [_metadata], and notes that it changed only
  /// [series]. Null, or a write that fails, notes nothing, so the next read
  /// takes in every series.
  Future<T> _touching<T>(
    Iterable<String>? series,
    Future<T> Function() write,
  ) async {
    if (series == null) return write();
    final db = await _database;
    final before = await _changeCount(db);
    final result = await write();
    _changeLog.add((
      before: before,
      after: await _changeCount(db),
      series: series.toSet(),
    ));
    if (_changeLog.length > 512) _changeLog.removeAt(0);
    return result;
  }

  /// The series changed from [from] to [to], or null when a write that noted
  /// nothing came between.
  Set<String>? _changedSince(int from, int to) {
    final changed = <String>{};
    var at = from;
    for (final entry in _changeLog) {
      if (at == to) break;
      if (entry.after <= at) continue;
      if (entry.before != at) return null;
      changed.addAll(entry.series);
      at = entry.after;
    }
    return at == to ? changed : null;
  }

  /// The catalog's order: title without case (as SQLite's NOCASE), then id.
  static int _byTitle(LocalSeries a, LocalSeries b) {
    final byTitle = _compareNoCase(a.title, b.title);
    return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
  }

  static int _compareNoCase(String a, String b) {
    final length = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      var x = a.codeUnitAt(i);
      var y = b.codeUnitAt(i);
      if (x >= 65 && x <= 90) x += 32;
      if (y >= 65 && y <= 90) y += 32;
      if (x != y) return x - y;
    }
    return a.length - b.length;
  }

  /// Rows written to the catalog since it opened, after the writes queued
  /// before this call. The same number twice means nothing changed between.
  Future<int> writeStamp() => _metadata.run(() async {
    final row = await (await _database)
        .customSelect('SELECT total_changes() AS n')
        .getSingle();
    return row.read<int>('n');
  });

  /// Whether the library holds any imported file.
  Future<bool> hasFiles() => _metadata.run(
    () async =>
        await (await _database)
            .customSelect(
              // Imported titles are in the library without being marked so.
              'SELECT 1 FROM series WHERE source IS NULL '
              'AND COALESCE(in_library, 1) = 1 '
              'AND EXISTS (SELECT 1 FROM chapters '
              'WHERE series_id = series.id AND ready = 1) LIMIT 1',
            )
            .getSingleOrNull() !=
        null,
  );

  Future<LocalSeries?> find(String id) => _metadata.run<LocalSeries?>(
    () async => (await _list(await _database, seriesId: id)).singleOrNull,
  );

  /// Keeps what the source now says about a series: its cover link and
  /// genres. Not a change to sync, as every device reads its own sources.
  Future<void> setSourceDetails(
    String seriesId, {
    required Uri? cover,
    required List<String> genres,
  }) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      final row = await db
          .customSelect(
            'SELECT source FROM series WHERE id = ?',
            variables: [Variable.withString(seriesId)],
          )
          .getSingleOrNull();
      final source = _decodeSeriesSource(row?.readNullable<String>('source'));
      if (source == null) return;
      await db.customStatement('UPDATE series SET source = ? WHERE id = ?', [
        _encodeSeriesSource(
          LocalSeriesSource(
            sourceId: source.sourceId,
            mangaId: source.mangaId,
            locator: source.locator,
            cover: cover,
            genres: genres,
            sourceName: source.sourceName,
            webUrl: source.webUrl,
          ),
        ),
        seriesId,
      ]);
    }),
  );

  Future<void> setInLibrary({
    required String seriesId,
    required String title,
    required bool inLibrary,
    LocalSeriesSource? source,
  }) => _metadata.run(
    () => _touching(inLibrary ? [seriesId] : null, () async {
      final db = await _database;
      await db.transaction(() async {
        if (inLibrary) {
          await db.customStatement(
            '''
          INSERT INTO series (id, title, source, in_library)
          VALUES (?, ?, ?, 1)
          ON CONFLICT(id) DO UPDATE SET in_library = 1,
            source = COALESCE(excluded.source, series.source)
          ''',
            [
              seriesId,
              _nonEmptyName(title, 'title'),
              _encodeSeriesSource(source),
            ],
          );
        } else {
          await db.customStatement(
            'UPDATE series SET in_library = 0 WHERE id = ?',
            [seriesId],
          );
          await _removeEmptySeries(db);
        }
        await _journal(db, SyncRecordKind.series, [seriesId]);
      });
    }),
  );

  Future<List<LocalSeries>> _list(
    _CatalogDatabase db, {
    String? seriesId,
    Set<String>? only,
  }) {
    final ids = [?seriesId, ...?only];
    final pages = _pages.path;
    final covers = _covers.path;
    // Every series: decoded in the background, so the screens keep moving
    // while a library of thousands is read.
    if (ids.isEmpty) {
      return db.computeWithDatabase(
        connect: _CatalogDatabase.new,
        computation: (other) => _readSeries(other, ids, pages, covers),
      );
    }
    return _readSeries(db, ids, pages, covers);
  }

  Future<LocalSeries> importArchive(File file, {String? seriesId}) =>
      _importOne(file.path, seriesId);

  Future<LocalSeries> importFolder(Directory folder, {String? seriesId}) =>
      _importOne(folder.path, seriesId);

  Future<LocalSeries> _importOne(String path, String? seriesId) async {
    final result = await importFiles([path], seriesId: seriesId);
    if (result.failed.firstOrNull case final failure?) {
      throw ImportException(failure.problem);
    }
    return (await find(result.imported.first.seriesId))!;
  }

  /// Imports the picked files and folders, one chapter at a time, so a file
  /// that can't be read leaves the others alone. A folder becomes one title;
  /// so do comics whose ComicInfo names the same series. [seriesId] puts
  /// every chapter into that title instead.
  ///
  /// [ownsFiles] when the paths are copies made for this import: large files
  /// are then moved rather than copied again.
  Future<ImportResult> importFiles(
    List<String> paths, {
    String? seriesId,
    bool ownsFiles = false,
    ImportSupport? support,
    AskPassword? askPassword,
    void Function(int done, int total)? onProgress,
  }) async {
    final (:items, :failed) = await _planImport(paths);
    final imported = <({String seriesId, String chapterId})>[];
    // The title each picked folder became.
    final folders = <String, String>{};
    for (final (index, item) in items.indexed) {
      onProgress?.call(index, items.length);
      try {
        final added = await _importItem(
          item,
          seriesId: seriesId ?? folders[item.group],
          ownsFiles: ownsFiles,
          support: support,
          askPassword: askPassword,
        );
        imported.add((seriesId: added.seriesId, chapterId: added.chapterId));
        if (item.group case final group?) {
          folders.putIfAbsent(group, () => added.seriesId);
        }
      } on ImportException catch (error) {
        failed.add((name: item.filename, problem: error.problem));
      } on FileSystemException catch (error) {
        failed.add((
          name: item.filename,
          problem: error.osError?.errorCode == 28
              ? ImportProblem.storageFull
              : ImportProblem.damaged,
        ));
      } on Exception catch (_) {
        // Such as the device refusing; the other files still go on.
        failed.add((name: item.filename, problem: ImportProblem.failed));
      }
    }
    onProgress?.call(items.length, items.length);
    return (imported: imported, failed: failed);
  }

  Future<({String seriesId, String chapterId})> _importItem(
    ImportItem item, {
    required String? seriesId,
    required bool ownsFiles,
    required ImportSupport? support,
    required AskPassword? askPassword,
  }) async {
    final db = await _database;
    final staging = await _imports.createTemp('chapter-');
    try {
      final staged = await stageItem(
        item,
        staging,
        move: ownsFiles,
        support: support,
        askPassword: askPassword,
      );
      final details = staged.details;
      final isBook = staged.document?.kind.isBook ?? false;
      final chapterId = const Uuid().v4();
      final added = await _metadata.run(() async {
        if (seriesId != null && (await _list(db, seriesId: seriesId)).isEmpty) {
          throw StateError('The selected series no longer exists.');
        }
        final duplicate = await db
            .customSelect(
              '''
          SELECT series_id, id FROM chapters WHERE fingerprint = ? AND ready = 1
          ${seriesId == null || item.group != null ? '' : 'AND series_id = ?'} LIMIT 1
          ''',
              variables: [
                Variable.withString(staged.fingerprint),
                if (seriesId != null && item.group == null)
                  Variable.withString(seriesId),
              ],
            )
            .getSingleOrNull();
        if (duplicate != null) {
          return (
            seriesId: duplicate.read<String>('series_id'),
            chapterId: duplicate.read<String>('id'),
            isNew: false,
          );
        }
        final named = details?.series;
        final target =
            seriesId ??
            (named == null ? null : await _importedSeriesNamed(db, named));
        final title =
            named ??
            item.group ??
            (isBook ? details?.title : null) ??
            item.name;
        final id = target ?? _importedSeriesId();
        await _publish(
          db,
          seriesId: id,
          seriesTitle: title,
          chapterId: chapterId,
          chapterTitle: isBook ? details?.title ?? item.name : item.name,
          staging: staging,
          filenames: staged.pages,
          fingerprint: staged.fingerprint,
          document: staged.document,
        );
        // Volumes come in the order they are read, not the order imported.
        if (target != null && named != null) await _orderChapters(db, id);
        return (seriesId: id, chapterId: chapterId, isNew: target == null);
      });
      if (!added.isNew && seriesId == null) await _bringBack(added.seriesId);
      // Also for one already here, whose password may have been lost.
      if (staged.password case final password?) {
        await support!.rememberPassword(added.chapterId, password);
      }
      if (added.isNew) {
        final edits = {
          MangaEditKey.author.key: ?details?.author,
          MangaEditKey.artist.key: ?details?.artist,
          MangaEditKey.description.key: ?details?.description,
          rightToLeftMetaKey: ?details?.rightToLeft?.toString(),
        };
        if (edits.isNotEmpty) await setEdits(added.seriesId, edits);
        if (item.cover case final cover?) {
          try {
            await setCover(added.seriesId, File(cover));
          } on FormatException {
            // Too large for a cover; the first page stands in.
          }
        }
      } else if (details?.rightToLeft case final direction?) {
        // A later volume may be the first to say.
        final edits = (await seriesMeta(added.seriesId)).edits;
        if (!edits.containsKey(rightToLeftMetaKey)) {
          await setEdits(added.seriesId, {
            ...edits,
            rightToLeftMetaKey: '$direction',
          });
        }
      }
      return (seriesId: added.seriesId, chapterId: added.chapterId);
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  /// Puts an imported series back into the library, for a file of it that is
  /// imported after it was taken out: nothing else would show it again.
  Future<void> _bringBack(String seriesId) async {
    final row = await (await _database)
        .customSelect(
          'SELECT title FROM series '
          'WHERE id = ? AND in_library = 0 AND source IS NULL',
          variables: [Variable.withString(seriesId)],
        )
        .getSingleOrNull();
    if (row == null) return;
    await setInLibrary(
      seriesId: seriesId,
      title: row.read<String>('title'),
      inLibrary: true,
    );
  }

  /// An id the shared screens can tell from a server's series, whose ids fit
  /// in 32 bits.
  static String _importedSeriesId() {
    while (true) {
      final id = const Uuid().v4();
      if (!canBeServerId(localLibraryId(id))) return id;
    }
  }

  Future<String?> _importedSeriesNamed(
    _CatalogDatabase db,
    String title,
  ) async {
    final row = await db
        .customSelect(
          '''
          SELECT id FROM series WHERE source IS NULL AND title = ? COLLATE NOCASE
          AND EXISTS (SELECT 1 FROM chapters WHERE series_id = series.id AND fingerprint IS NOT NULL)
          LIMIT 1
          ''',
          variables: [Variable.withString(title)],
        )
        .getSingleOrNull();
    return row?.read<String>('id');
  }

  Future<void> _orderChapters(_CatalogDatabase db, String seriesId) async {
    final rows = await db
        .customSelect(
          'SELECT id, title FROM chapters WHERE series_id = ? ORDER BY position',
          variables: [Variable.withString(seriesId)],
        )
        .get();
    final ordered = rows.sorted(
      (a, b) => compareAsciiLowerCaseNatural(
        a.read<String>('title'),
        b.read<String>('title'),
      ),
    );
    await db.batch((batch) {
      for (final (index, row) in ordered.indexed) {
        batch.customStatement(
          'UPDATE chapters SET position = ? WHERE series_id = ? AND id = ?',
          [index + 1, seriesId, row.read<String>('id')],
        );
      }
    });
  }

  Future<LocalSeries> saveRemoteChapter({
    required String seriesId,
    required String title,
    required String chapterId,
    required String chapterTitle,
    required List<Uri> pages,
    List<Map<String, String>>? pageHeaders,
    required http.Client client,
    LocalSeriesSource? source,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) {
    final id = _downloadId(seriesId, chapterId);
    return _withTransfer(id, () async {
      _validatePageList(pages);
      _validatePageHeaders(pages, pageHeaders);
      final db = await _database;
      final existing = await _metadata.run(() => _list(db, seriesId: seriesId));
      if (existing.isNotEmpty &&
          existing.single.chapters.any((chapter) => chapter.id == chapterId)) {
        onProgress?.call(pages.length, pages.length);
        return existing.single;
      }
      final staging = Directory(p.join(_downloads.path, id));
      final fingerprint = _hash(
        jsonEncode(pages.map((page) => page.toString()).toList()),
      );
      await _prepareDownload(staging, fingerprint);
      final filenames = await _transferPages(
        staging,
        pages,
        client,
        pageHeaders: pageHeaders,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      return _metadata.run(() {
        _checkCancellation(isCancelled);
        return _touching(
          [seriesId],
          () => _publish(
            db,
            seriesId: seriesId,
            seriesTitle: title,
            chapterId: chapterId,
            chapterTitle: chapterTitle,
            staging: staging,
            filenames: filenames,
            source: source,
          ),
        );
      });
    });
  }

  /// Fetches a chapter into a dedicated empty directory owned by the caller.
  Future<LocalChapter> previewRemoteChapter({
    required Directory directory,
    required String chapterId,
    required String title,
    required List<Uri> pages,
    List<Map<String, String>>? pageHeaders,
    required http.Client client,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    _validatePageList(pages);
    _validatePageHeaders(pages, pageHeaders);
    _checkCancellation(isCancelled);
    await directory.create(recursive: true);
    if (!await directory.list(followLinks: false).isEmpty) {
      throw ArgumentError('The preview directory must be empty.');
    }
    final filenames = await _transferPages(
      directory,
      pages,
      client,
      pageHeaders: pageHeaders,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    return LocalChapter(
      id: chapterId,
      title: title,
      pages: filenames
          .map((name) => File(p.join(directory.path, name)))
          .toList(),
    );
  }

  Future<void> purgePartialRemoteChapter(String seriesId, String chapterId) {
    final id = _downloadId(seriesId, chapterId);
    return _withTransfer(id, () async {
      final staging = Directory(p.join(_downloads.path, id));
      if (await staging.exists()) await staging.delete(recursive: true);
    });
  }

  Future<T> _withTransfer<T>(String id, Future<T> Function() operation) {
    final queue = _transfers.putIfAbsent(id, _SerialOperations.new);
    return queue.run(operation).whenComplete(() {
      if (queue.isIdle && identical(_transfers[id], queue)) {
        _transfers.remove(id);
      }
    });
  }

  Future<LocalSeries> _publish(
    _CatalogDatabase db, {
    required String seriesId,
    required String seriesTitle,
    required String chapterId,
    required String chapterTitle,
    required Directory staging,
    required List<String> filenames,
    String? fingerprint,
    LocalSeriesSource? source,
    LocalDocument? document,
  }) async {
    final storage = const Uuid().v4();
    await db.transaction(() async {
      await db.customStatement(
        '''
        INSERT INTO series (id, title, source) VALUES (?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET source = COALESCE(excluded.source, series.source)
        ''',
        [seriesId, seriesTitle, _encodeSeriesSource(source)],
      );
      await db.customStatement(
        '''
        INSERT INTO chapters (series_id, id, title, storage, page_names, fingerprint, document, position)
        VALUES (?, ?, ?, ?, ?, ?, ?, (SELECT COALESCE(MAX(position), 0) + 1 FROM chapters WHERE series_id = ?))
        ''',
        [
          seriesId,
          chapterId,
          chapterTitle,
          storage,
          jsonEncode(filenames),
          fingerprint,
          document?.encode(),
          seriesId,
        ],
      );
    });
    try {
      await staging.rename(p.join(_pages.path, storage));
    } catch (_) {
      await db.transaction(() async {
        await db.customStatement('DELETE FROM chapters WHERE storage = ?', [
          storage,
        ]);
        await _removeEmptySeries(db);
      });
      rethrow;
    }
    await db.customStatement(
      'UPDATE chapters SET ready = 1 WHERE storage = ?',
      [storage],
    );
    return (await _list(db, seriesId: seriesId)).single;
  }

  /// Keeps the last page read; for a book, how much in percent, with the
  /// [place] the text reader opens again.
  Future<void> setProgress(
    String seriesId,
    String chapterId,
    int index, {
    String? place,
  }) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      final row = await db
          .customSelect(
            'SELECT page_names, document FROM chapters WHERE series_id = ? AND id = ? AND ready = 1',
            variables: [
              Variable.withString(seriesId),
              Variable.withString(chapterId),
            ],
          )
          .getSingleOrNull();
      if (row == null) return;
      final page = index.clamp(0, _chapterLength(row) - 1);
      await db.transaction(() async {
        await db.customStatement(
          'UPDATE chapters SET progress = ?, last_read_at = ?, place = COALESCE(?, place) WHERE series_id = ? AND id = ?',
          [
            page,
            DateTime.now().millisecondsSinceEpoch,
            place,
            seriesId,
            chapterId,
          ],
        );
        await _journal(db, SyncRecordKind.chapterState, [
          chapterStateKey(seriesId, chapterId),
        ], progress: true);
      });
    }),
  );

  /// Where the book saved as this chapter was left; null at its start.
  Future<String?> bookPlace(String seriesId, String chapterId) =>
      _metadata.run(() async {
        final row = await (await _database)
            .customSelect(
              'SELECT place FROM chapters WHERE series_id = ? AND id = ?',
              variables: [
                Variable.withString(seriesId),
                Variable.withString(chapterId),
              ],
            )
            .getSingleOrNull();
        return row?.readNullable<String>('place');
      });

  /// The places marked in a book, from its start to its end.
  Future<List<BookBookmark>> bookBookmarks(String seriesId, String chapterId) =>
      _metadata.run(() async {
        final rows = await (await _database)
            .customSelect(
              'SELECT * FROM book_bookmarks '
              'WHERE series_id = ? AND chapter_id = ? '
              'ORDER BY percent, created_at',
              variables: [
                Variable.withString(seriesId),
                Variable.withString(chapterId),
              ],
            )
            .get();
        return [
          for (final row in rows)
            (
              place: row.read<String>('place'),
              label: row.read<String>('label'),
              percent: row.read<int>('percent'),
              createdAt: DateTime.fromMillisecondsSinceEpoch(
                row.read<int>('created_at'),
              ),
            ),
        ];
      });

  Future<void> addBookBookmark(
    String seriesId,
    String chapterId,
    BookBookmark bookmark,
  ) => _metadata.run(
    () => _touching(const <String>[], () async {
      await (await _database).customStatement(_insertBookBookmark, [
        seriesId,
        chapterId,
        bookmark.place,
        bookmark.label,
        bookmark.percent.clamp(0, bookProgressEnd),
        bookmark.createdAt.millisecondsSinceEpoch,
      ]);
    }),
  );

  Future<void> removeBookBookmark(
    String seriesId,
    String chapterId,
    String place,
  ) => _metadata.run(
    () => _touching(const <String>[], () async {
      await (await _database).customStatement(
        'DELETE FROM book_bookmarks '
        'WHERE series_id = ? AND chapter_id = ? AND place = ?',
        [seriesId, chapterId, place],
      );
    }),
  );

  /// Kept apart from [setProgress] so online reads never touch saved files.
  Future<void> recordRemoteRead({
    required LocalSeries series,
    required String chapterId,
    required String chapterTitle,
    required int progress,
    int? pageCount,
  }) => _metadata.run(
    () => _touching(const <String>[], () async {
      final db = await _database;
      await db.transaction(() async {
        await db.customStatement(
          '''
      INSERT INTO remote_history
        (series_id, series_title, source, chapter_id, chapter_title, progress, page_count, last_read_at)
      -- Reads within one millisecond still order newest first in History.
      VALUES (?, ?, ?, ?, ?, ?, ?,
        MAX(?, COALESCE((SELECT MAX(last_read_at) FROM remote_history), 0) + 1))
      ON CONFLICT(series_id, chapter_id) DO UPDATE SET
        series_title = excluded.series_title,
        source = COALESCE(excluded.source, remote_history.source),
        chapter_title = excluded.chapter_title,
        progress = excluded.progress,
        page_count = COALESCE(excluded.page_count, remote_history.page_count),
        last_read_at = excluded.last_read_at
      ''',
          [
            series.id,
            _nonEmptyName(series.title, 'title'),
            _encodeSeriesSource(series.source),
            chapterId,
            _nonEmptyName(chapterTitle, 'chapterTitle'),
            progress < 0 ? 0 : progress,
            pageCount,
            DateTime.now().millisecondsSinceEpoch,
          ],
        );
        await _journal(db, SyncRecordKind.chapterState, [
          chapterStateKey(series.id, chapterId),
        ], progress: true);
      });
    }),
  );

  /// Every chapter of [seriesId] unread and back at its first page. History
  /// and bookmarks stay.
  Future<void> resetReading(String seriesId) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      await db.transaction(() async {
        final rows = await db
            .customSelect(
              '''
            SELECT chapter_id AS id FROM chapter_marks
              WHERE series_id = ?1 AND read = 1
            UNION SELECT chapter_id FROM remote_history
              WHERE series_id = ?1 AND progress > 0
            UNION SELECT id FROM chapters
              WHERE series_id = ?1 AND progress > 0
            ''',
              variables: [Variable.withString(seriesId)],
            )
            .get();
        for (final change in const [
          'UPDATE chapter_marks SET read = 0 WHERE series_id = ?',
          'UPDATE remote_history SET progress = 0 WHERE series_id = ?',
          'UPDATE chapters SET progress = 0, place = NULL WHERE series_id = ?',
        ]) {
          await db.customStatement(change, [seriesId]);
        }
        await _journal(db, SyncRecordKind.chapterState, [
          for (final row in rows) chapterStateKey(seriesId, row.read('id')),
        ], progress: true);
      });
    }),
  );

  /// Takes what was read since [since], or ever, off History, of [seriesId]
  /// or of every series. Read marks, pages and saved files stay, and so does
  /// the server's own History.
  Future<void> clearHistory({String? seriesId, DateTime? since}) =>
      _metadata.run(() async {
        final db = await _database;
        // A row at time 0 keeps the page of a chapter History forgot.
        final where = 'last_read_at > ?1 AND (?2 IS NULL OR series_id = ?2)';
        final args = [(since?.millisecondsSinceEpoch ?? 1) - 1, seriesId];
        await db.transaction(() async {
          final rows = await db
              .customSelect(
                'SELECT series_id, chapter_id FROM remote_history WHERE $where '
                'UNION SELECT series_id, id FROM chapters WHERE $where '
                'ORDER BY series_id, chapter_id',
                variables: [
                  Variable.withInt(args.first! as int),
                  Variable(seriesId),
                ],
              )
              .get();
          await db.customStatement(
            'UPDATE remote_history SET last_read_at = 0 WHERE $where',
            args,
          );
          await db.customStatement(
            'UPDATE chapters SET last_read_at = NULL WHERE $where',
            args,
          );
          await _journal(db, SyncRecordKind.chapterState, [
            for (final row in rows)
              chapterStateKey(row.read('series_id'), row.read('chapter_id')),
          ]);
        });
      });

  /// Newest first.
  Future<List<LocalRemoteRead>> remoteHistory() => _metadata.run(() async {
    final db = await _database;
    final rows = await db
        .customSelect(
          'SELECT * FROM remote_history WHERE last_read_at > 0 '
          'ORDER BY last_read_at DESC LIMIT 500',
        )
        .get();
    return [for (final row in rows) _remoteRead(row)];
  });

  LocalRemoteRead _remoteRead(QueryRow row) => LocalRemoteRead(
    seriesId: row.read<String>('series_id'),
    seriesTitle: row.read<String>('series_title'),
    source: _decodeSeriesSource(row.readNullable<String>('source')),
    chapterId: row.read<String>('chapter_id'),
    chapterTitle: row.read<String>('chapter_title'),
    progress: row.read<int>('progress'),
    pageCount: row.readNullable<int>('page_count'),
    lastReadAt: DateTime.fromMillisecondsSinceEpoch(
      row.read<int>('last_read_at'),
    ),
  );

  /// The chapters of [seriesId] read online, by chapter id.
  Future<Map<String, LocalRemoteRead>> remoteReads(String seriesId) =>
      _metadata.run(() async {
        final db = await _database;
        final rows = await db
            .customSelect(
              'SELECT * FROM remote_history WHERE series_id = ?',
              variables: [Variable.withString(seriesId)],
            )
            .get();
        return {
          for (final row in rows)
            row.read<String>('chapter_id'): _remoteRead(row),
        };
      });

  Future<int> remoteProgress(
    String seriesId,
    String chapterId,
  ) => _metadata.run(() async {
    final db = await _database;
    final row = await db
        .customSelect(
          'SELECT progress FROM remote_history WHERE series_id = ? AND chapter_id = ?',
          variables: [
            Variable.withString(seriesId),
            Variable.withString(chapterId),
          ],
        )
        .getSingleOrNull();
    return row?.read<int>('progress') ?? 0;
  });

  Future<LocalSeriesMeta> seriesMeta(String seriesId) =>
      _metadata.run(() async {
        final db = await _database;
        final row = await db
            .customSelect(
              'SELECT * FROM series_meta WHERE series_id = ?',
              variables: [Variable.withString(seriesId)],
            )
            .getSingleOrNull();
        if (row == null) return const LocalSeriesMeta();
        final cover = row.readNullable<String>('cover');
        return LocalSeriesMeta(
          rating: row.read<int>('rating'),
          notes: row.read<String>('notes'),
          tags: _decodeTags(row.read<String>('tags')),
          cover: cover == null ? null : File(p.join(_covers.path, cover)),
          edits: _decodeEdits(row.read<String>('edits')),
        );
      });

  Future<void> setRating(String seriesId, int rating) =>
      _updateMeta(seriesId, 'rating', rating.clamp(0, 5));

  Future<void> setNotes(String seriesId, String notes) => _updateMeta(
    seriesId,
    'notes',
    notes.length > _maxNotesLength
        ? notes.substring(0, _maxNotesLength)
        : notes,
  );

  /// Trims, drops blanks and duplicates (case-insensitive), keeps the order.
  Future<void> setTags(String seriesId, List<String> tags) {
    final seen = <String>{};
    final cleaned = [
      for (final tag in tags.map((tag) => tag.trim()))
        if (tag.isNotEmpty && tag.length <= 64 && seen.add(tag.toLowerCase()))
          tag,
    ].take(64).toList();
    return _updateMeta(seriesId, 'tags', jsonEncode(cleaned));
  }

  /// Replaces the reader's edits of [seriesId]; blank keys are dropped.
  Future<void> setEdits(String seriesId, Map<String, String> edits) =>
      _updateMeta(seriesId, 'edits', jsonEncode(_cleanEdits(edits)));

  // [column] is always a literal from this file, never user input.
  Future<void> _updateMeta(String seriesId, String column, Object value) =>
      _metadata.run(
        () => _touching([seriesId], () async {
          final db = await _database;
          await db.transaction(() async {
            await db.customStatement(
              '''
            INSERT INTO series_meta (series_id, $column) VALUES (?, ?)
            ON CONFLICT(series_id) DO UPDATE SET $column = excluded.$column
            ''',
              [seriesId, value],
            );
            await _journal(db, SyncRecordKind.seriesMeta, [seriesId]);
          });
        }),
      );

  /// Saved chapters report their own bookmark; marks cover the rest.
  /// Rating, tags, bookmark count and chapters marked read of every
  /// series, for the library's filters and sorting.
  Future<Map<String, LocalLibraryDetails>> libraryDetails() => _metadata.run(
    () async {
      final db = await _database;
      final stamp = await _changeCount(db);
      final kept = _keptDetails;
      if (kept != null && kept.stamp == stamp) return Map.of(kept.details);
      final changed = kept == null ? null : _changedSince(kept.stamp, stamp);
      final Map<String, LocalLibraryDetails> details;
      if (kept != null && changed != null && changed.length <= _patchLimit) {
        details = Map.of(kept.details)
          ..removeWhere((id, _) => changed.contains(id));
        if (changed.isNotEmpty) details.addAll(await _libraryDetails(changed));
      } else {
        details = await _libraryDetails(null);
      }
      _keptDetails = (stamp: stamp, details: details);
      return Map.of(details);
    },
  );

  /// [libraryDetails] of one series, without reading every other one: a
  /// series page asks for its own.
  Future<LocalLibraryDetails?> libraryDetailsOf(String seriesId) =>
      _metadata.run(() async => (await _libraryDetails({seriesId}))[seriesId]);

  Future<Map<String, LocalLibraryDetails>> _libraryDetails(
    Set<String>? only,
  ) async {
    final db = await _database;
    // Every series: read in the background, as [list] does.
    if (only == null) {
      return db.computeWithDatabase(
        connect: _CatalogDatabase.new,
        computation: (other) => _readDetails(other, null),
      );
    }
    return _readDetails(db, only);
  }

  Future<Map<String, LocalChapterMarks>> chapterMarks(
    String seriesId,
  ) => _metadata.run(() async {
    final db = await _database;
    final marks = <String, LocalChapterMarks>{
      for (final row
          in await db
              .customSelect(
                'SELECT chapter_id, read, bookmarked, pages FROM chapter_marks WHERE series_id = ?',
                variables: [Variable.withString(seriesId)],
              )
              .get())
        row.read<String>('chapter_id'): (
          read: row.read<int>('read') != 0,
          bookmarked: row.read<int>('bookmarked') != 0,
          pages: row.readNullable<String>('pages'),
        ),
    };
    for (final row
        in await db
            .customSelect(
              'SELECT id, bookmarked FROM chapters WHERE series_id = ? AND ready = 1 AND bookmarked = 1',
              variables: [Variable.withString(seriesId)],
            )
            .get()) {
      final id = row.read<String>('id');
      marks[id] = (
        read: marks[id]?.read ?? false,
        bookmarked: true,
        pages: marks[id]?.pages,
      );
    }
    return marks;
  });

  /// [chapterMarks] of single chapters, asked together: Updates can list
  /// thousands, of as many series. A chapter without marks is left out.
  Future<Map<(String seriesId, String chapterId), LocalChapterMarks>> marksOf(
    Iterable<(String seriesId, String chapterId)> chapters,
  ) => _metadata.run(() async {
    final db = await _database;
    final marks = <(String, String), LocalChapterMarks>{};
    for (final some in chapters.slices(400)) {
      final wanted =
          'WITH wanted(series, chapter) AS '
          '(VALUES ${List.filled(some.length, '(?, ?)').join(', ')}) ';
      final variables = [
        for (final (series, chapter) in some) ...[
          Variable.withString(series),
          Variable.withString(chapter),
        ],
      ];
      for (final row
          in await db
              .customSelect(
                '$wanted SELECT m.* FROM wanted CROSS JOIN chapter_marks m '
                'ON m.series_id = wanted.series '
                'AND m.chapter_id = wanted.chapter',
                variables: variables,
              )
              .get()) {
        marks[(
          row.read<String>('series_id'),
          row.read<String>('chapter_id'),
        )] = (
          read: row.read<int>('read') != 0,
          bookmarked: row.read<int>('bookmarked') != 0,
          pages: row.readNullable<String>('pages'),
        );
      }
      for (final row
          in await db
              .customSelect(
                '$wanted SELECT c.series_id, c.id FROM wanted '
                'CROSS JOIN chapters c ON c.series_id = wanted.series '
                'AND c.id = wanted.chapter '
                'WHERE c.ready = 1 AND c.bookmarked = 1',
                variables: variables,
              )
              .get()) {
        final key = (row.read<String>('series_id'), row.read<String>('id'));
        marks[key] = (
          read: marks[key]?.read ?? false,
          bookmarked: true,
          pages: marks[key]?.pages,
        );
      }
    }
    return marks;
  });

  /// Leaves a field unchanged when it is null. [bookmarked] is the chapter's
  /// own bookmark: those of its pages stay.
  Future<void> setChapterMarks(
    String seriesId,
    Iterable<String> chapterIds, {
    bool? read,
    bool? bookmarked,
  }) => _metadata.run(
    () => _touching([seriesId], () async {
      if (read == null && bookmarked == null) return;
      final db = await _database;
      final ids = chapterIds.toSet();
      await db.transaction(() async {
        final pagesOf = bookmarked == null
            ? const <String, String>{}
            : await _bookmarkPages(db, seriesId, markedOnly: true);
        // One trip to the database's isolate for all of them.
        await db.batch((batch) {
          for (final id in ids) {
            final now = withWholeChapter(
              bookmarkPagesOf(pagesOf[id]),
              bookmarked ?? false,
            );
            final flag = bookmarked == null ? null : (now.isEmpty ? 0 : 1);
            batch.customStatement(
              '''
          INSERT INTO chapter_marks (series_id, chapter_id, read, bookmarked, pages)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(series_id, chapter_id) DO UPDATE SET
            read = COALESCE(?, chapter_marks.read),
            bookmarked = COALESCE(?, chapter_marks.bookmarked),
            pages = CASE WHEN ? IS NULL THEN chapter_marks.pages ELSE excluded.pages END
          ''',
              [
                seriesId,
                id,
                read == true ? 1 : 0,
                flag ?? 0,
                encodeBookmarks(now),
                read == null ? null : (read ? 1 : 0),
                flag,
                flag,
              ],
            );
            if (flag != null) {
              batch.customStatement(
                'UPDATE chapters SET bookmarked = ? WHERE series_id = ? AND id = ? AND ready = 1',
                [flag, seriesId, id],
              );
            }
          }
        });
        await _journal(db, SyncRecordKind.chapterState, [
          for (final id in ids) chapterStateKey(seriesId, id),
        ]);
      });
    }),
  );

  /// Bookmarks the pages [add] of a chapter and takes the bookmarks of
  /// [remove] off; [wholeChapter] stands for the chapter itself. Returns what
  /// is bookmarked of it then.
  Future<Set<int>> changeBookmarks(
    String seriesId,
    String chapterId, {
    Set<int> add = const {},
    Set<int> remove = const {},
  }) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      return db.transaction(() async {
        final row = await db
            .customSelect(
              'SELECT '
              '(SELECT pages FROM chapter_marks '
              'WHERE series_id = ?1 AND chapter_id = ?2) AS pages, '
              'EXISTS (SELECT 1 FROM chapter_marks WHERE series_id = ?1 '
              'AND chapter_id = ?2 AND bookmarked = 1) '
              'OR EXISTS (SELECT 1 FROM chapters WHERE series_id = ?1 '
              'AND id = ?2 AND ready = 1 AND bookmarked = 1) AS bookmarked',
              variables: [
                Variable.withString(seriesId),
                Variable.withString(chapterId),
              ],
            )
            .getSingle();
        final before = decodeBookmarks(
          isBookmarked: row.read<int>('bookmarked') != 0,
          pages: row.readNullable<String>('pages'),
        );
        final now = {...before.difference(remove), ...add};
        final bookmarked = now.isEmpty ? 0 : 1;
        await db.customStatement(
          '''
          INSERT INTO chapter_marks (series_id, chapter_id, bookmarked, pages)
          VALUES (?, ?, ?, ?)
          ON CONFLICT(series_id, chapter_id) DO UPDATE SET
            bookmarked = excluded.bookmarked, pages = excluded.pages
          ''',
          [seriesId, chapterId, bookmarked, encodeBookmarks(now)],
        );
        await db.customStatement(
          'UPDATE chapters SET bookmarked = ? WHERE series_id = ? AND id = ? AND ready = 1',
          [bookmarked, seriesId, chapterId],
        );
        await _journal(db, SyncRecordKind.chapterState, [
          chapterStateKey(seriesId, chapterId),
        ]);
        return now;
      });
    }),
  );

  /// The chapters of [seriesId] with bookmarked pages, and those pages as
  /// [bookmarkPagesMetaKey] keeps them.
  Future<Map<String, String>> bookmarkPages(String seriesId) =>
      _metadata.run(() async => _bookmarkPages(await _database, seriesId));

  Future<Map<String, String>> _bookmarkPages(
    _CatalogDatabase db,
    String seriesId, {
    bool markedOnly = false,
  }) async => {
    for (final row
        in await db
            .customSelect(
              'SELECT chapter_id, pages FROM chapter_marks '
              'WHERE series_id = ? AND pages IS NOT NULL'
              '${markedOnly ? ' AND bookmarked = 1' : ''}',
              variables: [Variable.withString(seriesId)],
            )
            .get())
      row.read<String>('chapter_id'): row.read<String>('pages'),
  };

  /// Copies [image] into the catalog, or removes the custom cover when null.
  Future<void> setCover(String seriesId, File? image) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      final previous = await db
          .customSelect(
            'SELECT cover FROM series_meta WHERE series_id = ?',
            variables: [Variable.withString(seriesId)],
          )
          .getSingleOrNull();
      String? name;
      if (image != null) {
        final length = await image.length();
        if (length == 0 || length > _maxCoverBytes) {
          throw const FormatException('The image is empty or too large.');
        }
        await _covers.create(recursive: true);
        name = '${const Uuid().v4()}${_coverExtension(image.path)}';
        await image.copy(p.join(_covers.path, name));
      }
      await db.customStatement(
        '''
          INSERT INTO series_meta (series_id, cover) VALUES (?, ?)
          ON CONFLICT(series_id) DO UPDATE SET cover = excluded.cover
          ''',
        [seriesId, name],
      );
      if (previous?.readNullable<String>('cover') case final old?) {
        final file = File(p.join(_covers.path, old));
        if (await file.exists()) await file.delete();
      }
    }),
  );

  Future<void> setBookmark(
    String seriesId,
    String chapterId,
    bool bookmarked,
  ) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      await db.transaction(() async {
        final changed = await db.customUpdate(
          'UPDATE chapters SET bookmarked = ? WHERE series_id = ? AND id = ? AND ready = 1',
          variables: [
            Variable.withInt(bookmarked ? 1 : 0),
            Variable.withString(seriesId),
            Variable.withString(chapterId),
          ],
        );
        if (changed == 0) return;
        await _journal(db, SyncRecordKind.chapterState, [
          chapterStateKey(seriesId, chapterId),
        ]);
      });
    }),
  );

  Future<List<String>> categories() => _metadata.run(() async {
    final db = await _database;
    final rows = await db
        .customSelect(
          'SELECT name FROM categories ORDER BY name COLLATE NOCASE, name',
        )
        .get();
    return rows.map((row) => row.read<String>('name')).toList();
  });

  Future<void> createCategory(String name) => _metadata.run(() async {
    final db = await _database;
    final trimmed = _nonEmptyName(name, 'name');
    await db.transaction(() async {
      await db.customStatement(
        'INSERT OR IGNORE INTO categories (name) VALUES (?)',
        [trimmed],
      );
      await _journal(db, SyncRecordKind.category, [categoryKey(trimmed)]);
    });
  });

  /// Series in the category leave it, so their membership is recorded too.
  Future<void> deleteCategory(String name) => _metadata.run(() async {
    final db = await _database;
    final trimmed = name.trim();
    await db.transaction(() async {
      final members = _journals()
          ? [
              for (final row
                  in await db
                      .customSelect(
                        'SELECT series_id FROM series_categories WHERE name = ? ORDER BY series_id',
                        variables: [Variable.withString(trimmed)],
                      )
                      .get())
                row.read<String>('series_id'),
            ]
          : const <String>[];
      final deleted = await db.customUpdate(
        'DELETE FROM categories WHERE name = ?',
        variables: [Variable.withString(trimmed)],
      );
      if (deleted == 0) return;
      await _journal(db, SyncRecordKind.category, [
        categoryKey(trimmed),
      ], op: SyncChangeOp.delete);
      await _journal(db, SyncRecordKind.membership, members);
    });
  });

  Future<void> setCategories(String seriesId, List<String> categories) =>
      setCategoriesOf({seriesId: categories});

  /// The categories of every series in [categories], in one write.
  Future<void> setCategoriesOf(Map<String, List<String>> categories) {
    final names = {
      for (final MapEntry(key: id, :value) in categories.entries)
        id: {for (final name in value) _nonEmptyName(name, 'category')},
    };
    if (names.isEmpty) return Future.value();
    return _metadata.run(
      () => _touching(names.keys, () async {
        final db = await _database;
        await db.transaction(() async {
          await db.batch((batch) {
            for (final MapEntry(key: id, :value) in names.entries) {
              batch.customStatement(
                'DELETE FROM series_categories WHERE series_id = ?',
                [id],
              );
              for (final name in value) {
                batch.customStatement(
                  'INSERT INTO series_categories (series_id, name) VALUES (?, ?)',
                  [id, name],
                );
              }
            }
          });
          await _journal(db, SyncRecordKind.membership, names.keys);
        });
      }),
    );
  }

  Future<void> renameSeries(String seriesId, String title) => _metadata.run(
    () => _touching([seriesId], () async {
      final db = await _database;
      await db.customStatement('UPDATE series SET title = ? WHERE id = ?', [
        _nonEmptyName(title, 'title'),
        seriesId,
      ]);
    }),
  );

  /// Every series row with its library flag, source and categories, without
  /// chapters or pages. What a sync cycle compares with the server.
  Future<List<LocalSyncSeries>> syncSeries() => _metadata.run(() async {
    final db = await _database;
    final categories = <String, List<String>>{};
    for (final row
        in await db
            .customSelect(
              'SELECT series_id, name FROM series_categories ORDER BY name',
            )
            .get()) {
      categories
          .putIfAbsent(row.read<String>('series_id'), () => [])
          .add(row.read<String>('name'));
    }
    return [
      for (final row
          in await db
              .customSelect(
                'SELECT id, title, in_library, source FROM series ORDER BY id',
              )
              .get())
        LocalSyncSeries(
          id: row.read<String>('id'),
          title: row.read<String>('title'),
          inLibrary: row.readNullable<int>('in_library') != 0,
          source: _decodeSeriesSource(row.readNullable<String>('source')),
          categories: categories[row.read<String>('id')] ?? const [],
        ),
    ];
  });

  /// The reading state of every chapter of [seriesId] this iPhone knows:
  /// saved chapters, chapters read online (History) and marked ones.
  /// Chapters with none of these are absent, which means unread.
  Future<Map<String, ChapterState>> syncChapterStates(
    String seriesId,
  ) => _metadata.run(() async {
    final db = await _database;
    final args = [Variable.withString(seriesId)];
    final marks = <String, ({bool read, bool bookmarked, String? pages})>{
      for (final row
          in await db
              .customSelect(
                'SELECT chapter_id, read, bookmarked, pages FROM chapter_marks '
                'WHERE series_id = ?',
                variables: args,
              )
              .get())
        row.read<String>('chapter_id'): (
          read: row.read<int>('read') != 0,
          bookmarked: row.read<int>('bookmarked') != 0,
          pages: row.readNullable<String>('pages'),
        ),
    };
    // A chapter both saved and read online keeps the later read.
    final reads = <String, ({int page, int? readAt, bool bookmarked})>{};
    void addRead(String id, int page, int? readAt, bool bookmarked) {
      final known = reads[id];
      final later =
          known == null || (readAt != null && (known.readAt ?? -1) < readAt);
      reads[id] = (
        page: later ? page : known.page,
        readAt: later ? readAt : known.readAt,
        bookmarked: bookmarked || (known?.bookmarked ?? false),
      );
    }

    for (final row
        in await db
            .customSelect(
              'SELECT chapter_id, progress, last_read_at FROM remote_history '
              'WHERE series_id = ?',
              variables: args,
            )
            .get()) {
      addRead(
        row.read<String>('chapter_id'),
        row.read<int>('progress'),
        switch (row.read<int>('last_read_at')) {
          0 => null,
          final at => at,
        },
        false,
      );
    }
    for (final row
        in await db
            .customSelect(
              'SELECT id, progress, bookmarked, last_read_at FROM chapters '
              'WHERE series_id = ? AND ready = 1',
              variables: args,
            )
            .get()) {
      final progress = row.read<int>('progress');
      final readAt = row.readNullable<int>('last_read_at');
      final bookmarked = row.read<int>('bookmarked') != 0;
      if (progress == 0 && readAt == null && !bookmarked) continue;
      addRead(row.read<String>('id'), progress, readAt, bookmarked);
    }
    return {
      for (final id in {...marks.keys, ...reads.keys})
        id: ChapterState(
          read: marks[id]?.read ?? false,
          page: reads[id]?.page ?? 0,
          bookmarked:
              (marks[id]?.bookmarked ?? false) ||
              (reads[id]?.bookmarked ?? false),
          bookmarkPages: marks[id]?.pages,
          readAt: switch (reads[id]?.readAt) {
            final int millis => DateTime.fromMillisecondsSinceEpoch(
              millis,
              isUtc: true,
            ),
            null => null,
          },
        ),
    };
  });

  /// Writes what a sync cycle pulled, in one transaction. Nothing of it goes
  /// to the sync outbox: these are the server's changes, not the reader's.
  Future<void> applySync(LocalSyncWrite write) => _metadata.run(() async {
    if (write.isEmpty) return;
    final db = await _database;
    await db.transaction(() async {
      for (final series in write.series) {
        if (series.inLibrary) {
          await db.customStatement(
            '''
            INSERT INTO series (id, title, source, in_library)
            VALUES (?, ?, ?, 1)
            ON CONFLICT(id) DO UPDATE SET in_library = 1,
              source = COALESCE(excluded.source, series.source)
            ''',
            [
              series.id,
              _nonEmptyName(series.title, 'title'),
              _encodeSeriesSource(series.source),
            ],
          );
        } else {
          await db.customStatement(
            'UPDATE series SET in_library = 0 WHERE id = ?',
            [series.id],
          );
        }
      }
      for (final name in write.categories) {
        await db.customStatement(
          'INSERT OR IGNORE INTO categories (name) VALUES (?)',
          [_nonEmptyName(name, 'category')],
        );
      }
      for (final entry in write.memberships.entries) {
        final exists = await db
            .customSelect(
              'SELECT 1 FROM series WHERE id = ?',
              variables: [Variable.withString(entry.key)],
            )
            .getSingleOrNull();
        if (exists == null) continue;
        await db.customStatement(
          'DELETE FROM series_categories WHERE series_id = ?',
          [entry.key],
        );
        for (final name in entry.value) {
          await db.customStatement(
            'INSERT OR IGNORE INTO series_categories (series_id, name) '
            'SELECT ?, name FROM categories WHERE name = ?',
            [entry.key, name],
          );
        }
      }
      for (final chapter in write.chapters) {
        final state = chapter.state;
        await db.customStatement(
          '''
          INSERT INTO chapter_marks
            (series_id, chapter_id, read, bookmarked, pages)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(series_id, chapter_id) DO UPDATE SET
            read = excluded.read, bookmarked = excluded.bookmarked,
            pages = excluded.pages
          ''',
          [
            chapter.seriesId,
            chapter.chapterId,
            state.read ? 1 : 0,
            state.bookmarked ? 1 : 0,
            state.bookmarkPages,
          ],
        );
        final readAt = state.readAt?.millisecondsSinceEpoch;
        final saved = await db.customUpdate(
          '''
          UPDATE chapters SET progress = ?, bookmarked = ?, last_read_at = ?
          WHERE series_id = ? AND id = ? AND ready = 1
          ''',
          variables: [
            Variable.withInt(state.page),
            Variable.withInt(state.bookmarked ? 1 : 0),
            Variable(readAt),
            Variable.withString(chapter.seriesId),
            Variable.withString(chapter.chapterId),
          ],
        );
        if (saved > 0) continue;
        if (readAt == null && state.page == 0) {
          await db.customStatement(
            'DELETE FROM remote_history WHERE series_id = ? AND chapter_id = ?',
            [chapter.seriesId, chapter.chapterId],
          );
          continue;
        }
        await db.customStatement(
          '''
          INSERT INTO remote_history
            (series_id, series_title, source, chapter_id, chapter_title, progress, last_read_at)
          VALUES (?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(series_id, chapter_id) DO UPDATE SET
            source = COALESCE(excluded.source, remote_history.source),
            chapter_title = excluded.chapter_title,
            progress = excluded.progress,
            last_read_at = excluded.last_read_at
          ''',
          [
            chapter.seriesId,
            _nonEmptyName(chapter.seriesTitle, 'seriesTitle'),
            _encodeSeriesSource(chapter.source),
            chapter.chapterId,
            _nonEmptyName(chapter.chapterTitle, 'chapterTitle'),
            state.page,
            readAt ?? 0,
          ],
        );
      }
      for (final MapEntry(key: id, value: meta) in write.seriesMeta.entries) {
        final seen = <String>{};
        final tags = [
          for (final tag in meta.tags.map((tag) => tag.trim()))
            if (tag.isNotEmpty &&
                tag.length <= 64 &&
                seen.add(tag.toLowerCase()))
              tag,
        ].take(64).toList();
        final notes = meta.notes ?? '';
        await db.customStatement(
          '''
          INSERT INTO series_meta (series_id, rating, notes, tags, edits)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(series_id) DO UPDATE SET
            rating = excluded.rating, notes = excluded.notes,
            tags = excluded.tags, edits = excluded.edits
          ''',
          [
            id,
            (meta.rating ?? 0).clamp(0, 5),
            notes.length > _maxNotesLength
                ? notes.substring(0, _maxNotesLength)
                : notes,
            jsonEncode(tags),
            jsonEncode(_cleanEdits(meta.edits)),
          ],
        );
      }
      await _removeEmptySeries(db);
    });
  });

  /// Removes a series sync stood in for while only its server read it: its
  /// row, History, marks, meta and categories. The real series replaces it
  /// and pulls the same state. Chapters saved here keep the row.
  Future<void> forgetSyncPlaceholder(String seriesId) =>
      _metadata.run(() async {
        final db = await _database;
        await db.transaction(() async {
          for (final table in const [
            'remote_history',
            'chapter_marks',
            'series_meta',
            'series_categories',
            'mihon_links',
          ]) {
            await db.customStatement('DELETE FROM $table WHERE series_id = ?', [
              seriesId,
            ]);
          }
          await db.customStatement(
            'UPDATE series SET in_library = 0 WHERE id = ?',
            [seriesId],
          );
          await db.customStatement(
            'DELETE FROM series WHERE id = ? AND NOT EXISTS '
            '(SELECT 1 FROM chapters WHERE chapters.series_id = series.id)',
            [seriesId],
          );
        });
      });

  /// Turns a series sync stood in for while only its server read it into
  /// the regular series [seriesId] of [source], once its extension is here:
  /// the library flag, categories, marks, History and meta move along. An
  /// existing [seriesId] keeps what it has. Nothing goes to the outbox.
  Future<void> adoptSyncPlaceholder(
    String placeholderId, {
    required String seriesId,
    required LocalSeriesSource source,
  }) => _metadata.run(() async {
    final db = await _database;
    final encoded = _encodeSeriesSource(source);
    await db.transaction(() async {
      await db.customStatement(
        '''
        INSERT INTO series (id, title, source, in_library)
        SELECT ?, title, ?, in_library FROM series WHERE id = ?
        ON CONFLICT(id) DO UPDATE SET
          in_library = MAX(
            COALESCE(series.in_library, 0),
            COALESCE(excluded.in_library, 0)
          ),
          source = excluded.source
        ''',
        [seriesId, encoded, placeholderId],
      );
      for (final table in const [
        'series_categories',
        'chapter_marks',
        'series_meta',
        'mihon_links',
        'chapters',
      ]) {
        await db.customStatement(
          'UPDATE OR IGNORE $table SET series_id = ? WHERE series_id = ?',
          [seriesId, placeholderId],
        );
        await db.customStatement('DELETE FROM $table WHERE series_id = ?', [
          placeholderId,
        ]);
      }
      await db.customStatement(
        'UPDATE OR IGNORE remote_history SET series_id = ?, source = ? '
        'WHERE series_id = ?',
        [seriesId, encoded, placeholderId],
      );
      await db.customStatement(
        'DELETE FROM remote_history WHERE series_id = ?',
        [placeholderId],
      );
      await db.customStatement('DELETE FROM series WHERE id = ?', [
        placeholderId,
      ]);
    });
    // The server's cover, kept under the placeholder.
    final from = sourceCoverFile(placeholderId);
    final to = sourceCoverFile(seriesId);
    if (await from.exists() && !await to.exists()) {
      await to.parent.create(recursive: true);
      await from.rename(to.path);
      (_keptCovers ??= {})
        ..remove(p.basename(from.path))
        ..add(p.basename(to.path));
    }
  });

  /// Exports library, category and reading metadata, History and the marks of
  /// chapters read online included. Page files stay on the device.
  Future<void> exportMetadata(File destination) async {
    final contents = await _metadata.run(() async {
      final db = await _database;
      final categories = await db
          .customSelect('SELECT name FROM categories')
          .get();
      final memberships = await db
          .customSelect('SELECT series_id, name FROM series_categories')
          .get();
      final chapters = await db.customSelect('''
        SELECT series_id, id, fingerprint, progress, bookmarked, last_read_at,
          place
        FROM chapters WHERE ready = 1
        ''').get();
      final bookBookmarks = <(String, String), List<Map<String, Object?>>>{};
      for (final row
          in await db
              .customSelect('SELECT * FROM book_bookmarks ORDER BY created_at')
              .get()) {
        (bookBookmarks[(
                  row.read<String>('series_id'),
                  row.read<String>('chapter_id'),
                )] ??=
                [])
            .add({
              'place': row.read<String>('place'),
              'label': row.read<String>('label'),
              'percent': row.read<int>('percent'),
              'created_at': row.read<int>('created_at'),
            });
      }
      final favorites = await db.customSelect('''
        SELECT id, title, source FROM series WHERE in_library = 1 AND source IS NOT NULL
        ''').get();
      // Rating, notes, tags and edits; picked covers are files and stay out.
      final seriesMeta = await db.customSelect('''
        SELECT series_id, rating, notes, tags, edits FROM series_meta
        WHERE rating > 0 OR notes != '' OR tags != '[]' OR edits != '{}'
        ''').get();
      // By series and as bare ids: a large library has a mark per chapter.
      final marks = <String, Map<String, Object>>{};
      for (final row in await db.customSelect('''
        SELECT series_id, chapter_id, MAX(read) AS read,
          MAX(bookmarked) AS bookmarked, MAX(pages) AS pages
        FROM (
          SELECT series_id, chapter_id, read, bookmarked, pages
          FROM chapter_marks
          UNION ALL
          SELECT series_id, id, 0, 1, NULL FROM chapters
          WHERE ready = 1 AND bookmarked = 1
        )
        GROUP BY series_id, chapter_id
        ''').get()) {
        final id = row.read<String>('chapter_id');
        for (final mark in const ['read', 'bookmarked']) {
          if (row.read<int>(mark) == 0) continue;
          final series = marks[row.read<String>('series_id')] ??= {};
          ((series[mark] ??= <String>[]) as List<String>).add(id);
        }
        if (row.readNullable<String>('pages') case final pages?) {
          final series = marks[row.read<String>('series_id')] ??= {};
          ((series['pages'] ??= <String, List<int>>{})
              as Map<String, List<int>>)[id] = bookmarkPagesOf(pages).toList();
        }
      }
      // A saved chapter keeps its History on itself. It goes along here too,
      // for a device that only reads it online.
      final history = <String, Map<String, Object?>>{};
      for (final row in await db.customSelect('''
        SELECT series_id, series_title, source, chapter_id, chapter_title,
          progress, page_count, last_read_at
        FROM remote_history
        UNION ALL
        SELECT series.id, series.title, series.source, chapters.id,
          chapters.title, chapters.progress,
          $_chapterLengthSql, chapters.last_read_at
        FROM chapters JOIN series ON series.id = chapters.series_id
        WHERE chapters.ready = 1 AND chapters.last_read_at IS NOT NULL
          AND series.source IS NOT NULL
        ORDER BY last_read_at DESC
        ''').get()) {
        final seriesId = row.read<String>('series_id');
        final series = history[seriesId] ??= {
          'id': seriesId,
          'title': row.read<String>('series_title'),
          'source': _decodeSeriesSource(
            row.readNullable<String>('source'),
          )?.toJson(includeCover: false),
          'chapters': <String, Object?>{},
        };
        // Newest first, so a chapter kept in both places keeps its last read.
        (series['chapters']! as Map<String, Object?>).putIfAbsent(
          row.read<String>('chapter_id'),
          () => {
            'title': row.read<String>('chapter_title'),
            'progress': row.read<int>('progress'),
            'pages': row.readNullable<int>('page_count'),
            'last_read_at': row.read<int>('last_read_at'),
          },
        );
      }
      return {
        'format': 'kuchie.local.metadata',
        'version': 3,
        'categories': categories
            .map((row) => row.read<String>('name'))
            .toList(),
        'memberships': memberships.map((row) => row.data).toList(),
        'chapters': [
          for (final row in chapters)
            {
              ...row.data,
              'book_bookmarks':
                  ?bookBookmarks[(
                    row.read<String>('series_id'),
                    row.read<String>('id'),
                  )],
            },
        ],
        'favorites': [
          for (final row in favorites)
            {
              'id': row.read<String>('id'),
              'title': row.read<String>('title'),
              'source': _decodeSeriesSource(
                row.read<String>('source'),
              )!.toJson(includeCover: false),
            },
        ],
        'seriesMeta': [
          for (final row in seriesMeta)
            {
              'series_id': row.read<String>('series_id'),
              'rating': row.read<int>('rating'),
              'notes': row.read<String>('notes'),
              'tags': _decodeTags(row.read<String>('tags')),
              'edits': _decodeEdits(row.read<String>('edits')),
            },
        ],
        // Left out of the version: an older Kuchie reads past them.
        'marks': marks,
        'history': history.values.toList(),
      };
    });
    final staging = File('${destination.path}.${const Uuid().v4()}.part');
    try {
      final bytes = await _encodeBackup(contents);
      if (bytes.length > _maxBackupBytes) {
        throw const FormatException('The metadata backup is too large.');
      }
      await staging.writeAsBytes(bytes, flush: true);
      await staging.rename(destination.path);
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  /// Restores library favorites and merges what was read and marked. Chapters
  /// that aren't saved here keep it where online reads do.
  Future<({int restored, int skipped})> restoreMetadata(File source) async {
    final input = await source.open();
    late final _MetadataBackup backup;
    try {
      final length = await input.length();
      if (length > _maxBackupBytes) {
        throw const FormatException('The metadata backup is too large.');
      }
      backup = await _parseBackup(await input.read(length));
    } finally {
      await input.close();
    }
    return _metadata.run(() async {
      final db = await _database;
      final rows = await db.customSelect('''
        SELECT series_id, id, fingerprint, page_names, document
        FROM chapters WHERE ready = 1
        ''').get();
      final byId = <(String, String), QueryRow>{};
      final byFingerprint = <String, List<QueryRow>>{};
      for (final row in rows) {
        byId[(row.read<String>('series_id'), row.read<String>('id'))] = row;
        final fingerprint = row.readNullable<String>('fingerprint');
        if (fingerprint != null) {
          byFingerprint.putIfAbsent(fingerprint, () => []).add(row);
        }
      }
      final existingFavorites = (await db.customSelect('''
        SELECT id FROM series WHERE in_library IS NULL OR in_library = 1
        ''').get()).map((row) => row.read<String>('id')).toSet();
      final existingSeries = <String>{};
      // Series an extension can open: their chapters need no files here.
      final online = {
        for (final favorite in backup.favorites) favorite.id,
        for (final series in backup.history)
          if (series.source != null) series.id,
      };
      for (final row
          in await db
              .customSelect(
                'SELECT id, source IS NOT NULL AS online FROM series',
              )
              .get()) {
        final id = row.read<String>('id');
        existingSeries.add(id);
        if (row.read<int>('online') != 0) online.add(id);
      }
      final matchedSeries = <String, Set<String>>{};
      final restoredChapters = <String>{};
      // Where a backed-up chapter is here; null for a file that isn't.
      final places = <(String, String), (String, String)?>{};
      (String, String)? placeOf(String seriesId, String id) {
        final key = (seriesId, id);
        return places.containsKey(key) ? places[key] : key;
      }

      // Bookmarked here already; the backup's pages join these.
      final bookmarks = <(String, String), Set<int>>{};
      if (backup.marks.any((mark) => mark.pages.isNotEmpty)) {
        for (final row in await db.customSelect('''
          SELECT series_id, chapter_id, MAX(pages) AS pages FROM (
            SELECT series_id, chapter_id, pages FROM chapter_marks
            WHERE bookmarked = 1
            UNION ALL
            SELECT series_id, id, NULL FROM chapters
            WHERE ready = 1 AND bookmarked = 1
          )
          GROUP BY series_id, chapter_id
          ''').get()) {
          bookmarks[(
            row.read<String>('series_id'),
            row.read<String>('chapter_id'),
          )] = decodeBookmarks(
            isBookmarked: true,
            pages: row.readNullable<String>('pages'),
          );
        }
      }
      final journals = _journals();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.batch((batch) {
        for (final name in backup.categories) {
          batch.customStatement(
            'INSERT OR IGNORE INTO categories (name) VALUES (?)',
            [name],
          );
        }
        for (final favorite in backup.favorites) {
          final id = favorite.id;
          if (!existingSeries.contains(id) || existingFavorites.contains(id)) {
            matchedSeries.putIfAbsent(id, () => {}).add(id);
          }
          batch.customStatement(
            '''
            INSERT INTO series (id, title, in_library, source) VALUES (?, ?, 1, ?)
            ON CONFLICT(id) DO UPDATE SET in_library = 1,
              source = COALESCE(series.source, excluded.source)
            WHERE series.in_library IS NULL
            ''',
            [id, favorite.title, _encodeSeriesSource(favorite.source)],
          );
        }
        for (final chapter in backup.chapters) {
          final row =
              byId[(chapter.seriesId, chapter.id)] ??
              byFingerprint[chapter.fingerprint]?.singleOrNull;
          if (row == null) {
            if (!online.contains(chapter.seriesId)) {
              places[(chapter.seriesId, chapter.id)] = null;
            }
            continue;
          }
          final seriesId = row.read<String>('series_id');
          final id = row.read<String>('id');
          matchedSeries.putIfAbsent(chapter.seriesId, () => {}).add(seriesId);
          places[(chapter.seriesId, chapter.id)] = (seriesId, id);
          restoredChapters.add(chapterStateKey(seriesId, id));
          if (chapter.bookmarked) {
            batch.customStatement(
              'UPDATE chapters SET bookmarked = 1 WHERE series_id = ? AND id = ?',
              [seriesId, id],
            );
          }
          for (final bookmark in chapter.bookBookmarks) {
            batch.customStatement(_insertBookBookmark, [
              seriesId,
              id,
              bookmark.place,
              bookmark.label,
              bookmark.percent,
              bookmark.createdAt.millisecondsSinceEpoch,
            ]);
          }
          final lastReadAt = chapter.lastReadAt;
          if (lastReadAt != null) {
            batch.customStatement(
              '''
              UPDATE chapters SET progress = ?, last_read_at = ?,
                place = COALESCE(?, place)
              WHERE series_id = ? AND id = ? AND (last_read_at IS NULL OR last_read_at < ?)
              ''',
              [
                chapter.progress.clamp(0, _chapterLength(row) - 1),
                lastReadAt,
                chapter.place,
                seriesId,
                id,
                lastReadAt,
              ],
            );
          }
        }
        for (final mark in backup.marks) {
          final place = placeOf(mark.seriesId, mark.id);
          if (place == null) continue;
          final (seriesId, id) = place;
          restoredChapters.add(chapterStateKey(seriesId, id));
          batch.customStatement(
            '''
            INSERT INTO chapter_marks
              (series_id, chapter_id, read, bookmarked, pages)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(series_id, chapter_id) DO UPDATE SET
              read = MAX(chapter_marks.read, excluded.read),
              bookmarked = MAX(chapter_marks.bookmarked, excluded.bookmarked),
              pages = COALESCE(excluded.pages, chapter_marks.pages)
            ''',
            [
              seriesId,
              id,
              mark.read ? 1 : 0,
              mark.bookmarked ? 1 : 0,
              mark.pages.isEmpty
                  ? null
                  : encodeBookmarks({...?bookmarks[place], ...mark.pages}),
            ],
          );
          if (mark.bookmarked && byId.containsKey(place)) {
            batch.customStatement(
              'UPDATE chapters SET bookmarked = 1 WHERE series_id = ? AND id = ?',
              [seriesId, id],
            );
          }
        }
        for (final series in backup.history) {
          final source = _encodeSeriesSource(series.source);
          for (final chapter in series.chapters) {
            final place = placeOf(series.id, chapter.id);
            if (place == null) continue;
            final (seriesId, id) = place;
            restoredChapters.add(chapterStateKey(seriesId, id));
            if (byId[place] case final saved?) {
              final pages = _chapterLength(saved);
              batch.customStatement(
                '''
                UPDATE chapters SET progress = ?, last_read_at = ?
                WHERE series_id = ? AND id = ?
                  AND (last_read_at IS NULL OR last_read_at < ?)
                ''',
                [
                  chapter.progress.clamp(0, pages < 1 ? 0 : pages - 1),
                  chapter.lastReadAt,
                  seriesId,
                  id,
                  chapter.lastReadAt,
                ],
              );
              continue;
            }
            batch.customStatement(
              '''
              INSERT INTO remote_history
                (series_id, series_title, source, chapter_id, chapter_title, progress, page_count, last_read_at)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?)
              ON CONFLICT(series_id, chapter_id) DO UPDATE SET
                progress = excluded.progress,
                page_count = COALESCE(excluded.page_count, remote_history.page_count),
                last_read_at = excluded.last_read_at
              WHERE excluded.last_read_at > remote_history.last_read_at
              ''',
              [
                seriesId,
                series.title,
                source,
                id,
                chapter.title,
                chapter.progress,
                chapter.pages,
                chapter.lastReadAt,
              ],
            );
          }
        }
        final members = <String>{};
        for (final (seriesId, name) in backup.memberships) {
          for (final matched in matchedSeries[seriesId] ?? const <String>{}) {
            members.add(matched);
            batch.customStatement(
              'INSERT OR IGNORE INTO series_categories (series_id, name) VALUES (?, ?)',
              [matched, name],
            );
          }
        }
        // Fills only what is empty here: a restore never overwrites a rating,
        // note, tag list or edit made since the backup.
        for (final meta in backup.seriesMeta) {
          batch.customStatement(
            '''
            INSERT INTO series_meta (series_id, rating, notes, tags, edits)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(series_id) DO UPDATE SET
              rating = CASE WHEN series_meta.rating = 0
                THEN excluded.rating ELSE series_meta.rating END,
              notes = CASE WHEN series_meta.notes = ''
                THEN excluded.notes ELSE series_meta.notes END,
              tags = CASE WHEN series_meta.tags = '[]'
                THEN excluded.tags ELSE series_meta.tags END,
              edits = json_patch(excluded.edits, series_meta.edits)
            ''',
            [
              meta.seriesId,
              meta.rating,
              meta.notes,
              jsonEncode(meta.tags),
              jsonEncode(_cleanEdits(meta.edits)),
            ],
          );
        }
        if (!journals) return;
        void journal(SyncRecordKind kind, Iterable<String> keys) {
          for (final key in keys) {
            batch.customStatement(_insertChange, [
              kind.storedName,
              key,
              SyncChangeOp.upsert.name,
              now,
            ]);
          }
        }

        journal(SyncRecordKind.category, {
          for (final name in backup.categories) categoryKey(name),
        });
        journal(SyncRecordKind.series, {
          for (final favorite in backup.favorites) favorite.id,
        });
        journal(SyncRecordKind.chapterState, restoredChapters);
        journal(SyncRecordKind.membership, members);
        journal(SyncRecordKind.seriesMeta, {
          for (final meta in backup.seriesMeta) meta.seriesId,
        });
      });
      return (
        restored: restoredChapters.length,
        skipped: backup.chapters.where((chapter) {
          final place = placeOf(chapter.seriesId, chapter.id);
          if (place == null) return true;
          // A chapter nobody read or marked has nothing to lose.
          return (chapter.bookmarked || chapter.lastReadAt != null) &&
              !restoredChapters.contains(chapterStateKey(place.$1, place.$2));
        }).length,
      );
    });
  }

  /// The Library and History as a Mihon backup needs them: categories by
  /// name, then each series with its notes, edits and chapter states.
  Future<({List<String> categories, List<LocalMihonSeries> series})>
  mihonSnapshot() => _metadata.run(() async {
    final db = await _database;
    Future<List<QueryRow>> rows(String sql) => db.customSelect(sql).get();
    final categories = [
      for (final row in await rows(
        'SELECT name FROM categories ORDER BY name COLLATE NOCASE, name',
      ))
        row.read<String>('name'),
    ];
    final memberships = <String, List<String>>{};
    for (final row in await rows(
      'SELECT series_id, name FROM series_categories',
    )) {
      memberships
          .putIfAbsent(row.read<String>('series_id'), () => [])
          .add(row.read<String>('name'));
    }
    final series =
        <String, ({String title, bool inLibrary, LocalSeriesSource? source})>{
          for (final row in await rows(
            // Imported files never set it, and are in the Library too.
            'SELECT id, title, source FROM series '
            'WHERE in_library IS NULL OR in_library = 1',
          ))
            row.read<String>('id'): (
              title: row.read<String>('title'),
              inLibrary: true,
              source: _decodeSeriesSource(row.readNullable<String>('source')),
            ),
        };
    final chapters = <String, Map<String, LocalMihonChapter>>{};
    LocalMihonChapter blank() => (
      title: null,
      read: false,
      bookmarked: false,
      progress: 0,
      lastReadAt: null,
    );
    void merge(
      String seriesId,
      String chapterId,
      LocalMihonChapter Function(LocalMihonChapter current) update,
    ) {
      final bySeries = chapters.putIfAbsent(seriesId, () => {});
      bySeries[chapterId] = update(bySeries[chapterId] ?? blank());
    }

    for (final row in await rows(
      'SELECT series_id, chapter_id, read, bookmarked FROM chapter_marks',
    )) {
      merge(
        row.read<String>('series_id'),
        row.read<String>('chapter_id'),
        (current) => (
          title: current.title,
          read: row.read<int>('read') != 0,
          bookmarked: row.read<int>('bookmarked') != 0,
          progress: current.progress,
          lastReadAt: current.lastReadAt,
        ),
      );
    }
    LocalMihonChapter Function(LocalMihonChapter) read(
      QueryRow row,
      String titleColumn, {
      bool bookmarked = false,
    }) => (current) {
      final lastReadAt = switch (row.readNullable<int>('last_read_at')) {
        0 => null,
        final at => at,
      };
      final newer =
          lastReadAt != null &&
          (current.lastReadAt == null || lastReadAt > current.lastReadAt!);
      return (
        title: current.title ?? row.read<String>(titleColumn),
        read: current.read,
        bookmarked: current.bookmarked || bookmarked,
        progress: newer || current.lastReadAt == null
            ? row.read<int>('progress')
            : current.progress,
        lastReadAt: newer ? lastReadAt : current.lastReadAt,
      );
    };
    for (final row in await rows('''
      SELECT series_id, id, title, progress, bookmarked, last_read_at
      FROM chapters WHERE ready = 1
      ''')) {
      merge(
        row.read<String>('series_id'),
        row.read<String>('id'),
        read(row, 'title', bookmarked: row.read<int>('bookmarked') != 0),
      );
    }
    for (final row in await rows('''
      SELECT series_id, series_title, source, chapter_id, chapter_title,
        progress, last_read_at
      FROM remote_history ORDER BY last_read_at DESC
      ''')) {
      final seriesId = row.read<String>('series_id');
      series.putIfAbsent(
        seriesId,
        () => (
          title: row.read<String>('series_title'),
          inLibrary: false,
          source: _decodeSeriesSource(row.readNullable<String>('source')),
        ),
      );
      merge(
        seriesId,
        row.read<String>('chapter_id'),
        read(row, 'chapter_title'),
      );
    }
    final meta = <String, LocalSeriesMeta>{
      for (final row in await rows(
        'SELECT series_id, notes, tags, edits FROM series_meta',
      ))
        row.read<String>('series_id'): LocalSeriesMeta(
          notes: row.read<String>('notes'),
          tags: _decodeTags(row.read<String>('tags')),
          edits: _decodeEdits(row.read<String>('edits')),
        ),
    };
    final links = <String, Map<String, LocalMihonLink>>{};
    for (final row in await rows(
      'SELECT series_id, chapter_id, url, name, scanlator, number '
      'FROM mihon_links',
    )) {
      links.putIfAbsent(row.read<String>('series_id'), () => {})[row
          .read<String>('chapter_id')] = (
        url: row.read<String>('url'),
        name: row.read<String>('name'),
        scanlator: row.readNullable<String>('scanlator'),
        number: row.readNullable<double>('number'),
      );
    }
    return (
      categories: categories,
      series: [
        for (final MapEntry(key: id, value: entry) in series.entries)
          LocalMihonSeries(
            id: id,
            title: entry.title,
            inLibrary: entry.inLibrary,
            source: entry.source,
            categories: memberships[id] ?? const [],
            meta: meta[id] ?? const LocalSeriesMeta(),
            chapters: chapters[id] ?? const {},
            links: links[id] ?? const {},
          ),
      ],
    );
  });

  /// Merges [series] from a Mihon backup. Nothing here is removed or
  /// unmarked: series join the Library, categories and memberships are
  /// added, chapters are only marked read or bookmarked, progress moves only
  /// to a later read, and notes fill only when empty. Returns how many
  /// series were new to the Library.
  Future<int> importMihon(List<LocalMihonImport> series) =>
      _metadata.run(() async {
        final db = await _database;
        final library = {
          for (final row
              in await db
                  .customSelect(
                    'SELECT id FROM series '
                    'WHERE in_library IS NULL OR in_library = 1',
                  )
                  .get())
            row.read<String>('id'),
        };
        final downloaded = <(String, String), int>{
          for (final row in await db.customSelect('''
            SELECT series_id, id, $_chapterLengthSql AS pages
            FROM chapters WHERE ready = 1
            ''').get())
            (row.read<String>('series_id'), row.read<String>('id')): row
                .read<int>('pages'),
        };
        // Matched without case, as sync keys categories.
        final categoryNames = {
          for (final row
              in await db.customSelect('SELECT name FROM categories').get())
            categoryKey(row.read<String>('name')): row.read<String>('name'),
        };
        final newCategories = <String>{};
        String categoryName(String name) =>
            categoryNames.putIfAbsent(categoryKey(name), () {
              newCategories.add(name);
              return name;
            });
        final journals = _journals();
        final now = DateTime.now().millisecondsSinceEpoch;
        var added = 0;
        final seriesKeys = <String>{};
        final memberKeys = <String>{};
        final chapterKeys = <String>{};
        final metaKeys = <String>{};
        await db.batch((batch) {
          for (final entry in series) {
            final source = _encodeSeriesSource(entry.source);
            if (entry.inLibrary) {
              if (!library.contains(entry.id)) added++;
              seriesKeys.add(entry.id);
              batch.customStatement(
                '''
                INSERT INTO series (id, title, in_library, source) VALUES (?, ?, 1, ?)
                ON CONFLICT(id) DO UPDATE SET in_library = 1,
                  source = COALESCE(series.source, excluded.source)
                ''',
                [entry.id, entry.title, source],
              );
              for (final name in entry.categories) {
                final category = categoryName(name);
                batch
                  ..customStatement(
                    'INSERT OR IGNORE INTO categories (name) VALUES (?)',
                    [category],
                  )
                  ..customStatement(
                    'INSERT OR IGNORE INTO series_categories (series_id, name) '
                    'VALUES (?, ?)',
                    [entry.id, category],
                  );
                memberKeys.add(entry.id);
              }
            }
            for (final chapter in entry.chapters) {
              final key = chapterStateKey(entry.id, chapter.id);
              final pages = downloaded[(entry.id, chapter.id)];
              if (chapter.read || chapter.bookmarked) {
                chapterKeys.add(key);
                batch.customStatement(
                  '''
                  INSERT INTO chapter_marks (series_id, chapter_id, read, bookmarked)
                  VALUES (?, ?, ?, ?)
                  ON CONFLICT(series_id, chapter_id) DO UPDATE SET
                    read = MAX(chapter_marks.read, excluded.read),
                    bookmarked = MAX(chapter_marks.bookmarked, excluded.bookmarked)
                  ''',
                  [
                    entry.id,
                    chapter.id,
                    chapter.read ? 1 : 0,
                    chapter.bookmarked ? 1 : 0,
                  ],
                );
                if (chapter.bookmarked && pages != null) {
                  batch.customStatement(
                    'UPDATE chapters SET bookmarked = 1 '
                    'WHERE series_id = ? AND id = ?',
                    [entry.id, chapter.id],
                  );
                }
              }
              final lastReadAt = chapter.lastReadAt;
              if (lastReadAt == null || lastReadAt <= 0) continue;
              chapterKeys.add(key);
              if (pages != null) {
                // A saved chapter keeps its History on the chapter itself.
                batch.customStatement(
                  '''
                  UPDATE chapters SET progress = ?, last_read_at = ?
                  WHERE series_id = ? AND id = ?
                    AND (last_read_at IS NULL OR last_read_at < ?)
                  ''',
                  [
                    chapter.progress.clamp(0, pages < 1 ? 0 : pages - 1),
                    lastReadAt,
                    entry.id,
                    chapter.id,
                    lastReadAt,
                  ],
                );
                continue;
              }
              batch.customStatement(
                '''
                INSERT INTO remote_history
                  (series_id, series_title, source, chapter_id, chapter_title, progress, page_count, last_read_at)
                VALUES (?, ?, ?, ?, ?, ?, NULL, ?)
                ON CONFLICT(series_id, chapter_id) DO UPDATE SET
                  progress = excluded.progress,
                  chapter_title = excluded.chapter_title,
                  last_read_at = excluded.last_read_at
                WHERE excluded.last_read_at > remote_history.last_read_at
                ''',
                [
                  entry.id,
                  entry.title,
                  source,
                  chapter.id,
                  chapter.title,
                  chapter.progress < 0 ? 0 : chapter.progress,
                  lastReadAt,
                ],
              );
            }
            for (final MapEntry(key: chapterId, value: link)
                in entry.links.entries) {
              batch.customStatement(
                '''
                INSERT INTO mihon_links
                  (series_id, chapter_id, url, name, scanlator, number)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(series_id, chapter_id) DO UPDATE SET
                  url = excluded.url,
                  name = excluded.name,
                  scanlator = excluded.scanlator,
                  number = excluded.number
                ''',
                [
                  entry.id,
                  chapterId,
                  link.url,
                  link.name,
                  link.scanlator,
                  link.number,
                ],
              );
            }
            if (entry.notes.trim().isNotEmpty) {
              metaKeys.add(entry.id);
              batch.customStatement(
                '''
                INSERT INTO series_meta (series_id, notes) VALUES (?, ?)
                ON CONFLICT(series_id) DO UPDATE SET
                  notes = CASE WHEN series_meta.notes = ''
                    THEN excluded.notes ELSE series_meta.notes END
                ''',
                [entry.id, entry.notes],
              );
            }
          }
          if (!journals) return;
          void journal(SyncRecordKind kind, Iterable<String> keys) {
            for (final key in keys) {
              batch.customStatement(_insertChange, [
                kind.storedName,
                key,
                SyncChangeOp.upsert.name,
                now,
              ]);
            }
          }

          journal(SyncRecordKind.category, newCategories.map(categoryKey));
          journal(SyncRecordKind.series, seriesKeys);
          journal(SyncRecordKind.membership, memberKeys);
          journal(SyncRecordKind.chapterState, chapterKeys);
          journal(SyncRecordKind.seriesMeta, metaKeys);
        });
        return added;
      });

  /// Deletes what the reader chose in Delete data, for a fresh start with
  /// sync off. [library]: the Library, categories, History, reading
  /// progress, marks, ratings, tags, notes, custom covers and sync's
  /// records. [downloads]: every saved and imported chapter. Series that
  /// keep neither go entirely.
  Future<void> erase({required bool library, required bool downloads}) =>
      _metadata.run(() async {
        if (!library && !downloads) return;
        final db = await _database;
        await db.transaction(() async {
          if (downloads) await db.customStatement('DELETE FROM chapters');
          if (library) {
            for (final table in const [
              'series_categories',
              'categories',
              'remote_history',
              'series_meta',
              'chapter_marks',
              'mihon_links',
              'sync_changes',
              'sync_links',
              'sync_base',
              'sync_transfers',
            ]) {
              await db.customStatement('DELETE FROM $table');
            }
            await db.customStatement(
              'UPDATE chapters SET progress = 0, bookmarked = 0, '
              'last_read_at = NULL, place = NULL',
            );
            await db.customStatement('DELETE FROM book_bookmarks');
            await db.customStatement('UPDATE series SET in_library = 0');
          }
          await db.customStatement(
            'DELETE FROM series WHERE (in_library IS NULL OR in_library = 0) '
            'AND NOT EXISTS '
            '(SELECT 1 FROM chapters WHERE chapters.series_id = series.id)',
          );
        });
        Future<void> empty(Directory folder) async {
          await discardFolder(folder);
          await folder.create(recursive: true);
        }

        if (downloads) {
          await empty(_pages);
          await empty(_downloads);
          await empty(_imports);
          await discardFolder(drawnPagesRoot(Directory.systemTemp));
        }
        if (library) {
          // Custom covers; kept source covers stay for Covers and cache.
          try {
            if (await updatesFile.exists()) await updatesFile.delete();
            if (await _covers.exists()) {
              await for (final entry in _covers.list()) {
                if (entry is File) await entry.delete();
              }
            }
          } on FileSystemException {
            // Left over covers are never shown without their series.
          }
        }
      });

  Future<void> removeChapter(String seriesId, String chapterId) {
    final id = _downloadId(seriesId, chapterId);
    return _withTransfer(
      id,
      () => _metadata.run(() async {
        final db = await _database;
        final row = await db
            .customSelect(
              'SELECT storage, document FROM chapters '
              'WHERE series_id = ? AND id = ?',
              variables: [
                Variable.withString(seriesId),
                Variable.withString(chapterId),
              ],
            )
            .getSingleOrNull();
        if (row != null) {
          await db.transaction(() async {
            await _keepReadingState(db, seriesId, chapterId);
            await db.customStatement(
              'DELETE FROM chapters WHERE series_id = ? AND id = ?',
              [seriesId, chapterId],
            );
            await _removeEmptySeries(db);
          });
          final stored = Directory(
            p.join(_pages.path, row.read<String>('storage')),
          );
          await discardFolder(stored);
          final document = LocalDocument.decode(
            row.readNullable<String>('document'),
            stored.path,
          );
          if (document?.kind == DocumentKind.pdf) {
            await discardFolder(drawnPagesFolder(row.read<String>('storage')));
            await onPdfRemoved?.call(chapterId);
          }
        }
        await discardFolder(Directory(p.join(_downloads.path, id)));
      }),
    );
  }
}

/// A series row as sync compares it: no chapters, no pages.
class LocalSyncSeries {
  const LocalSyncSeries({
    required this.id,
    required this.title,
    required this.inLibrary,
    this.source,
    this.categories = const [],
  });

  final String id;
  final String title;
  final bool inLibrary;
  final LocalSeriesSource? source;

  /// Category names, as the reader typed them.
  final List<String> categories;
}

/// A series a sync cycle adds to or takes off the library.
class LocalSyncSeriesWrite {
  const LocalSyncSeriesWrite({
    required this.id,
    required this.title,
    required this.inLibrary,
    this.source,
  });

  final String id;
  final String title;
  final bool inLibrary;
  final LocalSeriesSource? source;
}

/// A chapter's reading state a sync cycle pulled.
class LocalSyncChapterWrite {
  const LocalSyncChapterWrite({
    required this.seriesId,
    required this.seriesTitle,
    required this.chapterId,
    required this.chapterTitle,
    required this.state,
    this.source,
  });

  final String seriesId;
  final String seriesTitle;
  final LocalSeriesSource? source;
  final String chapterId;
  final String chapterTitle;
  final ChapterState state;
}

/// Everything one sync cycle writes to the catalog, applied at once.
class LocalSyncWrite {
  const LocalSyncWrite({
    this.series = const [],
    this.categories = const {},
    this.memberships = const {},
    this.chapters = const [],
    this.seriesMeta = const {},
  });

  final List<LocalSyncSeriesWrite> series;

  /// Series id → its rating, tags and notes, replacing the old ones.
  final Map<String, SeriesMeta> seriesMeta;

  /// Category names to create when missing.
  final Set<String> categories;

  /// Series id → the category names it belongs to, replacing the old ones.
  final Map<String, Set<String>> memberships;
  final List<LocalSyncChapterWrite> chapters;

  bool get isEmpty =>
      series.isEmpty &&
      categories.isEmpty &&
      memberships.isEmpty &&
      chapters.isEmpty &&
      seriesMeta.isEmpty;
}

typedef _MarkBackup = ({
  String seriesId,
  String id,
  bool read,
  bool bookmarked,

  /// Bookmarked pages; empty for a chapter bookmarked as a whole.
  Set<int> pages,
});

typedef _HistoryBackup = ({
  String id,
  String title,
  LocalSeriesSource? source,
  List<({String id, String title, int progress, int? pages, int lastReadAt})>
  chapters,
});

typedef _ChapterMetadata = ({
  String seriesId,
  String id,
  String? fingerprint,
  int progress,
  bool bookmarked,
  int? lastReadAt,

  /// Where a book was left.
  String? place,
  List<BookBookmark> bookBookmarks,
});

typedef _FavoriteMetadata = ({
  String id,
  String title,
  LocalSeriesSource source,
});

typedef _SeriesMetaBackup = ({
  String seriesId,
  int rating,
  String notes,
  List<String> tags,
  Map<String, String> edits,
});

class _MetadataBackup {
  _MetadataBackup(
    this.categories,
    this.memberships,
    this.chapters,
    this.favorites,
    this.seriesMeta,
    this.marks,
    this.history,
  );

  final Set<String> categories;
  final List<(String, String)> memberships;
  final List<_ChapterMetadata> chapters;
  final List<_FavoriteMetadata> favorites;
  final List<_SeriesMetaBackup> seriesMeta;

  /// Empty in backups from before Kuchie kept them.
  final List<_MarkBackup> marks;
  final List<_HistoryBackup> history;

  factory _MetadataBackup.parse(List<int> bytes) {
    const invalid = FormatException('Invalid Kuchie Local metadata backup.');
    if (bytes.length > _maxBackupBytes) throw invalid;
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded case {
      'format': 'kuchie.local.metadata',
      'version': final int version,
      'categories': List<dynamic> savedCategories,
      'memberships': List<dynamic> savedMemberships,
      'chapters': List<dynamic> savedChapters,
    } when version >= 1 && version <= 3) {
      final categories = <String>{};
      for (final name in savedCategories) {
        if (name is! String || name.trim().isEmpty || name.trim() != name) {
          throw invalid;
        }
        categories.add(name);
      }
      final memberships = <(String, String)>[];
      for (final row in savedMemberships) {
        if (row case {
          'series_id': String id,
          'name': String name,
        } when id.isNotEmpty && categories.contains(name)) {
          memberships.add((id, name));
        } else {
          throw invalid;
        }
      }
      final chapters = <_ChapterMetadata>[];
      final seen = <(String, String)>{};
      for (final row in savedChapters) {
        if (row
            case {
              'series_id': String seriesId,
              'id': String id,
              'fingerprint': final String? fingerprint,
              'progress': int progress,
              'bookmarked': int bookmarked,
              'last_read_at': final int? lastReadAt,
            }
            when seriesId.isNotEmpty &&
                id.isNotEmpty &&
                progress >= 0 &&
                (bookmarked == 0 || bookmarked == 1) &&
                (lastReadAt == null || lastReadAt >= 0) &&
                seen.add((seriesId, id))) {
          chapters.add((
            seriesId: seriesId,
            id: id,
            fingerprint: fingerprint,
            progress: progress,
            bookmarked: bookmarked == 1,
            lastReadAt: lastReadAt,
            place: switch (row['place']) {
              final String place when place.length <= _maxPlaceLength => place,
              _ => null,
            },
            bookBookmarks: _parseBookBookmarks(row['book_bookmarks']),
          ));
        } else {
          throw invalid;
        }
      }
      final favorites = <_FavoriteMetadata>[];
      if (version >= 2) {
        final saved = decoded['favorites'];
        if (saved is! List<dynamic>) throw invalid;
        final seenFavorites = <String>{};
        for (final row in saved) {
          if (row
              case {
                'id': final String id,
                'title': final String title,
                'source': final Object source,
              }
              when id.isNotEmpty &&
                  id.length <= 2048 &&
                  title.trim().isNotEmpty &&
                  title.length <= 384 &&
                  seenFavorites.add(id)) {
            final parsed = LocalSeriesSource.fromJson(source);
            if (parsed == null) throw invalid;
            favorites.add((id: id, title: title, source: parsed));
          } else {
            throw invalid;
          }
        }
      }
      final seriesMeta = <_SeriesMetaBackup>[];
      if (version >= 3) {
        final saved = decoded['seriesMeta'];
        if (saved is! List<dynamic>) throw invalid;
        final seenMeta = <String>{};
        for (final row in saved) {
          if (row
              case {
                'series_id': final String id,
                'rating': final int rating,
                'notes': final String notes,
                'tags': final List<dynamic> tags,
                'edits': final Map<String, dynamic> edits,
              }
              when id.isNotEmpty &&
                  id.length <= 2048 &&
                  rating >= 0 &&
                  rating <= 5 &&
                  notes.length <= _maxNotesLength &&
                  seenMeta.add(id)) {
            seriesMeta.add((
              seriesId: id,
              rating: rating,
              notes: notes,
              tags: [
                for (final tag in tags.take(64))
                  if (tag is String && tag.trim().isNotEmpty) tag.trim(),
              ],
              edits: {
                for (final MapEntry(:key, :value) in edits.entries)
                  if (value is String) key: value,
              },
            ));
          } else {
            throw invalid;
          }
        }
      }
      return _MetadataBackup(
        categories,
        memberships,
        chapters,
        favorites,
        seriesMeta,
        _parseMarks(decoded['marks'] ?? const <String, Object?>{}, invalid),
        _parseHistory(decoded['history'] ?? const <Object?>[], invalid),
      );
    }
    throw invalid;
  }
}

List<_MarkBackup> _parseMarks(Object? saved, FormatException invalid) {
  if (saved is! Map<String, dynamic>) throw invalid;
  final marks = <_MarkBackup>[];
  for (final MapEntry(key: seriesId, value: series) in saved.entries) {
    if (seriesId.isEmpty || series is! Map<String, dynamic>) throw invalid;
    Set<String> ids(String mark) {
      final list = series[mark] ?? const <Object?>[];
      if (list is! List<dynamic>) throw invalid;
      return {
        for (final id in list)
          if (id is String && id.isNotEmpty) id else throw invalid,
      };
    }

    final read = ids('read');
    final bookmarked = ids('bookmarked');
    final pages = series['pages'] ?? const <String, Object?>{};
    if (pages is! Map<String, dynamic>) throw invalid;
    for (final id in {...read, ...bookmarked}) {
      marks.add((
        seriesId: seriesId,
        id: id,
        read: read.contains(id),
        bookmarked: bookmarked.contains(id),
        pages: bookmarked.contains(id)
            ? {
                for (final page
                    in (pages[id] as List<Object?>? ?? const <Object?>[]))
                  if (page is int && page >= wholeChapter) page,
              }
            : const {},
      ));
    }
  }
  return marks;
}

List<_HistoryBackup> _parseHistory(Object? saved, FormatException invalid) {
  if (saved is! List<dynamic>) throw invalid;
  return [
    for (final row in saved)
      if (row case {
        'id': final String id,
        'title': final String title,
        'source': final Object? source,
        'chapters': final Map<String, dynamic> chapters,
      } when id.isNotEmpty && title.trim().isNotEmpty)
        (
          id: id,
          title: title,
          source: source == null
              ? null
              : LocalSeriesSource.fromJson(source) ?? (throw invalid),
          chapters: [
            for (final MapEntry(key: chapterId, value: chapter)
                in chapters.entries)
              if (chapter
                  case {
                    'title': final String chapterTitle,
                    'progress': final int progress,
                    'pages': final int? pages,
                    'last_read_at': final int lastReadAt,
                  }
                  when chapterId.isNotEmpty &&
                      chapterTitle.trim().isNotEmpty &&
                      progress >= 0 &&
                      (pages == null || pages >= 0) &&
                      lastReadAt >= 0)
                (
                  id: chapterId,
                  title: chapterTitle,
                  progress: progress,
                  pages: pages,
                  lastReadAt: lastReadAt,
                )
              else
                throw invalid,
          ],
        )
      else
        throw invalid,
  ];
}

// A large library's backup is megabytes of JSON, so the screen never waits.
Future<Uint8List> _encodeBackup(Map<String, Object?> contents) =>
    Isolate.run(() => utf8.encode(jsonEncode(contents)));

Future<_MetadataBackup> _parseBackup(List<int> bytes) =>
    Isolate.run(() => _MetadataBackup.parse(bytes));

class _CatalogDatabase extends GeneratedDatabase {
  _CatalogDatabase(super.executor);

  /// Series whose id an upgrade changed, old → new; their covers follow.
  Map<String, String> movedSeries = const {};

  @override
  int get schemaVersion => 13;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement(
        'CREATE TABLE series (id TEXT PRIMARY KEY, title TEXT NOT NULL, in_library INTEGER, source TEXT)',
      );
      await customStatement('''
      CREATE TABLE chapters (
        series_id TEXT NOT NULL REFERENCES series(id),
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        storage TEXT NOT NULL UNIQUE,
        page_names TEXT NOT NULL,
        fingerprint TEXT,
        position INTEGER NOT NULL,
        ready INTEGER NOT NULL DEFAULT 0,
        progress INTEGER NOT NULL DEFAULT 0,
        bookmarked INTEGER NOT NULL DEFAULT 0,
        last_read_at INTEGER,
        document TEXT,
        place TEXT,
        PRIMARY KEY (series_id, id)
      )
      ''');
      await customStatement(
        'CREATE INDEX chapters_import_fingerprint ON chapters(fingerprint)',
      );
      await _createCategories();
      await _createRemoteHistory();
      await _createSeriesMeta();
      await _createChapterMarks();
      await _createSyncTables();
      await _createMihonLinks();
      await _createBookBookmarks();
    },
    onUpgrade: (_, from, to) async {
      await transaction(() async {
        if (from < 2) await _createCategories();
        if (from < 3) {
          final columns = {
            for (final row in await customSelect(
              'PRAGMA table_info(series)',
            ).get())
              row.read<String>('name'),
          };
          if (!columns.contains('in_library')) {
            await customStatement(
              'ALTER TABLE series ADD COLUMN in_library INTEGER',
            );
          }
          if (!columns.contains('source')) {
            await customStatement('ALTER TABLE series ADD COLUMN source TEXT');
          }
        }
        if (from < 4) await _createRemoteHistory();
        if (from < 5) await _createSeriesMeta();
        if (from < 6) await _createChapterMarks();
        if (from < 7) await _createSyncTables();
        if (from >= 4 && from < 8) {
          await customStatement(
            'ALTER TABLE remote_history ADD COLUMN page_count INTEGER',
          );
        }
        if (from < 9) movedSeries = await moveOldShinigamiSeries(this);
        if (from >= 5 && from < 10) {
          final columns = {
            for (final row in await customSelect(
              'PRAGMA table_info(series_meta)',
            ).get())
              row.read<String>('name'),
          };
          if (!columns.contains('edits')) {
            await customStatement(
              "ALTER TABLE series_meta ADD COLUMN edits TEXT NOT NULL DEFAULT '{}'",
            );
          }
        }
        if (from < 11) await _createMihonLinks();
        if (from < 12) {
          // Null for every chapter saved before: they are pictures.
          final columns = {
            for (final row in await customSelect(
              'PRAGMA table_info(chapters)',
            ).get())
              row.read<String>('name'),
          };
          for (final name in const ['document', 'place']) {
            if (columns.contains(name)) continue;
            await customStatement('ALTER TABLE chapters ADD COLUMN $name TEXT');
          }
          await _createBookBookmarks();
        }
        if (from >= 6 && from < 13) {
          final columns = {
            for (final row in await customSelect(
              'PRAGMA table_info(chapter_marks)',
            ).get())
              row.read<String>('name'),
          };
          if (!columns.contains('pages')) {
            await customStatement(
              'ALTER TABLE chapter_marks ADD COLUMN pages TEXT',
            );
          }
        }
      });
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  // The sync outbox, what each local key is called on a backend, the last
  // state both sides agreed on, and chapters waiting to move between them.
  // No foreign keys: sync also covers series that aren't saved here.
  Future<void> _createSyncTables() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_changes (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL,
        key TEXT NOT NULL,
        op TEXT NOT NULL,
        changed_at INTEGER NOT NULL
      )
      ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS sync_changes_key ON sync_changes(kind, key)',
    );
    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_links (
        backend TEXT NOT NULL,
        kind TEXT NOT NULL,
        local_key TEXT NOT NULL,
        remote_id TEXT NOT NULL,
        PRIMARY KEY (backend, kind, local_key)
      )
      ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS sync_links_remote ON sync_links(backend, kind, remote_id)',
    );
    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_base (
        backend TEXT NOT NULL,
        kind TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT NOT NULL,
        PRIMARY KEY (backend, kind, key)
      )
      ''');
    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_transfers (
        series_id TEXT NOT NULL,
        chapter_id TEXT NOT NULL,
        remote_chapter_id INTEGER,
        keep_local INTEGER NOT NULL,
        state TEXT NOT NULL,
        error TEXT,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (series_id, chapter_id)
      )
      ''');
  }

  // Places marked in imported books; they go with their chapter.
  Future<void> _createBookBookmarks() => customStatement('''
    CREATE TABLE IF NOT EXISTS book_bookmarks (
      series_id TEXT NOT NULL,
      chapter_id TEXT NOT NULL,
      place TEXT NOT NULL,
      label TEXT NOT NULL,
      percent INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      PRIMARY KEY (series_id, chapter_id, place),
      FOREIGN KEY (series_id, chapter_id)
        REFERENCES chapters(series_id, id) ON DELETE CASCADE
    )
    ''');

  // A Mihon import's chapter URLs: Kuchie's own ids are hashes, and only an
  // extension lists the URLs, slowly or not at all when it isn't here.
  Future<void> _createMihonLinks() => customStatement('''
    CREATE TABLE IF NOT EXISTS mihon_links (
      series_id TEXT NOT NULL,
      chapter_id TEXT NOT NULL,
      url TEXT NOT NULL,
      name TEXT NOT NULL,
      scanlator TEXT,
      number REAL,
      PRIMARY KEY (series_id, chapter_id)
    )
    ''');

  // No foreign key: ratings and notes also apply to series that aren't saved.
  // `pages` says which pages are bookmarked; null for the whole chapter.
  Future<void> _createChapterMarks() => customStatement('''
    CREATE TABLE IF NOT EXISTS chapter_marks (
      series_id TEXT NOT NULL,
      chapter_id TEXT NOT NULL,
      read INTEGER NOT NULL DEFAULT 0,
      bookmarked INTEGER NOT NULL DEFAULT 0,
      pages TEXT,
      PRIMARY KEY (series_id, chapter_id)
    )
    ''');

  Future<void> _createSeriesMeta() => customStatement('''
    CREATE TABLE IF NOT EXISTS series_meta (
      series_id TEXT PRIMARY KEY,
      rating INTEGER NOT NULL DEFAULT 0,
      notes TEXT NOT NULL DEFAULT '',
      tags TEXT NOT NULL DEFAULT '[]',
      cover TEXT,
      edits TEXT NOT NULL DEFAULT '{}'
    )
    ''');

  // No foreign key: History outlives the series row and its saved chapters.
  Future<void> _createRemoteHistory() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS remote_history (
        series_id TEXT NOT NULL,
        series_title TEXT NOT NULL,
        source TEXT,
        chapter_id TEXT NOT NULL,
        chapter_title TEXT NOT NULL,
        progress INTEGER NOT NULL DEFAULT 0,
        page_count INTEGER,
        last_read_at INTEGER NOT NULL,
        PRIMARY KEY (series_id, chapter_id)
      )
      ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS remote_history_read_at ON remote_history(last_read_at)',
    );
  }

  Future<void> _createCategories() async {
    await customStatement('CREATE TABLE categories (name TEXT PRIMARY KEY)');
    await customStatement('''
      CREATE TABLE series_categories (
        series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE,
        name TEXT NOT NULL REFERENCES categories(name) ON DELETE CASCADE,
        PRIMARY KEY (series_id, name)
      )
      ''');
    await customStatement(
      'CREATE INDEX series_categories_name ON series_categories(name)',
    );
  }
}

class _SerialOperations {
  Future<void> _tail = Future.value();
  int _size = 0;
  bool get isIdle => _size == 0;

  Future<T> run<T>(Future<T> Function() operation) {
    _size++;
    final result = _tail.then((_) => operation()).whenComplete(() => _size--);
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

const _maxNotesLength = 20000;
const _maxCoverBytes = 20 * 1024 * 1024;

/// Whether [bytes] start like an image Flutter can show: JPEG, PNG, GIF,
/// WebP, BMP, or AVIF/HEIC.
bool looksLikeImage(List<int> bytes) {
  bool at(int offset, List<int> magic) {
    if (bytes.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[offset + i] != magic[i]) return false;
    }
    return true;
  }

  return at(0, const [0xFF, 0xD8, 0xFF]) ||
      at(0, const [0x89, 0x50, 0x4E, 0x47]) ||
      at(0, 'GIF8'.codeUnits) ||
      (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) ||
      at(0, 'BM'.codeUnits) ||
      at(4, 'ftyp'.codeUnits);
}

String _coverExtension(String path) {
  final extension = p.extension(path).toLowerCase();
  return const {
        '.jpg',
        '.jpeg',
        '.png',
        '.webp',
        '.heic',
        '.gif',
      }.contains(extension)
      ? extension
      : '.image';
}

/// Edits are short texts; a description may be long but not unbounded.
Map<String, String> _cleanEdits(Map<String, String> edits) => {
  for (final MapEntry(:key, :value) in edits.entries)
    if (key.isNotEmpty && key.length <= 64 && value.length <= 20000) key: value,
};

Map<String, String> _decodeEdits(String value) {
  try {
    final decoded = jsonDecode(value);
    if (decoded is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in decoded.entries)
        if (key is String && value is String) key: value,
    };
  } on FormatException {
    return const {};
  }
}

List<String> _decodeTags(String value) {
  try {
    final decoded = jsonDecode(value);
    return decoded is List
        ? List.unmodifiable(decoded.whereType<String>().take(64))
        : const [];
  } on FormatException {
    return const [];
  }
}

/// Moves a saved chapter's page, read time and bookmark to where online reads
/// keep theirs, so they outlive its files, and keeps its title in the library:
/// one that was only downloaded shows there too. Imported files can't be read
/// again, so nothing of them stays.
Future<void> _keepReadingState(
  _CatalogDatabase db,
  String seriesId,
  String chapterId,
) async {
  await db.customStatement(
    'UPDATE series SET in_library = 1 '
    'WHERE id = ? AND in_library IS NULL AND source IS NOT NULL',
    [seriesId],
  );
  await db.customStatement(
    '''
    INSERT INTO remote_history
      (series_id, series_title, source, chapter_id, chapter_title, progress, page_count, last_read_at)
    SELECT series.id, series.title, series.source, chapters.id, chapters.title,
      chapters.progress, $_chapterLengthSql, chapters.last_read_at
    FROM chapters JOIN series ON series.id = chapters.series_id
    WHERE chapters.series_id = ? AND chapters.id = ? AND chapters.ready = 1
      AND chapters.last_read_at IS NOT NULL AND series.source IS NOT NULL
    ON CONFLICT(series_id, chapter_id) DO UPDATE SET
      progress = excluded.progress,
      page_count = excluded.page_count,
      last_read_at = excluded.last_read_at
    WHERE excluded.last_read_at > remote_history.last_read_at
    ''',
    [seriesId, chapterId],
  );
  await db.customStatement(
    '''
    INSERT INTO chapter_marks (series_id, chapter_id, read, bookmarked)
    SELECT chapters.series_id, chapters.id, 0, 1
    FROM chapters JOIN series ON series.id = chapters.series_id
    WHERE chapters.series_id = ? AND chapters.id = ? AND chapters.ready = 1
      AND chapters.bookmarked = 1 AND series.source IS NOT NULL
    ON CONFLICT(series_id, chapter_id) DO UPDATE SET bookmarked = 1
    ''',
    [seriesId, chapterId],
  );
}

Future<void> _removeEmptySeries(_CatalogDatabase db) => db.customStatement('''
  DELETE FROM series WHERE in_library IS NULL
  AND NOT EXISTS (SELECT 1 FROM chapters WHERE chapters.series_id = series.id)
  ''');

String? _encodeSeriesSource(LocalSeriesSource? source) =>
    source == null ? null : jsonEncode(source.toJson());

LocalSeriesSource? _decodeSeriesSource(String? source) =>
    source == null ? null : LocalSeriesSource.fromJson(jsonDecode(source));

String _nonEmptyName(String value, String argument) {
  final name = value.trim();
  if (name.isEmpty) {
    throw ArgumentError.value(value, argument, 'Cannot be empty');
  }
  return name;
}

List<String> _decodePageNames(String value) =>
    (jsonDecode(value) as List).cast<String>();

/// Longer than any place the text reader makes.
const _maxPlaceLength = 4096;

const _insertBookBookmark =
    'INSERT OR IGNORE INTO book_bookmarks '
    '(series_id, chapter_id, place, label, percent, created_at) '
    'VALUES (?, ?, ?, ?, ?, ?)';

List<BookBookmark> _parseBookBookmarks(Object? saved) => [
  if (saved is List)
    for (final row in saved)
      if (row
          case {
            'place': final String place,
            'label': final String label,
            'percent': final int percent,
            'created_at': final int createdAt,
          }
          when place.isNotEmpty &&
              place.length <= _maxPlaceLength &&
              percent >= 0 &&
              percent <= bookProgressEnd &&
              createdAt >= 0)
        (
          place: place,
          label: label,
          percent: percent,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
        ),
];

/// [LocalChapter.length] of a chapters row.
int _chapterLength(QueryRow row) {
  final document = LocalDocument.decode(
    row.readNullable<String>('document'),
    '',
  );
  return document != null && document.kind.isBook
      ? bookProgressEnd + 1
      : _decodePageNames(row.read<String>('page_names')).length;
}

/// The same in SQL, for a chapters table called `chapters`.
const _chapterLengthSql =
    'CASE WHEN json_array_length(chapters.page_names) = 0 '
    'THEN ${bookProgressEnd + 1} '
    'ELSE json_array_length(chapters.page_names) END';

// Apart from the methods that call it, so nothing of the catalog goes along.
Future<({List<ImportItem> items, List<ImportFailure> failed})> _planImport(
  List<String> paths,
) => Isolate.run(() => planImport(paths));

String _pageName(int index, String extension) =>
    '${index.toString().padLeft(5, '0')}$extension';

String _downloadId(String seriesId, String chapterId) =>
    _hash(jsonEncode([seriesId, chapterId]));

String _hash(String input) =>
    _hex(SHA256Digest().process(Uint8List.fromList(utf8.encode(input))));

String _hex(Uint8List bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

bool _isHttpPage(Uri page) =>
    (page.scheme == 'https' || page.scheme == 'http') &&
    page.host.isNotEmpty &&
    page.userInfo.isEmpty;

void _validatePageList(List<Uri> pages) {
  if (pages.isEmpty ||
      pages.length > _maxPages ||
      pages.any((page) => !_isHttpPage(page))) {
    throw const FormatException('Invalid chapter page list.');
  }
}

void _validatePageHeaders(List<Uri> pages, List<Map<String, String>>? headers) {
  if (headers != null && headers.length != pages.length) {
    throw const FormatException('Invalid chapter page request headers.');
  }
}

void _checkCancellation(bool Function()? isCancelled) {
  if (isCancelled?.call() ?? false) throw const LocalTransferCancelled();
}

Future<void> _prepareDownload(Directory staging, String fingerprint) async {
  final journal = File(p.join(staging.path, 'page-list'));
  if (await journal.exists() && await journal.readAsString() == fingerprint) {
    return;
  }
  if (await staging.exists()) await staging.delete(recursive: true);
  await staging.create(recursive: true);
  await journal.writeAsString(fingerprint, flush: true);
}

Future<List<String>> _transferPages(
  Directory directory,
  List<Uri> pages,
  http.Client client, {
  List<Map<String, String>>? pageHeaders,
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
}) async {
  final filenames = <String>[];
  var totalBytes = 0;
  for (final (index, url) in pages.indexed) {
    _checkCancellation(isCancelled);
    final name = _pageName(index, '.image');
    final page = File(p.join(directory.path, name));
    totalBytes += await page.exists()
        ? await page.length()
        : await _downloadPage(
            url,
            page,
            client,
            _maxChapterBytes - totalBytes,
            isCancelled,
            headers: pageHeaders?[index],
          );
    if (totalBytes > _maxChapterBytes) {
      throw const FormatException('Chapter is too large.');
    }
    filenames.add(name);
    onProgress?.call(index + 1, pages.length);
  }
  _checkCancellation(isCancelled);
  return filenames;
}

Future<int> _downloadPage(
  Uri url,
  File page,
  http.Client client,
  int remaining,
  bool Function()? isCancelled, {
  Map<String, String>? headers,
}) async {
  final limit = remaining < _maxPageBytes ? remaining : _maxPageBytes;
  final request = http.Request('GET', url)..followRedirects = false;
  if (headers != null) request.headers.addAll(headers);
  final response = await client.send(request).timeout(_transferTimeout);
  final mediaType = response.headers['content-type']
      ?.split(';')
      .first
      .trim()
      .toLowerCase();
  // Without a named image type the first bytes decide; anything else (an
  // HTML error page) is refused.
  final unnamed = _unnamedTypes.contains(mediaType);
  if (response.statusCode != 200 ||
      !(_imageTypes.contains(mediaType) || unnamed) ||
      (response.contentLength ?? 0) > limit) {
    await response.stream.listen(null).cancel();
    throw http.ClientException(
      'Could not download image (HTTP ${response.statusCode}).',
      url,
    );
  }
  final part = File('${page.path}.part');
  final output = await part.open(mode: FileMode.write);
  var bytes = 0;
  final head = <int>[];
  try {
    try {
      await for (final chunk in response.stream.timeout(_transferTimeout)) {
        _checkCancellation(isCancelled);
        bytes += chunk.length;
        if (bytes > limit) {
          throw const FormatException('Page exceeds the size limit.');
        }
        if (unnamed && head.length < 16) {
          head.addAll(chunk.take(16 - head.length));
          if (head.length == 16 && !looksLikeImage(head)) {
            throw http.ClientException('The page is not an image.', url);
          }
        }
        await output.writeFrom(chunk);
      }
      if (unnamed && head.length < 16 && !looksLikeImage(head)) {
        throw http.ClientException('The page is not an image.', url);
      }
      if (bytes == 0 ||
          (response.contentLength != null && response.contentLength != bytes)) {
        throw http.ClientException('Incomplete image download.', url);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    await part.rename(page.path);
    return bytes;
  } finally {
    if (await part.exists()) await part.delete();
  }
}

/// The series [ids] name, or every series when it is empty, with their saved
/// chapters. Top level so it can run in another isolate.
Future<List<LocalSeries>> _readSeries(
  _CatalogDatabase db,
  List<String> ids,
  String pages,
  String covers,
) async {
  final where = ids.isEmpty
      ? ''
      : 'WHERE s.id IN (${List.filled(ids.length, '?').join(', ')})';
  final rows = await db
      .customSelect(
        '''
    SELECT s.id AS catalog_series_id, s.title AS series_title, s.in_library, s.source,
      m.cover AS custom_cover, c.*
    FROM series s
    LEFT JOIN series_meta m ON m.series_id = s.id
    LEFT JOIN chapters c ON c.series_id = s.id AND c.ready = 1
    $where
    ORDER BY s.title COLLATE NOCASE, s.id, c.position
    ''',
        variables: [for (final id in ids) Variable.withString(id)],
      )
      .get();
  final byId =
      <
        String,
        ({
          String title,
          bool inLibrary,
          LocalSeriesSource? source,
          String? cover,
          List<LocalChapter> chapters,
        })
      >{};
  for (final row in rows) {
    final id = row.read<String>('catalog_series_id');
    final series = byId.putIfAbsent(
      id,
      () => (
        title: row.read<String>('series_title'),
        inLibrary: row.readNullable<int>('in_library') != 0,
        source: _decodeSeriesSource(row.readNullable<String>('source')),
        cover: row.readNullable<String>('custom_cover'),
        chapters: [],
      ),
    );
    if (row.readNullable<String>('storage') == null) continue;
    final storage = row.read<String>('storage');
    final folder = p.join(pages, storage);
    final lastReadAt = row.readNullable<int>('last_read_at');
    final document = LocalDocument.decode(
      row.readNullable<String>('document'),
      folder,
    );
    final pictures = document?.kind == DocumentKind.pdf
        ? drawnPagesFolder(storage).path
        : folder;
    series.chapters.add(
      LocalChapter(
        id: row.read<String>('id'),
        title: row.read<String>('title'),
        document: document,
        folder: Directory(folder),
        pages: _decodePageNames(
          row.read<String>('page_names'),
        ).map((name) => File(p.join(pictures, name))).toList(),
        progress: row.read<int>('progress'),
        bookmarked: row.read<int>('bookmarked') != 0,
        lastReadAt: lastReadAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastReadAt),
      ),
    );
  }
  if (byId.isEmpty) return <LocalSeries>[];
  final memberships = await db
      .customSelect(
        '''
        SELECT series_id, name FROM series_categories
        ${ids.isEmpty ? '' : 'WHERE series_id IN (${List.filled(ids.length, '?').join(', ')})'}
        ORDER BY name COLLATE NOCASE, name
        ''',
        variables: [for (final id in ids) Variable.withString(id)],
      )
      .get();
  final bySeries = <String, List<String>>{};
  for (final row in memberships) {
    bySeries
        .putIfAbsent(row.read<String>('series_id'), () => [])
        .add(row.read<String>('name'));
  }
  return [
    for (final row in byId.entries)
      LocalSeries(
        id: row.key,
        title: row.value.title,
        chapters: row.value.chapters,
        categories: bySeries[row.key] ?? const [],
        inLibrary: row.value.inLibrary,
        source: row.value.source,
        customCover: switch (row.value.cover) {
          final name? => File(p.join(covers, name)),
          null => null,
        },
      ),
  ];
}

/// Ratings, tags, edits, bookmarks and read chapters of the series [only]
/// names, or of every series. Top level so it can run in another isolate.
Future<Map<String, LocalLibraryDetails>> _readDetails(
  _CatalogDatabase db,
  Set<String>? only,
) async {
  final variables = [
    for (final id in only ?? const <String>{}) Variable.withString(id),
  ];
  final within = only == null
      ? ''
      : 'IN (${List.filled(only.length, '?').join(', ')})';
  final ratings = <String, int>{};
  final tags = <String, List<String>>{};
  final edits = <String, Map<String, String>>{};
  for (final row
      in await db
          .customSelect(
            'SELECT series_id, rating, tags, edits FROM series_meta'
            '${only == null ? '' : ' WHERE series_id $within'}',
            variables: variables,
          )
          .get()) {
    final id = row.read<String>('series_id');
    ratings[id] = row.read<int>('rating');
    tags[id] = _decodeTags(row.read<String>('tags'));
    final seriesEdits = _decodeEdits(row.read<String>('edits'));
    if (seriesEdits.isNotEmpty) edits[id] = seriesEdits;
  }
  final bookmarks = <String, int>{};
  for (final row
      in await db
          .customSelect(
            'SELECT series_id, COUNT(*) AS n FROM chapter_marks '
            'WHERE bookmarked = 1'
            '${only == null ? '' : ' AND series_id $within'}'
            ' GROUP BY series_id',
            variables: variables,
          )
          .get()) {
    bookmarks[row.read<String>('series_id')] = row.read<int>('n');
  }
  // Only the chapters saved here count as unread or read on a tile, so
  // the marks of chapters read online stay in the database: a long series
  // read online has hundreds.
  final read = <String, Set<String>>{};
  for (final row
      in await db
          .customSelect(
            'SELECT m.series_id, m.chapter_id FROM chapter_marks m '
            'JOIN chapters c ON c.series_id = m.series_id '
            'AND c.id = m.chapter_id WHERE m.read = 1'
            '${only == null ? '' : ' AND m.series_id $within'}',
            variables: variables,
          )
          .get()) {
    (read[row.read<String>('series_id')] ??= {}).add(
      row.read<String>('chapter_id'),
    );
  }
  return {
    for (final id in {...ratings.keys, ...bookmarks.keys, ...read.keys})
      id: (
        rating: ratings[id] ?? 0,
        tags: tags[id] ?? const <String>[],
        edits: edits[id] ?? const <String, String>{},
        bookmarks: bookmarks[id] ?? 0,
        readChapters: read[id] ?? const <String>{},
      ),
  };
}
