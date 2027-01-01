import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/legacy.dart';
import 'package:hooks_riverpod/misc.dart'
    show ProviderListenable, ProviderOrFamily;
import 'package:material_ui/material_ui.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../../../utils/device_name.dart';
import '../../../utils/versioned_file_image.dart';
import '../../account/data/account_providers.dart';
import '../../account/domain/account_access.dart';
import '../../library/domain/category/category_model.dart';
import '../../manga_book/domain/manga/manga_edits.dart' show documentMetaKey;
import '../../manga_book/domain/manga/manga_model.dart';
import '../../tracking/data/local/local_track_store.dart';
import 'files/files_beside_server.dart';
import 'local_catalog.dart';
import 'local_collection_platform.dart';
import 'local_collection_providers.dart';
import 'local_collection_services.dart';
import 'local_download_queue.dart';
import 'local_preferences.dart';
import 'local_sources.dart';

/// Whether the library runs on this iPhone's catalog (Local mode) rather
/// than on the server. Both show the same Library screens.
final localLibraryActiveProvider = Provider<bool>(
  (ref) => !ref.watch(serverCollectionRuntimeEnabledProvider),
);

/// What may be done on the screens both modes share. Local mode works on this
/// device and has no server account to ask, also while the server it syncs
/// with can't be reached or wants a new sign-in.
final modeAccessProvider = Provider<AccountAccess>(
  (ref) => ref.watch(localLibraryActiveProvider)
      ? AccountAccess(capability: AccountCapability.unsupported)
      : ref.watch(settledAccountAccessProvider),
);

/// The Library's File tab. Not a category, as those reach the server: it
/// only lists what was imported on this device. Larger than any
/// [localLibraryId].
const filesTabId = 1 << 50;

/// The Default category, where series without a category sit, as on a
/// Suwayomi server.
const localDefaultCategoryId = 0;

/// A stable number for a Local id, as the Library screens key series and
/// categories by number; never 0, which is the Default category.
int localLibraryId(String key) {
  final known = _localIds[key];
  if (known != null) return known;
  final digest = SHA256Digest().process(Uint8List.fromList(utf8.encode(key)));
  var value = 0;
  for (var i = 0; i < 6; i++) {
    value = (value << 8) | digest[i];
  }
  // Bounded: a long History numbers many chapters. Room for a library of
  // 10,000 (each series and its last read) plus History; at 20,000 such a
  // library cleared it in every rebuild and hashed each series again.
  if (_localIds.length >= 80000) _localIds.clear();
  return _localIds[key] = value + 1;
}

/// Whether [id] can be a server's: those have 32 bits, while nearly every
/// [localLibraryId] is larger.
bool canBeServerId(int id) => id <= 0x7fffffff;

/// Numbers already worked out. Every Library rebuild numbers each series,
/// category and saved chapter again, and the hash is slow in Dart.
final _localIds = <String, int>{};

int localCategoryId(String name) => localLibraryId('category:$name');

/// The number the Library and History screens give a chapter of a series.
int localChapterNumber(String seriesId, String chapterId) =>
    localLibraryId('chapter:$seriesId:$chapterId');

/// What a chapter number stands for in Local mode: the series and chapter,
/// and its source listing when the screen that numbered it knew it.
typedef LocalChapterRef = ({
  String seriesId,
  String chapterId,
  String title,
  LocalExtension? extension,
  LocalSourceManga? manga,
  LocalSourceChapter? chapter,
});

/// Chapter numbers the shared screens handed out, so their chapter actions
/// (bookmark, mark read, download, open) find the Local chapter again.
class LocalChapterRegistry {
  final _refs = <int, LocalChapterRef>{};

  /// Numbers [ref]; a later registration without a source listing keeps the
  /// one already known.
  int register(LocalChapterRef ref) {
    final id = localChapterNumber(ref.seriesId, ref.chapterId);
    final known = _refs[id];
    _refs[id] = known != null && ref.chapter == null && known.chapter != null
        ? known
        : ref;
    return id;
  }

  LocalChapterRef? operator [](int id) => _refs[id];
}

final localChapterRegistryProvider = Provider<LocalChapterRegistry>(
  (ref) => LocalChapterRegistry(),
);

/// This iPhone's library in the shape the Library screens read.
class LocalLibraryIndex {
  LocalLibraryIndex({
    required this.mangas,
    required this.categories,
    required this.series,
    required this.fallbackCovers,
    required this.saved,
  });

  final List<MangaDto> mangas;
  final List<CategoryDto> categories;

