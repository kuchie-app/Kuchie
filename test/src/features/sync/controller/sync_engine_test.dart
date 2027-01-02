import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_series_reader_meta.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_bookmarks.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/features/sync/controller/sync_engine.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_reachability.dart';
import 'package:kuchie/src/features/sync/data/sync_backend.dart';
import 'package:kuchie/src/features/sync/data/sync_journal.dart';
import 'package:kuchie/src/features/sync/data/sync_state_store.dart';
import 'package:kuchie/src/features/sync/domain/sync_change.dart';
import 'package:kuchie/src/features/sync/domain/sync_method.dart';
import 'package:kuchie/src/features/sync/domain/sync_records.dart';
import 'package:kuchie/src/features/sync/domain/sync_status.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';
import '../../local_collection/files/sample_files.dart';

// Design section 8, scenarios 1–6 and 12–14, against an in-memory server.

final _origin = Uri.parse('https://repo.example');
const _source = 'p:1';

class _Manga {
  _Manga(
    this.id,
    this.url, {
    this.inLibrary = true,
    this.sourceId = '1',
    Set<String>? categories,
  }) : categories = categories ?? {};

  final String id;
  final String url;
  final String sourceId;
  bool inLibrary;
  DateTime? inLibraryAt;
  final Set<String> categories;
  final chapters = <_Chapter>[];
  final meta = <String, String>{};
  String? sourceName;
  String? webUrl;
  String get title => 'Title $url';
}

class _Chapter {
  _Chapter(this.id, this.seriesId, this.url);

  final String id;
  final String seriesId;
  final String url;
  ChapterState state = const ChapterState();
}

class _FakeServer implements SyncBackend {
  final mangas = <String, _Manga>{};
  final categoryNames = <String, String>{};
  var _nextId = 100;

  /// Every write request, by name.
  final writes = <String>[];

  /// Moving series between categories fails, as a refused request would.
  bool refuseCategoryMoves = false;

  /// The server time it stamps on a page update, in whole seconds.
  DateTime now = DateTime.utc(2026, 11, 1, 12);

  _Manga addManga(String url, {bool inLibrary = true, String sourceId = '1'}) {
    final manga = _Manga(
      '${_nextId++}',
      url,
      inLibrary: inLibrary,
      sourceId: sourceId,
    );
    mangas[manga.id] = manga;
    return manga;
  }

  _Chapter addChapter(_Manga manga, String url) {
    final chapter = _Chapter('${_nextId++}', manga.id, url);
    manga.chapters.add(chapter);
    return chapter;
  }

  String addCategory(String name) {
    final id = '${_nextId++}';
    categoryNames[id] = name;
    return id;
  }

  _Chapter chapter(String url) => mangas.values
      .expand((manga) => manga.chapters)
      .firstWhere((chapter) => chapter.url == url);

  RemoteSeries _series(_Manga manga) => RemoteSeries(
    id: manga.id,
    sourceId: manga.sourceId,
    url: manga.url,
    title: manga.title,
    sourceName: manga.sourceName,
    webUrl: manga.webUrl,
    inLibrary: manga.inLibrary,
    inLibraryAt: manga.inLibraryAt,
    categoryIds: {...manga.categories},
    meta: {...manga.meta},
  );

  RemoteChapter _remote(_Chapter chapter) => RemoteChapter(
    id: chapter.id,
    seriesId: chapter.seriesId,
    url: chapter.url,
    name: 'Chapter ${chapter.url}',
    state: chapter.state,
    hasStaleBookmarkPages:
        !chapter.state.bookmarked && pagesKept.containsKey(chapter.id),
  );

  @override
  String get key => 'suwayomi';

  @override
  Future<List<RemoteSeries>> library() async => [
    for (final manga in mangas.values)
      if (manga.inLibrary) _series(manga),
  ];

  @override
  Future<List<RemoteCategory>> categories() async => [
    for (final MapEntry(:key, :value) in categoryNames.entries)
      RemoteCategory(id: key, name: value),
  ];

  /// What the server holds of bookmarked pages, by chapter.
  final pagesKept = <String, String>{};

  @override
  Future<void> setBookmarkPages(Map<String, String?> pages) async {
    writes.add('setBookmarkPages');
    for (final MapEntry(key: id, value: kept) in pages.entries) {
      kept == null ? pagesKept.remove(id) : pagesKept[id] = kept;
      final chapter = mangas.values
          .expand((manga) => manga.chapters)
          .firstWhere((chapter) => chapter.id == id);
      if (!chapter.state.bookmarked) continue;
      chapter.state = chapter.state.copyWith(
        bookmarks: decodeBookmarks(isBookmarked: true, pages: kept),
      );
    }
  }

  /// Told each time a series' chapters are asked for.
  void Function()? onChapters;

  /// Chapters are answered once this completes.
  Completer<void>? chaptersWhen;

  /// Told each time a series is looked for.
  void Function()? onFind;

  @override
  Future<List<RemoteChapter>> chaptersOf(String seriesId) async {
    onChapters?.call();
    if (chaptersWhen case final slow?) await slow.future;
    return mangas[seriesId]!.chapters.map(_remote).toList();
  }

  @override
  Future<List<RemoteChapter>> chaptersReadSince(
    Set<String> seriesIds,
    DateTime since,
  ) async => [
    for (final id in seriesIds)
      for (final chapter in mangas[id]?.chapters ?? <_Chapter>[])
        if (chapter.state.readAt?.isAfter(since) ?? false) _remote(chapter),
  ];

  /// The sources its extensions read.
  final sources = {'1'};

  @override
  Future<Set<String>> sourceIds() async => sources;

  @override
  Future<RemoteSeries?> findSeries(String sourceId, String url) async {
    onFind?.call();
    for (final manga in mangas.values) {
      if (manga.sourceId == sourceId && manga.url == url) {
        return _series(manga);
      }
    }
    return null;
  }

  /// Whether [createSeries] can make manga, as an admin's restore can.
  bool canCreate = true;

  @override
  Future<List<RemoteSeries>> createSeries(List<NewRemoteSeries> series) async {
    if (!canCreate) return const [];
    writes.add('createSeries');
    return [
      for (final entry in series)
        _series(
          addManga(entry.url, sourceId: entry.sourceId)..inLibraryAt = now,
        ),
    ];
  }

  /// Chapters a manga's source lists once the server asks it, by manga url;
  /// null while the source is down.
  Map<String, List<String>>? sourceChapters = {};

  /// Manga urls whose source answers only after Kuchie stopped waiting.
  final answersLate = <String>{};

  /// How often the server was told to ask a source.
  var refreshes = 0;

  /// Manga urls whose source answers once the completer completes.
  final answersWhen = <String, Completer<void>>{};

  @override
  Future<List<RemoteChapter>> refreshChapters(String seriesId) async {
    refreshes++;
    if (answersWhen[mangas[seriesId]!.url] case final site?) await site.future;
    final listed = sourceChapters;
    if (listed == null) throw StateError('The source is down.');
    final manga = mangas[seriesId]!;
    for (final url in listed[manga.url] ?? const <String>[]) {
      manga.chapters.add(_Chapter('${_nextId++}', seriesId, url));
    }
    if (answersLate.contains(manga.url)) throw TimeoutException('Slow site');
    return chaptersOf(seriesId);
  }

  @override
  Future<void> setInLibrary(
    List<String> seriesIds, {
    required bool inLibrary,
  }) async {
    writes.add('setInLibrary');
    for (final id in seriesIds) {
      mangas[id]!
        ..inLibrary = inLibrary
        ..inLibraryAt = inLibrary ? now : null;
    }
  }

  @override
  Future<RemoteCategory> createCategory(String name) async {
    writes.add('createCategory');
    return RemoteCategory(id: addCategory(name), name: name);
  }

  @override
  Future<void> changeCategories(
    List<String> seriesIds, {
    Set<String> add = const {},
    Set<String> remove = const {},
  }) async {
    if (refuseCategoryMoves) throw StateError('The server refused the move.');
    writes.add('changeCategories');
    for (final id in seriesIds) {
      mangas[id]!.categories
        ..addAll(add)
        ..removeAll(remove);
    }
  }

  @override
  Future<void> setMetas(Map<String, Map<String, String>> metas) async {
    writes.add('setMetas');
    for (final MapEntry(:key, :value) in metas.entries) {
      mangas[key]!.meta.addAll(value);
    }
  }

  @override
  Future<void> deleteMetas(Map<String, Set<String>> keys) async {
    writes.add('deleteMetas');
    for (final MapEntry(:key, :value) in keys.entries) {
      mangas[key]!.meta.removeWhere((name, _) => value.contains(name));
    }
  }