  /// Library number → the Local series behind it, library or not (History
  /// and Updates open series outside it too).
  final Map<int, LocalSeries> series;

  /// The first saved page, for series without a cover.
  final Map<int, ImageProvider> fallbackCovers;

  /// Series with chapters saved on this iPhone.
  final Set<int> saved;

  /// The imported files among [mangas].
  late final List<MangaDto> files = [
    for (final manga in mangas)
      if (series[manga.id]?.isFile ?? false) manga.withEdits(),
  ];
}

/// Whether any file was imported on this device. Asked in Server mode, which
/// reads the catalog for its File tab only if so.
final hasImportedFilesProvider = FutureProvider<bool>((ref) async {
  final services = await ref.watch(localCollectionServicesProvider.future);
  return services.catalog.hasFiles();
});

/// The imported files as Library rows, in either mode.
final importedFilesProvider = Provider<List<MangaDto>>((ref) {
  if (!ref.watch(localLibraryActiveProvider) &&
      !(ref.watch(hasImportedFilesProvider).value ?? false)) {
    return const [];
  }
  return ref.watch(localLibraryIndexProvider).value?.files ?? const [];
});

/// Reads the imported files again, after an import or a change to one.
void reloadImportedFiles(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(hasImportedFilesProvider);
  invalidate(localLibraryIndexProvider);
}

var _waitedForExtensions = false;

/// The catalog's write stamp each index was read at.
final _readAt = Expando<int>();

/// Whether the catalog changed since the Library on screen was read. A pull
/// to refresh reads it again only then: rebuilding an unchanged Library of
/// hundreds of series cost the UI thread two stalls of 30-45 ms on an
/// iPhone 15, while the spinner showed.
Future<bool> localLibraryChanged(
  T Function<T>(ProviderListenable<T> provider) read,
) async {
  final index = read(localLibraryIndexProvider).value;
  final readAt = index == null ? null : _readAt[index];
  if (readAt == null) return true;
  final services = await read(localCollectionServicesProvider.future);
  return await services.catalog.writeStamp() != readAt;
}

final localLibraryIndexProvider = FutureProvider<LocalLibraryIndex>((
  ref,
) async {
  // Read again when the Local screens come back: sync filled the catalog
  // behind the server's, and the Library showed the empty one from before.
  final active = ref.watch(localLibraryActiveProvider);
  final services = await ref.watch(localCollectionServicesProvider.future);
  final catalog = services.catalog;
  // Taken before reading: a write during the read makes the next pull read
  // again.
  final stamp = await catalog.writeStamp();
  final all = await catalog.list();
  final names = await catalog.categories();
  final details = await catalog.libraryDetails();
  final preferences = LocalPreferences.instance;
  await preferences.load();
  await LocalTrackStore.instance.load();
  final onlineReads = <String, DateTime>{};
  for (final read in await catalog.remoteHistory()) {
    final known = onlineReads[read.seriesId];
    if (known == null || read.lastReadAt.isAfter(known)) {
      onlineReads[read.seriesId] = read.lastReadAt;
    }
  }
  // Extensions only name the sources; while the runtime starts after launch
  // the library shows without them, then again once they're known. Server
  // mode lists only imported files, which have none.
  final pending = active
      ? services.sources.sources()
      : Future.value(const <LocalExtension>[]);
  var timedOut = false;
  final listed = await pending.timeout(
    const Duration(milliseconds: 1500),
    onTimeout: () {
      timedOut = true;
      return const <LocalExtension>[];
    },
  );
  // Once per launch, so a source list that is always slow can't loop.
  if (timedOut && !_waitedForExtensions) {
    _waitedForExtensions = true;
    unawaited(
      pending.then((_) => ref.invalidateSelf(), onError: (Object _) {}),
    );
  }
  final extensions = <String, LocalExtension>{
    for (final extension in listed) extension.id: extension,
  };
  final index = buildLocalLibraryIndex(
    series: [
      for (final book in all)
        if (book.inLibrary && (active || book.isFile)) book,
    ],
    lookup: all,
    categoryNames: names,
    categoryOrder: preferences.categoryOrder.value,
    hiddenCategories: preferences.hiddenCategories.value,
    details: details,
    onlineReads: onlineReads,
    extensions: extensions,
    keptCover: catalog.keptCover,
    registry: ref.read(localChapterRegistryProvider),
  );
  _readAt[index] = stamp;
  return index;
});

/// Bumped as kept covers arrive, so covers repaint without rebuilding the
/// whole Library index.
final localCoverEpochProvider = StateProvider<int>((ref) => 0);

/// The Library's covers, looked up as tiles draw. A new cover only refreshes
/// this, not the index, its sorting and every list built from it.
final localLibraryCoversProvider = Provider<LocalLibraryCovers?>((ref) {
  ref.watch(localCoverEpochProvider);
  final index = ref.watch(localLibraryIndexProvider).value;
  if (index == null) return null;
  final catalog = ref.watch(localCollectionServicesProvider).value?.catalog;
  return LocalLibraryCovers(index, catalog?.keptCover);
});

class LocalLibraryCovers {
  LocalLibraryCovers(this._index, this._keptCover);

  final LocalLibraryIndex _index;
  final File? Function(String seriesId)? _keptCover;
  final _known = <int, ImageProvider?>{};

  /// The series' cover, else its first saved page.
  ImageProvider? of(int mangaId) => _known.putIfAbsent(mangaId, () {
    final book = _index.series[mangaId];
    return (book == null ? null : localSeriesCover(book, _keptCover)) ??
        _index.fallbackCovers[mangaId];
  });

  /// The first saved page, when the cover fails to load.
  ImageProvider? fallbackOf(int mangaId) => _index.fallbackCovers[mangaId];
}

/// This iPhone's download queue by (series, chapter), for chapter rows to
/// show queued, progress and failed as Server mode's queue does.
final localDownloadQueueProvider =
    Provider<Map<(String, String), LocalDownload>>((ref) {
      final queue = ref.watch(localCollectionServicesProvider).value?.downloads;
      if (queue == null) return const {};
      // Each change of the queue rebuilds this map; rows select their own.
      void changed() => ref.invalidateSelf();
      queue.addListener(changed);
      ref.onDispose(() => queue.removeListener(changed));
      return {
        for (final item in queue.value)
          (item.request.seriesId, item.request.chapterId): item,
      };
    });

/// Builds the index; separate from the provider so tests need no catalog.
LocalLibraryIndex buildLocalLibraryIndex({
  required List<LocalSeries> series,
  List<LocalSeries> lookup = const [],
  required List<String> categoryNames,
  List<String> categoryOrder = const [],
  Set<String> hiddenCategories = const {},
  Map<String, LocalLibraryDetails> details = const {},
  Map<String, DateTime> onlineReads = const {},
  Map<String, LocalExtension> extensions = const {},
  File? Function(String seriesId)? keptCover,
  LocalChapterRegistry? registry,
  String defaultCategoryName = 'Default',
}) {
  final byId = <int, LocalSeries>{
    for (final book in lookup) localLibraryId(book.id): book,
  };
  // Dragged order first; categories made since follow in name order.
  final ordered = [
    for (final name in categoryOrder)
      if (categoryNames.contains(name)) name,
    for (final name in categoryNames)
      if (!categoryOrder.contains(name)) name,
  ];
  final fallbackCovers = <int, ImageProvider>{};
  final saved = <int>{};
  final counts = <String, int>{};
  final mangas = <MangaDto>[];
  var uncategorized = 0;
  for (final book in series) {
    final id = localLibraryId(book.id);
    byId[id] = book;
    if (book.chapters.isNotEmpty) saved.add(id);
    for (final chapter in book.chapters) {
      registry?.register((
        seriesId: book.id,
        chapterId: chapter.id,
        title: chapter.title,
        extension: null,
        manga: null,
        chapter: null,
      ));
    }
    if (book.chapters.firstOrNull?.cover case final page?) {
      fallbackCovers[id] = FileImage(page);
    }
    final known = [
      for (final name in book.categories)
        if (categoryNames.contains(name)) name,
    ];
    // Files without a category sit on the File tab instead.
    if (known.isEmpty && !book.isFile) uncategorized++;
    for (final name in known) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final extension = extensions[book.source?.sourceId];
    final shown = (
      details: details[book.id],
      onlineRead: onlineReads[book.id],
      extension: extension == null
          ? null
          : (
              name: extension.name,
              displayName: extension.displayName,
              language: extension.language,
              nsfw: extension.isNsfw,
              icon: extension.icon,
            ),
      categories: known.join('\n'),
    );
    // The catalog hands back the same series object while it is unchanged,
    // so its tile is built once, not again for each of thousands.
    final built = _builtTiles[book];
    if (built != null && built.shown == shown) {
      mangas.add(built.manga);
      continue;
    }
    final manga = MangaDto.fromJson(
      localMangaJson(
        book,
        id: id,
        categoryIds: [for (final name in known) localCategoryId(name)],
        details: shown.details,
        onlineRead: shown.onlineRead,
        extension: extension,
      ),
    );
    _builtTiles[book] = (shown: shown, manga: manga);
    mangas.add(manga);
  }
  return LocalLibraryIndex(
    mangas: mangas,
    categories: [
      CategoryDto.fromJson(
        _categoryJson(
          id: localDefaultCategoryId,
          name: defaultCategoryName,
          order: 0,
          size: uncategorized,
          isDefault: true,
          hidden: hiddenCategories.contains(
            LocalPreferences.defaultCategoryKey,
          ),
        ),
      ),
      for (final (index, name) in ordered.indexed)
        CategoryDto.fromJson(
          _categoryJson(
            id: localCategoryId(name),
            name: name,
            order: index + 1,
            size: counts[name] ?? 0,
            hidden: hiddenCategories.contains(name),
          ),
        ),
    ],
    series: byId,
    fallbackCovers: fallbackCovers,
    saved: saved,
  );
}