  @override
  Future<List<RemoteChapter>> updateChapters(
    List<String> chapterIds,
    ChapterPatch patch,
  ) async {
    writes.add('updateChapters');
    return [
      for (final id in chapterIds)
        if (mangas.values
                .expand((manga) => manga.chapters)
                .firstWhere((chapter) => chapter.id == id)
            case final chapter)
          _remote(
            chapter
              ..state = chapter.state.copyWith(
                read: patch.read,
                page: patch.page,
                bookmarks: switch (patch.bookmarked) {
                  // The server keeps the pages apart from the flag.
                  true => decodeBookmarks(
                    isBookmarked: true,
                    pages: pagesKept[chapter.id],
                  ),
                  false => const {},
                  null => null,
                },
                readAt: patch.page == null ? null : () => now,
              ),
          ),
    ];
  }
}

String _seriesId(String url) => localSeriesIdFor(
  origin: _origin,
  sourceId: _source,
  mangaId: kuchieLocatorId(url),
);

String _chapterId(String url) => kuchieLocatorId(url);

void main() {
  late Directory workspace;
  late LocalCatalog catalog;
  late SharedPreferences prefs;
  late SyncStateStore store;
  late _FakeServer server;
  late SuwayomiReachability reachability;
  late List<SyncStatus> statuses;
  late DateTime clock;
  late LocalSeriesReaderMeta readerMeta;
  late Map<String, SyncLocalSource> sources;

  SyncEngine engine({Duration openFor = const Duration(seconds: 15)}) =>
      SyncEngine(
        openFor: openFor,
        catalog: () async => catalog,
        store: store,
        probe: () async => reachability,
        backendAt: (_) => server,
        localSources: () async => sources,
        ensureServerIdentity: (_) async => 'server-a',
        clock: () => clock,
        onStatus: statuses.add,
        readerMeta: readerMeta,
      );

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-sync-engine');
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = SyncStateStore(prefs);
    readerMeta = LocalSeriesReaderMeta(
      prefs,
      onChanged: catalog.recordReaderMetaChange,
    );
    await store.setConnectChoice(ConnectChoice.merge);
    server = _FakeServer();
    reachability = const SuwayomiReachable('http://server', 'server-a');
    statuses = [];
    clock = DateTime.utc(2026, 11, 1, 12);
    sources = {
      '1': SyncLocalSource(id: _source, catalogOrigin: _origin, name: 'P'),
    };
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  Future<void> addLocal(
    String url, {
    List<String> categories = const [],
  }) async {
    await catalog.setInLibrary(
      seriesId: _seriesId(url),
      title: 'Local $url',
      inLibrary: true,
      source: LocalSeriesSource(
        sourceId: _source,
        mangaId: kuchieLocatorId(url),
        locator: url,
      ),
    );
    if (categories.isNotEmpty) {
      for (final name in categories) {
        await catalog.createCategory(name);
      }
      await catalog.setCategories(_seriesId(url), categories);
    }
  }

  Future<void> readHere(String series, String chapter, int page) async {
    final local = (await catalog.syncSeries()).firstWhere(
      (entry) => entry.id == _seriesId(series),
    );
    await catalog.recordRemoteRead(
      series: LocalSeries(id: local.id, title: local.title, chapters: const []),
      chapterId: _chapterId(chapter),
      chapterTitle: chapter,
      progress: page,
    );
  }

  Future<ChapterState?> stateHere(String series, String chapter) async =>
      (await catalog.syncChapterStates(_seriesId(series)))[_chapterId(chapter)];

  Future<Set<String>> libraryHere() async => {
    for (final series in await catalog.syncSeries())
      if (series.inLibrary) series.id,
  };

  group('first sync (scenario 1)', () {
    test('an empty iPhone copies the server library', () async {
      final manga = server.addManga('/a');
      server.addChapter(manga, '/a/1').state = ChapterState(
        read: true,
        page: 4,
        readAt: DateTime.utc(2026, 10, 1),
      );
      final report = await engine().sync();
      expect(report.outcome, SyncOutcome.synced);
      expect(await libraryHere(), {_seriesId('/a')});
      final series = (await catalog.syncSeries()).single;
      expect(series.title, 'Title /a');
      expect(series.source?.locator, '/a');
      expect(
        await stateHere('/a', '/a/1'),
        ChapterState(read: true, page: 4, readAt: DateTime.utc(2026, 10, 1)),
      );
      expect(server.writes, isEmpty);
      expect(store.method, SyncMethod.suwayomi);
      expect(store.serverIdentity, 'server-a');
      expect(statuses.last, SyncIdle(lastSuccessAt: clock));
    });

    test('an empty server gets the iPhone library it already knows', () async {
      server.addManga('/a', inLibrary: false);
      await addLocal('/a');
      await engine().sync();
      expect(server.mangas.values.single.inLibrary, isTrue);
      expect(server.writes, ['setInLibrary']);
    });

    test('a series the server never saw is created there', () async {
      await addLocal('/new');
      final report = await engine().sync();
      expect(report.seriesErrors, isEmpty);
      expect(server.writes, ['createSeries']);
      final created = server.mangas.values.single;
      expect((created.url, created.inLibrary), ('/new', true));
    });

    test('reading waits while the server cannot open the source', () async {
      await addLocal('/new');
      await readHere('/new', '/new/1', 5);
      server.sourceChapters = null;
      final waiting = {_seriesId('/new'): SyncSeriesError.requestFailed};
      expect((await engine().sync()).seriesErrors, waiting);

      // Still said, and the source is left alone until asked.
      expect((await engine().sync()).seriesErrors, waiting);
      expect(server.refreshes, 1);

      server.sourceChapters = {
        '/new': ['/new/1'],
      };
      expect((await engine().sync(manual: true)).seriesErrors, isEmpty);
      expect(server.chapter('/new/1').state.page, 5);
    });

    test('reading follows once the server opened the series itself', () async {
      await addLocal('/new');
      await readHere('/new', '/new/1', 5);
      server.sourceChapters = null;
      await engine().sync();

      server.sourceChapters = {
        '/new': ['/new/1'],
      };
      await server.refreshChapters(server.mangas.keys.single);
      expect((await engine().sync()).seriesErrors, isEmpty);
      expect(server.chapter('/new/1').state.page, 5);
    });

    test('a slow source holds nothing back: the rest follow', () async {
      server.sourceChapters = {};
      for (var i = 0; i < 20; i++) {
        await addLocal('/new$i');
        await readHere('/new$i', '/new$i/1', 5);
        server.sourceChapters!['/new$i'] = ['/new$i/1'];
      }
      final slow = engine(openFor: Duration.zero);
      final report = await slow.sync(manual: true);
      const first = SyncEngine.parallelRequests;
      expect(server.refreshes, first);
      expect(report.seriesErrors, hasLength(20 - first));
      int sent() => server.mangas.values
          .where((manga) => manga.chapters.any((c) => c.state.page == 5))
          .length;
      expect(sent(), first);

      while (slow.isRunning) {
        await slow.sync();
        await pumpEventQueue();
      }
      expect((server.refreshes, sent()), (20, 20));
      expect(store.seriesErrors, isEmpty);
    });

    test('a source that answered late is picked up right after', () async {
      for (final url in ['/quick', '/late']) {
        await addLocal(url);
        await readHere(url, '$url/1', 5);
      }
      server
        ..sourceChapters = {
          '/quick': ['/quick/1'],
          '/late': ['/late/1'],
        }
        ..answersLate.add('/late');
      final slow = engine();
      await slow.sync();
      while (slow.isRunning) {
        await slow.sync();
        await pumpEventQueue();
      }
      expect(server.refreshes, 2);
      expect(server.chapter('/late/1').state.page, 5);
      expect(store.seriesErrors, isEmpty);
    });

    test('series left to open do not spin once the server is gone', () async {
      server.sourceChapters = {};
      for (var i = 0; i < 20; i++) {
        await addLocal('/new$i');
      }
      final slow = engine(openFor: Duration.zero);
      final report = slow.sync(manual: true);
      await report;
      reachability = const SuwayomiUnreachable('gone');
      for (var i = 0; i < 20 && slow.isRunning; i++) {
        await pumpEventQueue();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(slow.isRunning, isFalse);
      expect(server.refreshes, lessThan(20));
    });

    test('the cycle before disconnecting opens nothing', () async {
      await addLocal('/new');
      server.sourceChapters = {};
      final last = engine()..opensSeries = false;
      await last.sync(manual: true);
      await pumpEventQueue();
      expect((server.refreshes, last.isRunning), (0, false));
    });

    test('disconnecting stops waiting for a series being opened', () async {
      server.sourceChapters = {};
      for (final url in ['/quick', '/slow']) {
        await addLocal(url);
        await readHere(url, '$url/1', 5);
        server.sourceChapters![url] = ['$url/1'];
      }
      final site = Completer<void>();
      addTearDown(() => site.isCompleted ? null : site.complete());
      server.answersWhen['/slow'] = site;
      final last = engine();
      final report = last.sync(manual: true);
      for (var i = 0; i < 100 && server.refreshes < 2; i++) {
        await pumpEventQueue();
      }
      last.opensSeries = false;
      final done = await report.timeout(const Duration(seconds: 5));
      expect(done.seriesErrors.keys, [_seriesId('/slow')]);
      expect(server.chapter('/quick/1').state.page, 5);
    });

    test('one the server cannot create reports why and stays here', () async {
      server.canCreate = false;
      await addLocal('/new');
      final report = await engine().sync();
      expect(report.seriesErrors, {
        _seriesId('/new'): SyncSeriesError.notOnServer,
      });
      expect(await libraryHere(), {_seriesId('/new')});
    });

    for (final choice in ConnectChoice.values) {
      test('a series whose extension the server lacks is not sent '
          '(${choice.name})', () async {
        await store.setConnectChoice(choice);
        server.sources.clear();
        await addLocal('/new');
        await addLocal('/known');
        server.addManga('/known', inLibrary: false);
        final report = await engine().sync();
        expect(report.outcome, SyncOutcome.synced);
        expect(server.writes, isEmpty);
        expect(await server.library(), isEmpty);
        if (choice == ConnectChoice.useServer) return;
        expect(report.seriesErrors.values.toSet(), {
          SyncSeriesError.notOnServer,
        });
        expect(await libraryHere(), {_seriesId('/new'), _seriesId('/known')});
        // Installing the extension there sends them on the next sync.
        server.sources.add('1');
        await engine().sync(manual: true);
        expect((await server.library()).map((series) => series.url).toSet(), {
          '/new',
          '/known',
        });
      });
    }

    test('a library kept apart from the server is never sent', () async {
      await store.setConnectChoice(ConnectChoice.merge);
      await store.setKeeps(KeepOnIphone.library, false);
      await addLocal('/a');
      server.addManga('/b');
      final report = await engine().sync(manual: true);
      expect(report.outcome, SyncOutcome.skipped);
      expect(server.writes, isEmpty);
      expect(await libraryHere(), {_seriesId('/a')});
      // Still connected, so the Sync page offers to disconnect.
      expect(statuses, [const SyncIdle()]);
    });

    test('merge keeps both libraries', () async {
      await addLocal('/a');
      server.addManga('/a', inLibrary: false);
      server.addManga('/b');
      await engine().sync();
      expect(await libraryHere(), {_seriesId('/a'), _seriesId('/b')});
      expect(server.mangas.values.every((manga) => manga.inLibrary), isTrue);
    });

    test('merge keeps a series removed here before connecting', () async {
      await addLocal('/a');
      await addLocal('/b');
      await catalog.setInLibrary(
        seriesId: _seriesId('/b'),
        title: 'Local /b',
        inLibrary: false,
      );
      server.addManga('/a');
      server.addManga('/b').inLibraryAt = DateTime.utc(2020);
      await engine().sync();
      expect(server.mangas.values.every((manga) => manga.inLibrary), isTrue);
      expect(await libraryHere(), {_seriesId('/a'), _seriesId('/b')});
    });

    test('a chapter read on the server and opened here later stays read, until '
        'it is marked unread', () async {
      await addLocal('/a');
      await readHere('/a', '/a/1', 2);
      final a = server.addManga('/a');
      server.addChapter(a, '/a/1');
      server.chapter('/a/1').state = ChapterState(
        read: true,
        page: 17,
        readAt: DateTime.utc(2020),
      );
      await engine().sync();
      expect(server.chapter('/a/1').state.read, isTrue);
      expect((await stateHere('/a', '/a/1'))?.read, isTrue);
      await catalog.setChapterMarks(_seriesId('/a'), [
        _chapterId('/a/1'),
      ], read: false);
      await engine().sync();
      expect(server.chapter('/a/1').state.read, isFalse);
    });

    test('use the server library: the iPhone follows the server', () async {
      await store.setConnectChoice(ConnectChoice.useServer);
      await addLocal('/a');
      await readHere('/a', '/a/1', 3);
      final a = server.addManga('/a');
      server.addChapter(a, '/a/1');
      server.addManga('/b');
      await addLocal('/only-here');
      await engine().sync();
      expect(await libraryHere(), {_seriesId('/a'), _seriesId('/b')});
      // The library follows the server; what was read here is kept.
      expect((await stateHere('/a', '/a/1'))?.page, 3);
      expect(server.chapter('/a/1').state.page, 3);
      expect(server.mangas.values.every((manga) => manga.inLibrary), isTrue);
    });

    for (final (choice, rating, mode) in [
      (ConnectChoice.useServer, 4, 'paged'),
      (ConnectChoice.useLocal, 2, 'webtoon'),
    ]) {
      test('notes and reader settings of both sides stay; the chosen side wins '
          'a conflict (${choice.name})', () async {
        await store.setConnectChoice(choice);
        await store.setIncludes(SyncDataKind.seriesMeta, true);
        await addLocal('/a');
        await catalog.setNotes(_seriesId('/a'), 'Side story first');
        await catalog.setRating(_seriesId('/a'), 2);
        await readerMeta.patch(
          _seriesId('/a'),
          'flutter_readerMode',
          'webtoon',
        );
        final a = server.addManga('/a');
        a.meta
          ..['flutter_rating'] = '4'
          ..['flutter_tags'] = '["Reread"]'
          ..['flutter_readerMode'] = 'paged'
          ..['flutter_readerPadding'] = '0.1'
          ..['webUI_readerLayout'] = 'double';
        await engine().sync();
        final meta = await catalog.seriesMeta(_seriesId('/a'));
        expect((meta.rating, meta.notes), (rating, 'Side story first'));
        expect(meta.tags, ['Reread']);
        expect(readerMeta.read(_seriesId('/a')), {
          'flutter_readerMode': mode,
          'flutter_readerPadding': '0.1',
        });
        expect(a.meta, {
          'flutter_rating': '$rating',
          'flutter_tags': '["Reread"]',
          'kuchie_notes': 'Side story first',
          'flutter_readerMode': mode,
          'flutter_readerPadding': '0.1',
          'webUI_readerLayout': 'double',
        });
        final again = await engine().sync(manual: true);
        expect(again.pushed + again.pulled, 0);
      });
    }

    for (final progress in ConnectChoice.values) {
      // Whichever library is used, the progress is the reader's own choice.
      for (final choice in ConnectChoice.values) {
        test('progress ${progress.name} with library ${choice.name}', () async {
          await store.setConnectChoice(choice);
          await addLocal('/a');
          await readHere('/a', '/a/1', 3);
          final a = server.addManga('/a');
          server
            ..addChapter(a, '/a/1')
            ..addChapter(a, '/a/2');
          server.chapter('/a/2').state = const ChapterState(
            read: true,
            page: 7,
            bookmarked: true,
          );
          await store.setProgressChoice(progress, series: [a.id]);
          // Only on one side: its reading is never replaced.
          final b = server.addManga('/b');
          server.addChapter(b, '/b/1');
          server.chapter('/b/1').state = const ChapterState(read: true);
          await addLocal('/c');
          await readHere('/c', '/c/1', 4);
          final c = server.addManga('/c', inLibrary: false);
          server.addChapter(c, '/c/1');
          await engine().sync();
          expect(server.chapter('/b/1').state.read, isTrue);
          expect((await stateHere('/c', '/c/1'))?.page, 4);
          final page = progress == ConnectChoice.useServer ? 0 : 3;
          final read = progress != ConnectChoice.useLocal;
          expect(server.chapter('/a/1').state.page, page);
          expect(server.chapter('/a/2').state.read, read);
          expect((await stateHere('/a', '/a/1'))?.page ?? 0, page);
          final second = await stateHere('/a', '/a/2');
          expect(second?.read ?? false, read);
          // Bookmarks of both sides stay.
          expect(second?.bookmarked, isTrue);
          expect(server.chapter('/a/2').state.bookmarked, isTrue);
          // Only the first sync chooses; nothing is left to send after it.
          final again = await engine().sync(manual: true);
          expect(again.pushed + again.pulled, 0);
        });
      }
    }

    test('use the iPhone library: the server follows the iPhone', () async {
      await store.setConnectChoice(ConnectChoice.useLocal);
      await addLocal('/a');
      await readHere('/a', '/a/1', 3);
      final a = server.addManga('/a');
      server.addChapter(a, '/a/1');
      server.addManga('/b');
      await engine().sync();
      expect(await libraryHere(), {_seriesId('/a')});
      expect(server.mangas.values.where((m) => m.inLibrary).map((m) => m.url), [
        '/a',
      ]);
      expect(server.chapter('/a/1').state.page, 3);
    });
  });

  group('after the first sync', () {
    late _Manga a;

    setUp(() async {
      a = server.addManga('/a');
      server
        ..addChapter(a, '/a/1')
        ..addChapter(a, '/a/2');
      await addLocal('/a');
      await engine().sync();
      server.writes.clear();
      clock = clock.add(const Duration(hours: 1));
    });

    test('syncing twice without changes sends and writes nothing', () async {
      final first = await engine().sync(manual: true);
      final second = await engine().sync(manual: true);
      expect(first.pushed + first.pulled, 0);
      expect(second.pushed + second.pulled, 0);
      expect(server.writes, isEmpty);
    });

    test('a read here reaches the server (scenario 2)', () async {
      await readHere('/a', '/a/1', 5);
      final report = await engine().sync();
      expect(report.pushed, 1);
      expect(server.chapter('/a/1').state.page, 5);
      // The server's own read time does not come back as a new read.
      final again = await engine().sync(manual: true);
      expect(again.pushed + again.pulled, 0);
    });

    test('a read on the server reaches the iPhone (scenario 3)', () async {
      server.chapter('/a/2').state = ChapterState(
        read: true,
        page: 7,
        readAt: DateTime.utc(2026, 11, 1, 12, 30),
      );
      await engine().sync(manual: true);
      expect(
        await stateHere('/a', '/a/2'),
        ChapterState(
          read: true,
          page: 7,
          readAt: DateTime.utc(2026, 11, 1, 12, 30),
        ),
      );
      expect(server.writes, isEmpty);
    });

    test('bookmarked pages go both ways and join', () async {
      final id = _chapterId('/a/1');
      Future<Set<int>> here() async => decodeBookmarks(
        isBookmarked: (await stateHere('/a', '/a/1'))?.bookmarked ?? false,
        pages: (await catalog.bookmarkPages(_seriesId('/a')))[id],
      );
      Set<int> there() {
        final state = server.chapter('/a/1').state;
        return decodeBookmarks(
          isBookmarked: state.bookmarked,
          pages: state.bookmarkPages,
        );
      }

      // What another Kuchie does on the same server.
      void elsewhere(Set<int> pages) {
        final chapter = server.chapter('/a/1');
        server.pagesKept[chapter.id] = encodeBookmarks(pages)!;
        chapter.state = chapter.state.copyWith(bookmarks: pages);
      }

      await catalog.changeBookmarks(_seriesId('/a'), id, add: {11, 43});
      await engine().sync();
      expect(there(), {11, 43});
      expect(server.writes, ['setBookmarkPages', 'updateChapters']);
      final again = await engine().sync(manual: true);
      expect(again.pushed + again.pulled, 0);

      elsewhere({11, 43, 50});
      await engine().sync(manual: true);
      expect(await here(), {11, 43, 50});

      // Changed on both at once: each change counts.
      elsewhere({43, 50, 60});
      await catalog.changeBookmarks(
        _seriesId('/a'),
        id,
        add: {2},
        remove: {50},
      );
      await engine().sync(manual: true);
      expect(await here(), {2, 43, 60});
      expect(there(), {2, 43, 60});

      // The last one taken off here leaves nothing behind there.
      await catalog.changeBookmarks(
        _seriesId('/a'),
        id,
        remove: {2, 43, 60},
      );
      await engine().sync(manual: true);
      expect(there(), isEmpty);
      expect(server.pagesKept, isEmpty);
      final last = await engine().sync(manual: true);
      expect(last.pushed + last.pulled, 0);
    });

    test('marking unread here clears it on the server (scenario 4)', () async {
      server.chapter('/a/1').state = ChapterState(
        read: true,
        readAt: DateTime.utc(2026, 11, 1, 12, 30),
      );
      await engine().sync(manual: true);
      server.writes.clear();
      await catalog.setChapterMarks(_seriesId('/a'), [
        _chapterId('/a/1'),
      ], read: false);
      await engine().sync();
      expect(server.chapter('/a/1').state.read, isFalse);
      expect(server.writes, ['updateChapters']);
    });

    test(
      'removed on the server while read here: reading wins (scenario 5)',
      () async {
        a.inLibrary = false;
        clock = clock.add(const Duration(minutes: 1));
        await readHere('/a', '/a/1', 2);
        // History times are the real clock's; the last sync was earlier.
        await prefs.setInt(
          SyncStateStore.lastSuccessAtKey,
          DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
        );
        await engine().sync();
        expect(await libraryHere(), {_seriesId('/a')});
        expect(a.inLibrary, isTrue);
      },
    );

    test('removed on the server without reading here: it leaves', () async {
      a.inLibrary = false;
      await engine().sync(manual: true);
      expect(await libraryHere(), isEmpty);
    });

    test('categories move both ways (scenario 6)', () async {
      await catalog.createCategory('Action');
      await catalog.setCategories(_seriesId('/a'), ['Action']);
      final ended = <SyncReport>[];
      final report = await (engine()..onCycleEnd = ended.add).sync();
      // A category made on the server counts as sent, so the library asks
      // the server's categories again (sync_refreshes_library_test).
      expect(ended, [report]);
      expect(report.pushed, greaterThan(0));
      final action = server.categoryNames.entries.single;
      expect(action.value, 'Action');
      expect(a.categories, {action.key});

      final drama = server.addCategory('Drama');
      a.categories.add(drama);
      await engine().sync(manual: true);
      expect((await catalog.syncSeries()).single.categories.toSet(), {
        'Action',
        'Drama',
      });
    });

    test('a category made on the server counts as sent even when moving '
        'series into it fails', () async {
      await catalog.createCategory('Action');
      await catalog.setCategories(_seriesId('/a'), ['Action']);
      server.refuseCategoryMoves = true;
      final ended = <SyncReport>[];
      final report = await (engine()..onCycleEnd = ended.add).sync();
      expect(server.categoryNames.values, ['Action']);
      // The server's library shows the new, still empty category: the
      // library has to ask its categories again.
      expect(report.pushed, greaterThan(0));
      expect(ended.single.pushed, greaterThan(0));
    });

    test('rating and tags from Server mode come here and turn the kind on '
        '(scenario 8)', () async {
      expect(store.includes(SyncDataKind.seriesMeta), isFalse);
      a.meta
        ..['flutter_rating'] = '4'
        ..['flutter_tags'] = '["Reread","Favourite"]';
      await engine().sync(manual: true);
      final meta = await catalog.seriesMeta(_seriesId('/a'));
      expect(meta.rating, 4);
      expect(meta.tags, ['Reread', 'Favourite']);
      expect(server.writes, isEmpty);
      expect(store.includes(SyncDataKind.seriesMeta), isTrue);
    });

    group('combined sources go with the library', () {
      const link = '{"g":"x","p":0}';
      Future<SeriesMeta> here() async {
        final meta = await catalog.seriesMeta(_seriesId('/a'));
        return SeriesMeta(
          rating: meta.rating == 0 ? null : meta.rating,
          notes: meta.notes.isEmpty ? null : meta.notes,
          edits: meta.edits,
        );
      }

      setUp(() async {
        // Stays here: the reader never asked to sync it.
        await catalog.setNotes(_seriesId('/a'), 'Mine');
      });

      test('from the server', () async {
        a.meta[sourceGroupMetaKey] = link;
        await engine().sync(manual: true);
        expect((await here()).edits, {sourceGroupMetaKey: link});
        expect((await here()).notes, 'Mine');
        expect(store.includes(SyncDataKind.seriesMeta), isFalse);
        expect(server.writes, isEmpty);

        // Split there, split here.
        a.meta.remove(sourceGroupMetaKey);
        await engine().sync(manual: true);
        expect((await here()).edits, isEmpty);
        expect((await here()).notes, 'Mine');
        expect(server.writes, isEmpty);
      });

      test('to the server, and nothing else with them', () async {
        await catalog.setEdits(_seriesId('/a'), {
          sourceGroupMetaKey: link,
          'kuchie_title': 'My title',
        });
        await engine().sync();
        expect(a.meta, {sourceGroupMetaKey: link});
        final quiet = await engine().sync(manual: true);
        expect(quiet.pushed + quiet.pulled, 0);

        await catalog.setEdits(_seriesId('/a'), {'kuchie_title': 'My title'});
        await engine().sync();
        expect(a.meta, isEmpty);
        expect((await here()).edits, {'kuchie_title': 'My title'});

        // Asked for later, the rest follows; nothing is taken as deleted.
        await store.setIncludes(SyncDataKind.seriesMeta, true);
        await engine().sync(manual: true);
        expect(a.meta, {'kuchie_notes': 'Mine', 'kuchie_title': 'My title'});
        expect((await here()).notes, 'Mine');
      });

      test('not at all while the library is left out', () async {
        await store.setIncludes(SyncDataKind.library, false);
        await catalog.setEdits(_seriesId('/a'), {sourceGroupMetaKey: link});
        await engine().sync(manual: true);
        expect(a.meta, isEmpty);
      });
    });

    test(
      'notes here reach the server; clearing them deletes the key',
      () async {
        await store.setIncludes(SyncDataKind.seriesMeta, true);
        await catalog.setNotes(_seriesId('/a'), 'Read the side story first');
        await engine().sync();
        expect(a.meta['kuchie_notes'], 'Read the side story first');
        await catalog.setNotes(_seriesId('/a'), '');
        await engine().sync();
        expect(a.meta, isNot(contains('kuchie_notes')));
        final quiet = await engine().sync(manual: true);
        expect(quiet.pushed + quiet.pulled, 0);
      },
    );

    test('reader settings merge per key; other clients keep theirs '
        '(scenario 7)', () async {
      a.meta['webUI_readerLayout'] = 'double';
      a.meta['flutter_readerPadding'] = '0.1';
      await readerMeta.patch(_seriesId('/a'), 'flutter_readerMode', 'webtoon');
      await engine().sync();
      expect(a.meta, {
        'webUI_readerLayout': 'double',
        'flutter_readerPadding': '0.1',
        'flutter_readerMode': 'webtoon',
      });
      expect(readerMeta.read(_seriesId('/a')), {
        'flutter_readerMode': 'webtoon',
        'flutter_readerPadding': '0.1',
      });
      await readerMeta.patch(_seriesId('/a'), 'flutter_readerMode', null);
      await engine().sync();
      expect(a.meta, isNot(contains('flutter_readerMode')));
      expect(a.meta['webUI_readerLayout'], 'double');
    });

    test('a turned-off kind stays out of the merge', () async {
      await store.setIncludes(SyncDataKind.progress, false);
      await readHere('/a', '/a/1', 5);
      server.chapter('/a/2').state = ChapterState(
        page: 9,
        readAt: DateTime.utc(2026, 11, 1, 12, 30),
      );
      await engine().sync(manual: true);
      expect(server.chapter('/a/1').state.page, 0);
      expect(await stateHere('/a', '/a/2'), isNull);
    });
  });

  group('pauses (scenarios 12–14)', () {
    test('a reset server pauses sync and asks', () async {
      await store.setServerIdentity('server-a');
      reachability = const SuwayomiReachable('http://server', 'server-b');
      final report = await engine().sync();
      expect(report.outcome, SyncOutcome.actionNeeded);
      expect(
        statuses.last,
        const SyncActionNeeded(SyncActionReason.serverChanged),
      );
    });

    test('an expired login asks to sign in again', () async {
      reachability = const SuwayomiAuthFailed('http://server');
      final report = await engine().sync();
      expect(report.outcome, SyncOutcome.actionNeeded);
      expect(
        statuses.last,
        const SyncActionNeeded(SyncActionReason.loginExpired),
      );
    });

    test('an Unauthorized answer mid-cycle asks to sign in too', () async {
      final failing = _UnauthorizedServer();
      final report = await SyncEngine(
        catalog: () async => catalog,
        store: store,
        probe: () async => reachability,
        backendAt: (_) => failing,
        localSources: () async => const {},
        ensureServerIdentity: (_) async => 'server-a',
        onStatus: statuses.add,
      ).sync();
      expect(report.outcome, SyncOutcome.actionNeeded);
    });

    test('with sync off nothing runs', () async {
      await store.forgetServer();
      final report = await engine().sync();
      expect(report.outcome, SyncOutcome.skipped);
      expect(statuses, [const SyncOff()]);
    });
  });

  test('an unreachable server backs off; a manual sync tries anyway', () async {
    reachability = const SuwayomiUnreachable();
    final sync = engine();
    expect((await sync.sync()).outcome, SyncOutcome.unreachable);
    expect(statuses.last, isA<SyncWaitingForServer>());
    expect((await sync.sync()).outcome, SyncOutcome.skipped);
    clock = clock.add(const Duration(minutes: 2));
    expect((await sync.sync()).outcome, SyncOutcome.unreachable);
    clock = clock.add(const Duration(minutes: 2));
    expect((await sync.sync()).outcome, SyncOutcome.skipped);
    reachability = const SuwayomiReachable('http://server', 'server-a');
    expect((await sync.sync(manual: true)).outcome, SyncOutcome.synced);
  });

  test('once the server answers again the wait is over', () async {
    reachability = const SuwayomiUnreachable();
    final sync = engine();
    await sync.sync();
    reachability = const SuwayomiReachable('http://server', 'server-a');
    expect((await sync.sync()).outcome, SyncOutcome.skipped);
    sync.forgetFailures();
    expect((await sync.sync()).outcome, SyncOutcome.synced);
  });

  group('the server going silent in a cycle', () {
    late _GoesSilent silent;

    setUp(() {
      server = silent = _GoesSilent(
        () => reachability = const SuwayomiUnreachable(),
      );
    });

    /// It answers again, and the wait its silence set is over.
    void back() {
      silent
        ..answers = null
        ..asked.clear();
      reachability = const SuwayomiReachable('http://server', 'server-a');
      clock = clock.add(const Duration(minutes: 2));
    }

    test('keeps what came in; the next one goes on from there', () async {
      for (var n = 0; n < 20; n++) {
        server.addChapter(server.addManga('/$n'), '/$n/1').state = ChapterState(
          read: true,
          readAt: DateTime.utc(2026, 10, 1),
        );
      }
      silent.answers = 3;
      final sync = engine();
      final report = await sync.sync();
      expect(report.outcome, SyncOutcome.unreachable);
      // The library is all here, and nothing failed: its reading comes later.
      expect(await libraryHere(), hasLength(20));
      expect(store.seriesErrors.values, everyElement('interrupted'));
      expect(store.seriesErrors, hasLength(17));
      expect(statuses.last, isA<SyncWaitingForServer>());
      expect(store.log.first.outcome, 'unreachable');
      // Nobody waits for the rest to fail, one after another.
      expect(silent.asked.length, lessThan(12));

      final left = store.seriesErrors.length;
      back();
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(silent.asked, hasLength(left), reason: 'not from the beginning');
      expect(store.seriesErrors, isEmpty);
      for (var n = 0; n < 20; n++) {
        expect((await stateHere('/$n', '/$n/1'))?.read, isTrue);
      }
    });

    test('decides nothing about a series read here meanwhile', () async {
      final manga = server.addManga('/a');
      server.addChapter(manga, '/a/1');
      await addLocal('/a');
      final sync = engine();
      await sync.sync();
      // Removed on the server, read here since: it stays.
      manga.inLibrary = false;
      await readHere('/a', '/a/1', 3);
      silent.answers = 0;
      clock = DateTime.now().toUtc().add(const Duration(days: 1));
      expect((await sync.sync()).outcome, SyncOutcome.unreachable);
      expect(await libraryHere(), {_seriesId('/a')});

      back();
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(await libraryHere(), {_seriesId('/a')});
      expect(manga.inLibrary, isTrue);
      expect(server.chapter('/a/1').state.page, 3);
    });

    test('files read, marked or deleted here wait for nothing', () async {
      server.addChapter(server.addManga('/a'), '/a/1');
      await addLocal('/a');
      final sync = engine();
      await sync.sync();
      Future<LocalSeries> import(String name) => catalog.importArchive(
        zip(p.join(workspace.path, '$name.cbz'), {
          '1.png': picture(name.length),
          '2.png': picture(99),
        }),
      );
      final kept = await import('Kept');
      final deleted = await import('Deleted');
      for (final series in [kept, deleted]) {
        final chapter = series.chapters.single.id;
        await catalog.setProgress(series.id, chapter, 1);
        await catalog.setChapterMarks(series.id, [chapter], bookmarked: true);
      }
      await catalog.createCategory('Reading');
      await catalog.setCategories(kept.id, ['Reading']);
      await catalog.removeChapter(deleted.id, deleted.chapters.single.id);
      await readHere('/a', '/a/1', 1);
      final reachable = reachability;
      reachability = const SuwayomiUnreachable();
      clock = clock.add(const Duration(minutes: 1));
      expect((await sync.sync()).outcome, SyncOutcome.unreachable);
      final waiting = await SyncJournal(catalog).pending();
      expect(waiting.length, greaterThan(2));
      // What was read of /a, and the new category.
      expect((statuses.last as SyncWaitingForServer).pending, 2);
      reachability = reachable;
      back();
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(await SyncJournal(catalog).pending(), isEmpty);
      final now = (await catalog.find(kept.id))!.chapters.single;
      expect(now.progress, 1, reason: 'the sync leaves the file as it was');
    });

    test('while sending leaves the rest for the next one', () async {
      for (final url in ['/a', '/b']) {
        server.addChapter(server.addManga(url), '$url/1');
        await addLocal(url);
      }
      final sync = engine();
      await sync.sync();
      await readHere('/a', '/a/1', 3);
      await readHere('/b', '/b/1', 4);
      silent.silentWrites = true;
      clock = clock.add(const Duration(minutes: 1));
      expect((await sync.sync()).outcome, SyncOutcome.unreachable);
      expect(silent.refused, 1, reason: 'the other one would fail too');
      expect(await SyncJournal(catalog).pending(), isNotEmpty);
      expect((statuses.last as SyncWaitingForServer).pending, 2);

      silent.silentWrites = false;
      back();
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(server.chapter('/a/1').state.page, 3);
      expect(server.chapter('/b/1').state.page, 4);
      expect(await SyncJournal(catalog).pending(), isEmpty);
    });

    test('at its other address counts too', () async {
      for (var n = 0; n < 20; n++) {
        server.addChapter(server.addManga('/$n'), '/$n/1');
      }
      server = silent = _GoesSilent(
        () => reachability = const SuwayomiReachable('http://two', 'server-a'),
      )..mangas.addAll(server.mangas);
      silent.answers = 0;
      final report = await engine().sync();
      expect(report.outcome, SyncOutcome.unreachable);
      expect(silent.asked.length, lessThan(12));
    });

    test('one series failing while it answers is no silence', () async {
      server.addManga('/a');
      final failing = server.addManga('/b');
      silent.fails.add(failing.id);
      final report = await engine().sync();
      expect(report.outcome, SyncOutcome.synced);
      expect(report.seriesErrors, {
        _seriesId('/b'): SyncSeriesError.requestFailed,
      });
    });

    test('in a first sync drops nothing added here meanwhile', () async {
      await store.setConnectChoice(ConnectChoice.useServer);
      server.addChapter(server.addManga('/a'), '/a/1');
      await addLocal('/old');
      silent.answers = 0;
      final sync = engine();
      expect((await sync.sync()).outcome, SyncOutcome.unreachable);
      expect(await libraryHere(), {_seriesId('/a')});

      await addLocal('/mine');
      back();
      await sync.sync();
      expect(await libraryHere(), {_seriesId('/a'), _seriesId('/mine')});
    });

    test(
      "in a first sync leaves this iPhone's library the chosen one",
      () async {
        await store.setConnectChoice(ConnectChoice.useLocal);
        final theirs = server.addManga('/theirs');
        server.addChapter(server.addManga('/a'), '/a/1');
        await addLocal('/a');
        silent.answers = 0;
        final sync = engine();
        expect((await sync.sync()).outcome, SyncOutcome.unreachable);
        expect(store.lastSuccessAt, isNull);

        back();
        expect((await sync.sync()).outcome, SyncOutcome.synced);
        expect(await libraryHere(), {_seriesId('/a')});
        expect(theirs.inLibrary, isFalse);
      },
    );
  });

  group("the reader's progress choice after a broken first sync", () {
    late _GoesSilent silent;
    late SyncEngine sync;

    /// Both sides read /a; the first sync ends before it compares them.
    Future<void> breakOff(ConnectChoice progress) async {
      server = silent = _GoesSilent(
        () => reachability = const SuwayomiUnreachable(),
      );
      await addLocal('/a');
      await readHere('/a', '/a/1', 3);
      await readHere('/a', '/a/2', 3);
      final a = server.addManga('/a');
      for (final url in ['/a/1', '/a/2']) {
        server.addChapter(a, url).state = ChapterState(
          page: 7,
          readAt: DateTime.utc(2026, 10, 1),
        );
      }
      await store.setProgressChoice(progress, series: [a.id]);
      silent.answers = 0;
      sync = engine();
      expect((await sync.sync()).outcome, SyncOutcome.unreachable);
      expect((await stateHere('/a', '/a/1'))?.page, 3);
    }

    Future<void> goOn() async {
      silent.answers = null;
      reachability = const SuwayomiReachable('http://server', 'server-a');
      clock = clock.add(const Duration(minutes: 2));
      expect((await sync.sync()).outcome, SyncOutcome.synced);
    }

    for (final (progress, page) in [
      (ConnectChoice.useServer, 7),
      (ConnectChoice.useLocal, 3),
    ]) {
      test('${progress.name} still holds for what it never compared', () async {
        await breakOff(progress);
        await goOn();
        for (final url in ['/a/1', '/a/2']) {
          expect((await stateHere('/a', url))?.page, page);
          expect(server.chapter(url).state.page, page);
        }
        // Compared once, it is over, whatever breaks off later.
        silent.answers = 0;
        await sync.sync(manual: true);
        expect(store.seriesErrors, {_seriesId('/a'): 'interrupted'});
        server.chapter('/a/2').state = ChapterState(
          page: 9,
          readAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
        );
        await goOn();
        expect((await stateHere('/a', '/a/2'))?.page, 9);
      });
    }

    test('does not undo what was read here meanwhile', () async {
      await breakOff(ConnectChoice.useServer);
      await readHere('/a', '/a/1', 5);
      await goOn();
      expect((await stateHere('/a', '/a/1'))?.page, 5);
      expect(server.chapter('/a/1').state.page, 5);
      expect((await stateHere('/a', '/a/2'))?.page, 7);
    });
  });

  group('Kuchie left in a cycle', () {
    late SyncEngine sync;

    setUp(() => sync = engine());

    void addRead(int count) {
      for (var n = 0; n < count; n++) {
        server.addChapter(server.addManga('/$n'), '/$n/1').state = ChapterState(
          read: true,
          readAt: DateTime.utc(2026, 10, 1),
        );
      }
    }

    test('keeps what a first sync brought; the next goes on there', () async {
      addRead(20);
      var asked = 0;
      server.onChapters = () {
        if (++asked == 9) sync.cancel();
      };
      expect((await sync.sync()).outcome, SyncOutcome.cancelled);
      expect(await libraryHere(), hasLength(20));
      expect(asked, lessThan(16));
      expect(store.lastSuccessAt, clock);
      expect(store.seriesErrors.values, everyElement('interrupted'));
      final left = store.seriesErrors.length;
      expect(left, inInclusiveRange(1, 19));
      // No failure: nothing waits, and the log says it was stopped.
      expect(store.lastError, isNull);
      expect(statuses.last, isA<SyncIdle>());
      expect(store.log.first.outcome, 'cancelled');

      asked = 0;
      server.onChapters = () => asked++;
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(asked, left, reason: 'not from the beginning');
      expect(store.seriesErrors, isEmpty);
      for (var n = 0; n < 20; n++) {
        expect((await stateHere('/$n', '/$n/1'))?.read, isTrue);
      }
    });

    test('writes at once, without waiting for a slow answer', () async {
      addRead(3);
      server.chaptersWhen = Completer<void>();
      server.onChapters = () => scheduleMicrotask(sync.cancel);
      final report = await sync.sync().timeout(const Duration(seconds: 5));
      expect(report.outcome, SyncOutcome.cancelled);
      expect(await libraryHere(), hasLength(3));
      // The answer nobody waits for any more fails quietly.
      server.chaptersWhen!.completeError(const SocketException('Suspended'));
      await pumpEventQueue();
    });

    test('goes on by itself when it was opened again meanwhile', () async {
      addRead(20);
      Future<SyncReport>? again;
      server.onChapters = () {
        if (again != null) return;
        sync.cancel();
        again = sync.sync();
      };
      await sync.sync();
      expect((await again!).outcome, SyncOutcome.synced);
      expect(store.seriesErrors, isEmpty);
      expect((await stateHere('/19', '/19/1'))?.read, isTrue);
      // Left once more after that: the one asked for before stays undone.
      again = null;
      statuses.clear();
      server.onChapters = () {
        again ??= sync.sync();
        sync.cancel();
      };
      expect((await sync.sync(manual: true)).outcome, SyncOutcome.cancelled);
      expect(statuses.whereType<SyncInProgress>(), hasLength(1));
    });

    test('while looking up what only this iPhone has', () async {
      addRead(2);
      await addLocal('/mine');
      server.onFind = sync.cancel;
      expect((await sync.sync()).outcome, SyncOutcome.cancelled);
      expect(await libraryHere(), hasLength(3));
      server.onFind = null;
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(server.mangas.values.map((manga) => manga.url), contains('/mine'));
    });

    test('while sending leaves the rest for the next one', () async {
      await store.setConnectChoice(ConnectChoice.useServer);
      server.addCategory('One');
      server.addManga('/a');
      await addLocal('/old');
      await sync.sync();
      // Added here since; the server is told in the next cycle.
      server.addChapter(server.addManga('/b'), '/b/1');
      await addLocal('/b', categories: ['New']);
      server.onChapters = sync.cancel;
      expect((await sync.sync()).outcome, SyncOutcome.cancelled);
      expect(server.writes, isEmpty);
      server.onChapters = null;
      expect((await sync.sync()).outcome, SyncOutcome.synced);
      expect(server.categoryNames.values, contains('New'));
    });

    test('writes nothing more when the server is being forgotten', () async {
      addRead(3);
      server.onChapters = () => sync.cancel(keep: false);
      expect((await sync.sync()).outcome, SyncOutcome.cancelled);
      expect(await libraryHere(), isEmpty);
      expect(store.lastSuccessAt, isNull);
    });
  });

  test('a silent server while looking up what only this iPhone has keeps '
      'its library', () async {
    server.addChapter(server.addManga('/a'), '/a/1');
    await addLocal('/mine');
    server.onFind = () {
      reachability = const SuwayomiUnreachable();
      throw const SocketException('Connection refused');
    };
    final sync = engine();
    expect((await sync.sync()).outcome, SyncOutcome.unreachable);
    expect(await libraryHere(), {_seriesId('/a'), _seriesId('/mine')});
    server.onFind = null;
    reachability = const SuwayomiReachable('http://server', 'server-a');
    clock = clock.add(const Duration(minutes: 2));
    expect((await sync.sync()).outcome, SyncOutcome.synced);
    expect(server.mangas.values.map((manga) => manga.url), contains('/mine'));
  });

  test('a cycle stopped at a new series leaves its reading for the '
      'next', () async {
    server.addChapter(server.addManga('/a'), '/a/1').state = ChapterState(
      readAt: DateTime.utc(2026, 10, 30),
    );
    await engine().sync();
    server.addChapter(server.addManga('/new'), '/new/1').state = ChapterState(
      read: true,
      readAt: DateTime.utc(2026, 10, 1),
    );
    final sync = engine();
    server.onChapters = sync.cancel;
    expect((await sync.sync()).outcome, SyncOutcome.cancelled);
    server.onChapters = null;
    expect((await sync.sync()).outcome, SyncOutcome.synced);
    expect((await stateHere('/new', '/new/1'))?.read, isTrue);
    expect(store.seriesErrors, isEmpty);
  });

  test('a trigger during a cycle runs one more after it', () async {
    final sync = engine();
    final first = sync.sync();
    final second = sync.sync();
    expect(identical(await first, await second), isTrue);
    // The first cycle and the rerun it was asked for.
    expect(statuses.whereType<SyncInProgress>(), hasLength(2));
  });

  test('each cycle lands in the log; series errors are kept', () async {
    reachability = const SuwayomiUnreachable();
    await engine().sync();
    reachability = const SuwayomiReachable('http://server', 'server-a');
    server.canCreate = false;
    await addLocal('/new');
    await engine().sync(manual: true);
    expect(store.log.map((entry) => entry.outcome), ['synced', 'unreachable']);
    expect(store.log.first.seriesErrors, 1);
    expect(store.seriesErrors, {_seriesId('/new'): 'notOnServer'});
  });

  test('pushed changes leave the outbox; failed ones stay', () async {
    server.addManga('/a');
    await addLocal('/a');
    await engine().sync();
    final journal = SyncJournal(catalog);
    await readHere('/a', '/a/1', 1);
    expect(await journal.pending(), isNotEmpty);
    await engine().sync();
    expect(await journal.pending(), isEmpty);

    server.canCreate = false;
    await addLocal('/new');
    await engine().sync();
    expect(await journal.pending(), isNotEmpty);
  });

  test('a series the server cannot take holds nothing else back', () async {
    server.addManga('/a');
    await addLocal('/a');
    await engine().sync();
    server.canCreate = false;
    await addLocal('/new');
    await readHere('/new', '/new/1', 5);
    await readHere('/a', '/a/1', 1);
    statuses.clear();
    await engine().sync();
    // Synced, not "Syncing…": what is left waits for that series only.
    expect(statuses.last, isA<SyncIdle>());
    final journal = SyncJournal(catalog);
    final waiting = await journal.pending();
    expect(waiting.map(syncChangeSeries).toSet(), {_seriesId('/new')});

    // Read again: its entry is replaced, so the outbox does not grow.
    await readHere('/new', '/new/1', 7);
    await engine().sync();
    expect(await journal.pending(), hasLength(waiting.length));
    expect(statuses.last, isA<SyncIdle>());

    // Once the server takes it, what was read here goes there.
    server.canCreate = true;
    server.sourceChapters = {
      '/new': ['/new/1'],
    };
    expect((await engine().sync(manual: true)).seriesErrors, isEmpty);
    expect(server.chapter('/new/1').state.page, 7);
    expect(await journal.pending(), isEmpty);
  });

  test(
    'a series whose source fails keeps its changes; the rest leave',
    () async {
      server.addManga('/a');
      await addLocal('/a');
      await engine().sync();
      server.sourceChapters = null;
      await addLocal('/new');
      await readHere('/new', '/new/1', 5);
      await readHere('/a', '/a/1', 1);
      statuses.clear();
      expect((await engine().sync()).seriesErrors, {
        _seriesId('/new'): SyncSeriesError.requestFailed,
      });
      expect(
        (await SyncJournal(catalog).pending()).map(syncChangeSeries).toSet(),
        {_seriesId('/new')},
      );
      expect(statuses.last, isA<SyncIdle>());
    },
  );

  test('away from the server, changes of a series it cannot take are not '
      'counted as waiting', () async {
    // The first sync turns the outbox on.
    await engine().sync();
    server.canCreate = false;
    await addLocal('/new');
    await readHere('/new', '/new/1', 5);
    await engine().sync();
    expect(store.seriesErrors.keys, [_seriesId('/new')]);
    expect(await SyncJournal(catalog).pending(), isNotEmpty);
    reachability = const SuwayomiUnreachable();
    await engine().sync(manual: true);
    expect(statuses.last, isA<SyncWaitingForServer>());
    expect((statuses.last as SyncWaitingForServer).pending, 0);
  });

  test('paused sync asks the server nothing; turned on, it sends what '
      'changed meanwhile', () async {
    server.addManga('/a');
    await addLocal('/a');
    final sync = engine();
    await sync.sync();
    await store.setPaused(true);
    expect(sync.enabled, isFalse);
    expect(sync.connected, isTrue);
    server.writes.clear();
    clock = clock.add(const Duration(minutes: 1));
    await readHere('/a', '/a/1', 4);
    var probed = false;
    reachability = const SuwayomiReachable('http://server', 'server-a');
    final paused = SyncEngine(
      catalog: () async => catalog,
      store: store,
      probe: () async {
        probed = true;
        return reachability;
      },
      backendAt: (_) => server,
      localSources: () async => sources,
      ensureServerIdentity: (_) async => 'server-a',
      clock: () => clock,
      onStatus: statuses.add,
    );
    expect((await paused.sync(manual: true)).outcome, SyncOutcome.skipped);
    expect(probed, isFalse);
    expect(statuses.last, isA<SyncOff>());
    expect(server.writes, isEmpty);

    await store.setPaused(false);
    server.addChapter(server.mangas.values.single, '/a/1');
    expect((await paused.sync(manual: true)).outcome, SyncOutcome.synced);
    expect(server.chapter('/a/1').state.page, 4);
  });

  test('a page the server holds without a read time is left alone', () async {
    final manga = server.addManga('/a');
    server.addChapter(manga, '/a/1').state = const ChapterState(page: 12);
    server.addChapter(manga, '/a/2').state = const ChapterState(
      read: true,
      page: 30,
    );
    await engine().sync(manual: true);
    server.writes.clear();
    // Full passes compare every chapter again.
    await engine().sync(manual: true);
    await engine().sync(manual: true);
    expect(server.writes, isNot(contains('updateChapters')));
    expect(server.chapter('/a/1').state.page, 12);
    expect(server.chapter('/a/2').state.page, 30);

    // Reading here still goes out.
    clock = clock.add(const Duration(minutes: 1));
    await readHere('/a', '/a/1', 3);
    await engine().sync(manual: true);
    expect(server.chapter('/a/1').state.page, 3);
  });

  group('series no extension here reads ("Needs server")', () {
    test('join the library and sync their reading', () async {
      final manga = server.addManga('/n', sourceId: '9');
      server.addChapter(manga, '/n/1').state = ChapterState(
        read: true,
        page: 3,
        readAt: DateTime.utc(2026, 10, 1),
      );
      server.addChapter(manga, '/n/2');
      final report = await engine().sync();
      final id = serverOnlySeriesId(manga.id);
      expect(await libraryHere(), {id});
      expect(report.notReadableHere, 1);
      expect(store.log.first.serverOnly, 1);
      final series = (await catalog.syncSeries()).single;
      expect(series.source?.sourceId, serverOnlySourceId);
      expect(series.title, 'Title /n');
      final states = await catalog.syncChapterStates(id);
      expect(states[kuchieLocatorId('/n/1')]?.read, isTrue);

      // Read here through the server: it goes back like any read.
      clock = clock.add(const Duration(minutes: 1));
      await catalog.recordRemoteRead(
        series: LocalSeries(id: id, title: series.title, chapters: const []),
        chapterId: kuchieLocatorId('/n/2'),
        chapterTitle: 'Chapter /n/2',
        progress: 5,
      );
      await engine().sync();
      expect(server.chapter('/n/2').state.page, 5);
    });

    group('kept from another server', () {
      LocalSeriesSource sourceOf(String url) => LocalSeriesSource(
        sourceId: serverOnlySourceId,
        mangaId: '1',
        locator: serverOnlyLocator('9', url),
      );

      Future<void> keep(String id, String url, int page) async {
        await catalog.setInLibrary(
          seriesId: id,
          title: 'Old $url',
          inLibrary: true,
          source: sourceOf(url),
        );
        await catalog.recordRemoteRead(
          series: LocalSeries(id: id, title: 'Old $url', chapters: const []),
          chapterId: kuchieLocatorId('$url/1'),
          chapterTitle: '1',
          progress: page,
        );
      }

      Future<Map<String, String>> titles() async => {
        for (final series in await catalog.syncSeries())
          if (series.inLibrary)
            parseServerOnlyLocator(series.source!.locator).url: series.title,
      };

      test('one whose number the new server gives another manga stays '
          'itself', () async {
        final manga = server.addManga('/other', sourceId: '9');
        server.addChapter(manga, '/other/1');
        await keep(serverOnlySeriesId(manga.id), '/old', 7);

        await engine().sync(manual: true);
        expect(await titles(), {'/old': 'Old /old', '/other': 'Title /other'});
        expect(server.chapter('/other/1').state.page, 0);
        expect((await server.library()).single.url, '/other');
        final old = (await catalog.syncSeries()).firstWhere(
          (series) => series.title == 'Old /old',
        );
        expect(serverOnlyRemoteId(old.id), isNull);
        final states = await catalog.syncChapterStates(old.id);
        expect(states[kuchieLocatorId('/old/1')]?.page, 7);
        // Settled: nothing moves again.
        final again = await engine().sync(manual: true);
        expect(again.pulled + again.pushed, 0);
        expect((await titles()).length, 2);
      });

      test('using the iPhone library keeps them on the server', () async {
        await store.setConnectChoice(ConnectChoice.useLocal);
        final manga = server.addManga('/a', sourceId: '9');
        server.addManga('/gone', sourceId: '9');
        await keep(serverOnlySeriesId(manga.id), '/a', 1);
        await engine().sync(manual: true);
        expect((await server.library()).map((series) => series.url), ['/a']);
        expect((await titles()).keys, ['/a']);
      });

      test('the same manga under another number is one series', () async {
        final a = server.addManga('/a', sourceId: '9');
        final b = server.addManga('/b', sourceId: '9');
        server.addChapter(a, '/a/1');
        server.addChapter(b, '/b/1');
        // The old server numbered them the other way round.
        await keep(serverOnlySeriesId(a.id), '/b', 2);
        await keep(serverOnlySeriesId(b.id), '/a', 1);

        await engine().sync(manual: true);
        expect((await titles()).keys.toSet(), {'/a', '/b'});
        expect(await libraryHere(), {
          serverOnlySeriesId(a.id),
          serverOnlySeriesId(b.id),
        });
        expect(server.chapter('/a/1').state.page, 1);
        expect(server.chapter('/b/1').state.page, 2);
      });
    });

    test('carry the name and page of their extension', () async {
      final manga = server.addManga('/n', sourceId: '9');
      // As Kuchie stored them before it kept either.
      await engine().sync();
      expect((await catalog.syncSeries()).single.source?.sourceName, isNull);

      manga
        ..sourceName = 'Some Source (EN)'
        ..webUrl = 'https://source.example/n';
      await engine().sync();
      final source = (await catalog.syncSeries()).single.source!;
      expect(source.sourceName, 'Some Source (EN)');
      expect('${source.webUrl}', 'https://source.example/n');
      expect(source.sourceId, serverOnlySourceId);
      expect(server.writes, isEmpty);
    });

    test('become the real series once the extension is here', () async {
      final manga = server.addManga('/n', sourceId: '9');
      server.addChapter(manga, '/n/1').state = ChapterState(
        read: true,
        page: 2,
        readAt: DateTime.utc(2026, 10, 1),
      );
      await engine().sync();
      expect(await libraryHere(), {serverOnlySeriesId(manga.id)});

      sources['9'] = SyncLocalSource(
        id: 'q:9',
        catalogOrigin: _origin,
        name: 'Q',
      );
      await engine().sync();
      final real = localSeriesIdFor(
        origin: _origin,
        sourceId: 'q:9',
        mangaId: kuchieLocatorId('/n'),
      );
      expect(await libraryHere(), {real});
      expect(
        (await catalog.syncChapterStates(real))[kuchieLocatorId('/n/1')]?.read,
        isTrue,
      );
      expect(
        await catalog.syncChapterStates(serverOnlySeriesId(manga.id)),
        isEmpty,
      );
      expect(
        await SyncJournal(
          catalog,
        ).remoteIdFor('suwayomi', SyncLinkKind.series, real),
        manga.id,
      );
    });
  });

  // Kuchie 2.1 and earlier read Shinigami itself, under ids of their own.
  test('old Shinigami series keep their sync state', () async {
    const package = 'eu.kanade.tachiyomi.extension.id.shinigami';
    const uuid = 'bd6e8536-6af4-4bf1-b159-8b79284799d0';
    const read = '42577280-3648-4317-a758-2404e06e35da';
    const half = '5f0c8a52-1b1a-4f5e-9f34-4b8cf2d7a001';
    sources['3411809758861089969'] = SyncLocalSource(
      id: '$package:3411809758861089969',
      catalogOrigin: Uri.parse('https://raw.githubusercontent.com'),
      name: 'Shinigami',
    );
    final manga = server.addManga(uuid, sourceId: '3411809758861089969')
      ..categories.add(server.addCategory('Manhwa'));
    server.addChapter(manga, read).state = ChapterState(
      read: true,
      bookmarked: true,
      readAt: DateTime.utc(2026, 10, 1),
    );
    server.addChapter(manga, half).state = ChapterState(
      page: 7,
      readAt: DateTime.utc(2026, 10, 2),
    );
    await engine().sync();
    final id = (await libraryHere()).single;
    final oldId = localSeriesIdFor(
      origin: Uri.parse('https://api.shinigami.io'),
      sourceId: package,
      mangaId: uuid,
    );
    await catalog.close();

    // The same library as the old version stored it.
    final path = p.join(workspace.path, 'catalog', 'catalog.sqlite');
    Map<String, Object> dump(Database db) => {
      for (final row in db.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%'",
      ))
        '${row['name']}': db
            .select('SELECT * FROM ${row['name']}')
            .map((row) => '${row.values}')
            .toSet(),
    };
    final db = sqlite3.open(path);
    // Not kept: reader settings come from the server again.
    db.execute("DELETE FROM sync_base WHERE kind = 'reader_meta'");
    final before = dump(db);
    db.execute('PRAGMA foreign_keys = OFF');
    for (final table in before.keys) {
      for (final column in db.select('PRAGMA table_info($table)')) {
        if (column['type'] != 'TEXT') continue;
        for (final (now, then) in [
          (id, oldId),
          ('"$package:3411809758861089969"', '"$package"'),
          for (final url in [uuid, read, half]) (kuchieLocatorId(url), url),
        ]) {
          final name = column['name'];
          db.execute('UPDATE $table SET $name = replace($name, ?, ?)', [
            now,
            then,
          ]);
        }
      }
    }
    expect(dump(db), isNot(before));
    db
      ..execute('PRAGMA user_version = 8')
      ..close();

    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
    expect(await libraryHere(), {id});
    final moved = sqlite3.open(path);
    expect(
      dump(moved),
      before,
      reason: 'every row is as the normal extension would have stored it',
    );
    moved.close();

    server.writes.clear();
    final report = await engine().sync(manual: true);
    expect(report.pushed, 0);
    expect(server.writes, isEmpty);
    expect(await libraryHere(), {id});
  });
}

/// Answers so many requests for chapters, then none.
class _GoesSilent extends _FakeServer {
  _GoesSilent(this._onSilence);

  final void Function() _onSilence;

  /// How many are left; null for all.
  int? answers;
  bool silentWrites = false;
  final asked = <String>[];
  int refused = 0;

  /// Mangas whose request fails alone.
  final fails = <String>{};

  Never _silence() {
    _onSilence();
    throw const SocketException('Connection refused');
  }

  @override
  Future<List<RemoteChapter>> chaptersOf(String seriesId) async {
    asked.add(seriesId);
    if (fails.contains(seriesId)) throw const SocketException('Reset');
    if (answers case final left?) {
      if (left == 0) _silence();
      answers = left - 1;
    }
    return super.chaptersOf(seriesId);
  }

  @override
  Future<List<RemoteChapter>> updateChapters(
    List<String> chapterIds,
    ChapterPatch patch,
  ) async {
    if (silentWrites) {
      refused++;
      _silence();
    }
    return super.updateChapters(chapterIds, patch);
  }
}

class _UnauthorizedServer extends _FakeServer {
  @override
  Future<List<RemoteSeries>> library() async => throw OperationException(
    graphqlErrors: [const GraphQLError(message: 'Unauthorized')],
  );
}