/// Each series' tile and what it was built from (see
/// [buildLocalLibraryIndex]).
final _builtTiles = Expando<({Object shown, MangaDto manga})>();

/// The user's cover, the kept source cover, then the source's own link.
ImageProvider? localSeriesCover(
  LocalSeries book,
  File? Function(String seriesId)? keptCover,
) {
  if (book.customCover case final custom?) return FileImage(custom);
  if (keptCover?.call(book.id) case final kept?) {
    return VersionedFileImage(kept);
  }
  if (book.source?.cover case final remote?) {
    return NetworkImage(remote.toString());
  }
  return null;
}

/// The Library's File tab, in the shape its tabs are listed by.
CategoryDto filesTab(String name, int size) => CategoryDto.fromJson(
  _categoryJson(id: filesTabId, name: name, order: filesTabId, size: size),
);

Map<String, dynamic> _categoryJson({
  required int id,
  required String name,
  required int order,
  required int size,
  bool isDefault = false,
  bool hidden = false,
}) => {
  '__typename': 'CategoryType',
  'defaultCategory': isDefault,
  'id': id,
  'includeInDownload': 'UNSET',
  'includeInUpdate': 'UNSET',
  'name': name,
  'order': order,
  'mangas': {'__typename': 'MangaNodeList', 'totalCount': size},
  'meta': [
    if (hidden)
      {
        '__typename': 'CategoryMetaType',
        'key': kCategoryHiddenMetaKey,
        'value': 'true',
      },
  ],
};

/// [book] as the server would describe it. Counts follow Local mode: the
/// chapters saved here, read or not.
Map<String, dynamic> localMangaJson(
  LocalSeries book, {
  required int id,
  required List<int> categoryIds,
  LocalLibraryDetails? details,
  DateTime? onlineRead,
  LocalExtension? extension,
}) {
  final readMarks = details?.readChapters ?? const <String>{};
  // Saved chapters not read here and not marked read.
  bool unreadChapter(LocalChapter chapter) =>
      chapter.lastReadAt == null && !readMarks.contains(chapter.id);
  final unread = book.chapters.where(unreadChapter).length;
  final firstUnread = book.chapters.where(unreadChapter).firstOrNull;
  LocalChapter? lastSaved;
  for (final chapter in book.chapters) {
    final at = chapter.lastReadAt;
    if (at != null &&
        (lastSaved == null || at.isAfter(lastSaved.lastReadAt!))) {
      lastSaved = chapter;
    }
  }
  var lastReadAt = lastSaved?.lastReadAt;
  if (onlineRead != null &&
      (lastReadAt == null || onlineRead.isAfter(lastReadAt))) {
    lastReadAt = onlineRead;
  }
  final source = book.source;
  final rating = details?.rating ?? 0;
  final tags = details?.tags ?? const <String>[];
  return {
    '__typename': 'MangaType',
    'age': null,
    'artist': null,
    'author': null,
    'user': {
      '__typename': 'MangaUserType',
      'bookmarkCount': details?.bookmarks ?? 0,
      'downloadCount': book.chapters.length,
      'firstUnreadChapter': firstUnread == null
          ? null
          : {
              '__typename': 'ChapterType',
              'id': localChapterNumber(book.id, firstUnread.id),
            },
      'inLibrary': true,
      'inLibraryAt': '0',
      'lastReadChapter': lastReadAt == null
          ? null
          : {
              '__typename': 'ChapterType',
              'id': localLibraryId('chapter:${book.id}'),
              'user': {
                '__typename': 'ChapterUserType',
                'isRead':
                    lastSaved != null && lastSaved.lastReadAt == lastReadAt,
                'lastPageRead': lastSaved?.progress ?? 0,
                'lastReadAt': '${lastReadAt.millisecondsSinceEpoch ~/ 1000}',
              },
            },
      'unreadCount': unread,
    },
    'chapters': {
      '__typename': 'ChapterNodeList',
      'totalCount': book.chapters.length,
    },
    'hasDuplicateChapters': false,
    'chaptersAge': null,
    'chaptersLastFetchedAt': null,
    'description': null,
    'genre': source?.genres ?? const <String>[],
    'id': id,
    'initialized': true,
    'lastFetchedAt': null,
    'latestFetchedChapter': null,
    'latestUploadedChapter': null,
    'meta': [
      if (rating > 0)
        {
          '__typename': 'MangaMetaType',
          'key': 'flutter_rating',
          'value': '$rating',
        },
      if (tags.isNotEmpty)
        {
          '__typename': 'MangaMetaType',
          'key': 'flutter_tags',
          'value': jsonEncode(tags),
        },
      // The reader's edits, under the keys Server mode keeps them in.
      for (final MapEntry(:key, :value)
          in (details?.edits ?? const <String, String>{}).entries)
        {'__typename': 'MangaMetaType', 'key': key, 'value': value},
      if (book.chapters.any((chapter) => chapter.document != null))
        {
          '__typename': 'MangaMetaType',
          'key': documentMetaKey,
          'value': 'true',
        },
      // Tells the cover editor a picked cover is in place.
      if (book.customCover case final custom?)
        {
          '__typename': 'MangaMetaType',
          'key': 'tsumiru_customCover',
          'value': custom.uri.toString(),
        },
    ],
    'realUrl': source?.webUrl?.toString(),
    'source': source == null
        ? null
        : {
            '__typename': 'SourceType',
            'id': source.sourceId,
            'name': extension?.name ?? source.sourceName ?? source.sourceId,
            'displayName':
                extension?.displayName ?? source.sourceName ?? source.sourceId,
            'lang': extension?.language ?? '',
            'contentWarning': extension?.isNsfw ?? false ? 'NSFW' : 'SAFE',
            'iconUrl': extension?.icon?.toString() ?? '',
            'extension': {'__typename': 'ExtensionType', 'isObsolete': false},
          },
    // Imported files have no source, like the server's Local source.
    'sourceId': source?.sourceId ?? '0',
    'status': 'UNKNOWN',
    'thumbnailUrl': null,
    'thumbnailUrlLastFetched': null,
    'title': book.title,
    'categories': {
      '__typename': 'CategoryNodeList',
      'nodes': [
        for (final category in categoryIds)
          {'__typename': 'CategoryType', 'id': category},
      ],
    },
    'trackRecords': {
      '__typename': 'TrackRecordNodeList',
      'nodes': [
        for (final record in LocalTrackStore.instance.recordsFor(id))
          record.toMangaNode(),
      ],
    },
    'updateStrategy': 'ALWAYS_UPDATE',
    'url': source?.locator ?? '',
  };
}

/// What the Library screens do with a Local series; Local mode's home
/// fills these in, since its pages open from there.
class LocalLibraryActions {
  /// Queues the series' unsaved chapters; returns how many.
  Future<int> Function(LocalSeries series)? downloadSeries;

  /// Runs once the Library changed this iPhone's catalog.
  VoidCallback? changed;

  /// The Library's More menu: check sources for new chapters, of one
  /// category or all, and import files.
  void Function([int? categoryId])? checkUpdates;
  VoidCallback? importFiles;

  /// History: forgets what was read since a time, or ever, of one series or
  /// of all.
  Future<void> Function({String? seriesId, DateTime? since})? clearHistory;

  /// Saves the numbered chapters on this iPhone; returns how many failed.
  Future<int> Function(Iterable<int> chapterIds)? downloadChapters;

  /// Asks whether to install an extension although no store's key signed it.
  Future<bool> Function(LocalSourceUntrustedException extension)?
  trustExtension;
}

final localLibraryActionsProvider = Provider<LocalLibraryActions>(
  (ref) => LocalLibraryActions(),
);

/// Adds the series [ids] to [addTo] and takes them out of [removeFrom], by
/// the Library's category numbers.
Future<void> updateLocalSeriesCategories(
  LocalCollectionServices services,
  LocalLibraryIndex index,
  Iterable<int> ids, {
  required List<int> addTo,
  required List<int> removeFrom,
}) async {
  final names = {
    for (final category in index.categories) category.id: category.name,
  };
  final add = {for (final id in addTo) ?names[id]};
  final remove = {for (final id in removeFrom) ?names[id]};
  for (final id in ids) {
    final series = index.series[id];
    if (series == null) continue;
    final next = {...series.categories, ...add}..removeAll(remove);
    await services.catalog.setCategories(series.id, next.toList());
  }
}

/// Marks every chapter of [series] read or unread: those saved here and,
/// when its extension answers, the rest of its list.
Future<void> markLocalSeriesRead(
  LocalCollectionServices services,
  LocalSeries series, {
  required bool read,
}) async {
  final ids = {for (final chapter in series.chapters) chapter.id};
  final reference = localSeriesReference(series);
  if (reference != null) {
    try {
      final selection = await services.sources.resolveSeries(
        reference,
        series.title,
      );
      // The list kept here is what the Library counts; a site asked again
      // can take half a minute.
      final listed =
          await services.sources.savedChapters(
            selection.extension.id,
            selection.manga,
          ) ??
          await services.sources.chapters(
            selection.extension.id,
            selection.manga,
          );
      for (final chapter in listed) {
        ids.add(chapter.id);
      }
    } on Object {
      // Offline or the source changed: the saved chapters still change.
    }
  }
  await services.catalog.setChapterMarks(series.id, ids, read: read);
}

/// Marks the numbered chapters read or unread on this iPhone.
Future<void> markLocalChaptersRead(
  LocalCollectionServices services,
  LocalChapterRegistry registry,
  Iterable<int> ids, {
  required bool read,
}) => _markLocalChapters(services, registry, ids, read: read);

/// Bookmarks the numbered chapters, or takes their bookmarks off.
Future<void> bookmarkLocalChapters(
  LocalCollectionServices services,
  LocalChapterRegistry registry,
  Iterable<int> ids, {
  required bool bookmarked,
}) => _markLocalChapters(services, registry, ids, bookmarked: bookmarked);

Future<void> _markLocalChapters(
  LocalCollectionServices services,
  LocalChapterRegistry registry,
  Iterable<int> ids, {
  bool? read,
  bool? bookmarked,
}) async {
  final bySeries = <String, Set<String>>{};
  for (final id in ids) {
    final ref = registry[id];
    if (ref != null) (bySeries[ref.seriesId] ??= {}).add(ref.chapterId);
  }
  for (final MapEntry(key: series, value: chapters) in bySeries.entries) {
    await services.catalog.setChapterMarks(
      series,
      chapters,
      read: read,
      bookmarked: bookmarked,
    );
  }
}

/// A series opened from Browse, not in the catalog yet, with the listing it
/// was opened from.
typedef LocalBrowsedSeries = ({
  LocalSeries series,
  LocalExtension extension,
  LocalSourceManga manga,
});

/// Series opened from Browse, by number, so the shared series page shows
/// them before they join the library.
final localBrowsedSeriesProvider = Provider<Map<int, LocalBrowsedSeries>>(
  (ref) => {},
);

/// Online pages the shared reader shows in Local mode download on demand:
/// each page's file:// address maps to the call that fetches it.
final localPagePreparers = <String, Future<File> Function(String uri)>{};

/// Where Local mode keeps reading time for series [mangaId]: its own id,
/// as the Local reader did, so earlier time still counts.
String? localReadingKey(ProviderContainer container, int mangaId) {
  if (!answeredHere(container.read, mangaId)) return null;
  return container.read(localLibraryIndexProvider).value?.series[mangaId]?.id ??
      container.read(localBrowsedSeriesProvider)[mangaId]?.series.id;
}

/// Headers a source asks covers to be fetched with (a Referer, cookies),
/// by cover address, for the shared screens' images in Local mode.
final localImageHeaders = <String, Map<String, String>>{};

/// What uninstalling an extension removes: from the server, or in Local
/// mode from this iPhone.
String extensionUninstallMessage(BuildContext context, String serverText) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(localLibraryActiveProvider)
    ? deviceText(
        Localizations.localeOf(context).languageCode == 'id'
            ? 'Ekstensi dan sumbernya akan dihapus dari iPhone ini.'
            : 'This removes the extension and its sources from this iPhone.',
      )
    : serverText;
