// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_mihon_backup.dart';
import 'package:kuchie/src/features/settings/data/backup/mihon_backup_codec.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:path/path.dart' as p;

const _mihonId = -1234567890123456789;
const _localSource = 'eu.kanade.tachiyomi.extension.en.demo:$_mihonId';
final _origin = Uri.parse('https://raw.githubusercontent.com');

class _FakeSources implements LocalMihonSources {
  _FakeSources({this.withSource = true});

  final bool withSource;
  final fetched = <String>[];
  final looked = <String>[];

  /// Chapter URLs the source lists, newest first.
  final listed = ['/c/3', '/c/2', '/c/1'];

  @override
  Future<Map<int, LocalMihonSource>> installed() async => {
    if (withSource)
      _mihonId: (localId: _localSource, name: 'Demo', origin: _origin),
  };

  @override
  Future<List<LocalMihonChapterRef>?> chapters(
    LocalMihonSeries series, {
    required bool fetch,
  }) async {
    // Nothing kept: every list comes from the source.
    if (!fetch) {
      looked.add(series.id);
      return null;
    }
    fetched.add(series.id);
    return [
      for (final url in listed)
        mihonChapterRef(
          id: kuchieLocatorId(url),
          locator: url == '/c/1'
              ? '$url|kuchie-chapter|eyJuYW1lIjoiT25lIiwic2NhbmxhdG9yIjoiVGVhbSJ9'
              : url,
          title: 'Chapter ${url.substring(3)}',
          number: double.parse(url.substring(3)),
        ),
    ];
  }
}

String _seriesId(String url) => localSeriesIdFor(
  origin: _origin,
  sourceId: _localSource,
  mangaId: kuchieLocatorId(url),
);

LocalSeriesSource _source(String url) => LocalSeriesSource(
  sourceId: _localSource,
  mangaId: kuchieLocatorId(url),
  locator: url,
  genres: const ['Action', 'Drama'],
  sourceName: 'Demo',
);

void main() {
  late Directory workspace;
  late LocalCatalog catalog;

  LocalCatalog open(String name) =>
      LocalCatalog(Directory(p.join(workspace.path, name)));

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-mihon-test');
    catalog = open('catalog');
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  Future<void> seed() async {
    final id = _seriesId('/m/a');
    await catalog.setInLibrary(
      seriesId: id,
      title: 'Alpha',
      inLibrary: true,
      source: _source('/m/a'),
    );
    await catalog.createCategory('Reading');
    await catalog.createCategory('Archive');
    await catalog.setCategories(id, ['Reading']);
    await catalog.setNotes(id, 'Great **art**');
    await catalog.setTags(id, ['Favorite']);
    await catalog.setRating(id, 5);
    await catalog.setEdits(id, {
      'kuchie_title': 'Alpha (mine)',
      'kuchie_status': 'ON_HIATUS',
      'kuchie_hiddenGenres': '["Drama"]',
    });
    await catalog.setChapterMarks(
      id,
      [kuchieLocatorId('/c/1')],
      read: true,
      bookmarked: true,
    );
    await catalog.recordRemoteRead(
      series: LocalSeries(
        id: id,
        title: 'Alpha',
        chapters: const [],
        source: _source('/m/a'),
      ),
      chapterId: kuchieLocatorId('/c/2'),
      chapterTitle: 'Chapter 2',
      progress: 7,
    );
    // Imported files and Kuchie's own repository have no Mihon source.
    await catalog.setInLibrary(
      seriesId: 'file',
      title: 'File',
      inLibrary: true,
    );
    await catalog.setInLibrary(
      seriesId: 'repo',
      title: 'Repo',
      inLibrary: true,
      source: const LocalSeriesSource(
        sourceId: 'kuchie-repo',
        mangaId: 'x',
        locator: 'x',
      ),
    );
  }

  test('exports the Library as a Mihon backup', () async {
    await seed();
    final sources = _FakeSources();
    final progress = <(int, int)>[];
    final export = await exportLocalMihon(
      catalog,
      sources,
      onProgress: (done, total) => progress.add((done, total)),
      now: DateTime.fromMillisecondsSinceEpoch(1765400000000),
    );
    expect(export.manga, 1);
    expect(export.skipped, 2);
    expect(export.chaptersWithoutLink, 0);
    expect(progress, [(0, 1), (1, 1)]);

    final backup = decodeMihonBackupFile(export.bytes);
    final manga = backup.manga.single;
    expect(manga.source, _mihonId);
    expect(manga.url, '/m/a');
    expect(manga.title, 'Alpha (mine)');
    expect(manga.status, 6);
    expect(manga.genre, ['Action', 'Favorite']);
    expect(manga.notes, 'Great **art**');
    expect(manga.favorite, isTrue);
    expect(backup.categories.map((c) => (c.name, c.order)), [
      ('Archive', 1),
      ('Reading', 2),
    ]);
    expect(manga.categories, [2]);
    expect(backup.sources.single.name, 'Demo');

    expect(manga.chapters.map((c) => c.url), ['/c/3', '/c/2', '/c/1']);
    final one = manga.chapters.last;
    expect(one.name, 'One');
    expect(one.scanlator, 'Team');
    expect(one.read, isTrue);
    expect(one.bookmark, isTrue);
    expect(one.sourceOrder, 2);
    final two = manga.chapters[1];
    expect(two.read, isFalse);
    expect(two.lastPageRead, 7);
    expect(manga.history.single.url, '/c/2');
  });

  test('an imported folder counts as left out', () async {
    await seed();
    final folder = await Directory(p.join(workspace.path, 'Folder')).create();
    await File(p.join(folder.path, '1.png')).writeAsBytes([1]);
    // Imported files never set in_library, and still sit in the Library.
    await catalog.importFolder(folder);
    final export = await exportLocalMihon(catalog, _FakeSources());
    expect(export.manga, 1);
    expect(export.skipped, 3);
  });

  test('a series without a link for its chapters still exports', () async {
    await seed();
    final export = await exportLocalMihon(
      catalog,
      _FakeSources()..listed.clear(),
    );
    expect(export.manga, 1);
    expect(export.chaptersWithoutLink, 2);
    expect(decodeMihonBackupFile(export.bytes).manga.single.chapters, isEmpty);
  });

  test('a backup made here imports into another iPhone', () async {
    await seed();
    final export = await exportLocalMihon(catalog, _FakeSources());
    await catalog.close();
    catalog = open('other');

    final result = await importLocalMihon(
      catalog,
      _FakeSources(),
      await readMihonBackup(export.bytes),
    );
    expect(result.library, 1);
    expect(result.added, 1);
    expect(result.missingSources, isEmpty);

    final id = _seriesId('/m/a');
    final series = (await catalog.syncSeries()).single;
    expect(series.id, id);
    expect(series.inLibrary, isTrue);
    expect(series.categories, ['Reading']);
    expect(series.source?.sourceId, _localSource);
    expect(series.source?.locator, '/m/a');
    expect((await catalog.seriesMeta(id)).notes, 'Great **art**');

    final marks = await catalog.chapterMarks(id);
    expect(marks[kuchieLocatorId('/c/1')], (
      read: true,
      bookmarked: true,
      pages: null,
    ));
    final history = await catalog.remoteHistory();
    expect(history.single.chapterId, kuchieLocatorId('/c/2'));
    expect(history.single.chapterTitle, 'Chapter 2');
    expect(history.single.progress, 7);
  });

  test('merges: nothing here is removed, unmarked or overwritten', () async {
    final id = _seriesId('/m/a');
    await catalog.setInLibrary(
      seriesId: id,
      title: 'Alpha',
      inLibrary: true,
      source: _source('/m/a'),
    );
    await catalog.setInLibrary(
      seriesId: 'mine',
      title: 'Mine',
      inLibrary: true,
      source: _source('/m/mine'),
    );
    await catalog.createCategory('reading');
    await catalog.setNotes(id, 'Mine');
    await catalog.setChapterMarks(id, [kuchieLocatorId('/c/1')], read: true);

    final result = await importLocalMihon(
      catalog,
      _FakeSources(),
      const MihonBackup(
        manga: [
          MihonManga(
            source: _mihonId,
            url: '/m/a',
            title: 'Alpha from Mihon',
            notes: 'Theirs',
            categories: [1],
            chapters: [
              MihonChapter(url: '/c/1', name: 'One'),
              MihonChapter(url: '/c/2', name: 'Two', bookmark: true),
            ],
          ),
        ],
        categories: [MihonCategory(name: 'Reading', order: 1)],
      ),
    );
    expect(result.added, 0);

    final library = await catalog.syncSeries();
    expect(library.map((s) => s.id), containsAll([id, 'mine']));
    final alpha = library.firstWhere((s) => s.id == id);
    expect(alpha.title, 'Alpha');
    // Matched to the category already here, whatever its case.
    expect(alpha.categories, ['reading']);
    expect(await catalog.categories(), ['reading']);
    expect((await catalog.seriesMeta(id)).notes, 'Mine');
    final marks = await catalog.chapterMarks(id);
    expect(marks[kuchieLocatorId('/c/1')]?.read, isTrue);
    expect(marks[kuchieLocatorId('/c/2')]?.bookmarked, isTrue);
  });

  test('a stopped backup asks no further source and makes no file', () async {
    // Read here, so only the source names their chapters.
    for (final url in ['/m/a', '/m/b', '/m/c']) {
      final id = _seriesId(url);
      await catalog.setInLibrary(
        seriesId: id,
        title: url,
        inLibrary: true,
        source: _source(url),
      );
      await catalog.setChapterMarks(id, [kuchieLocatorId('/c/1')], read: true);
    }
    final sources = _FakeSources();
    var stop = false;
    await expectLater(
      exportLocalMihon(
        catalog,
        sources,
        onProgress: (done, total) => stop = done == 1,
        stopped: () => stop,
      ),
      throwsA(isA<LocalMihonStopped>()),
    );
    expect(sources.fetched, hasLength(1));
  });

  test('a backup right after an import asks no source', () async {
    final sources = _FakeSources();
    await importLocalMihon(
      catalog,
      sources,
      const MihonBackup(
        manga: [
          MihonManga(
            source: _mihonId,
            url: '/m/a',
            title: 'Alpha',
            chapters: [MihonChapter(url: '/c/9', name: 'Nine', read: true)],
          ),
        ],
      ),
    );
    final export = await exportLocalMihon(catalog, sources);
    expect(sources.looked, isEmpty);
    expect(sources.fetched, isEmpty);
    expect(export.chaptersWithoutLink, 0);
    final manga = decodeMihonBackupFile(export.bytes).manga.single;
    expect(manga.chapters.map((c) => (c.url, c.read)), [('/c/9', true)]);
  });

  test('categories keep their order both ways', () async {
    final result = await importLocalMihon(
      catalog,
      _FakeSources(),
      const MihonBackup(
        manga: [
          MihonManga(
            source: _mihonId,
            url: '/m/a',
            title: 'Alpha',
            categories: [1, 2],
          ),
        ],
        categories: [
          MihonCategory(name: 'Zeta', order: 1),
          MihonCategory(name: 'Alpha', order: 2),
        ],
      ),
    );
    expect(result.categories, ['Zeta', 'Alpha']);

    Future<List<(String, int)>> exported(List<String> order) async {
      final export = await exportLocalMihon(
        catalog,
        _FakeSources(),
        categoryOrder: order,
      );
      final backup = decodeMihonBackupFile(export.bytes);
      return [for (final c in backup.categories) (c.name, c.order)];
    }

    // By name until the reader drags them; a name no longer here is skipped.
    expect(await exported(const []), [('Alpha', 1), ('Zeta', 2)]);
    expect(await exported(const ['Gone', 'Zeta']), [('Zeta', 1), ('Alpha', 2)]);
  });

  test('a source this iPhone lacks waits as a placeholder; History-only '
      'manga skip the Library; trackers are counted', () async {
    catalog.journalEnabled = true;
    final result = await importLocalMihon(
      catalog,
      _FakeSources(withSource: false),
      const MihonBackup(
        manga: [
          MihonManga(
            source: _mihonId,
            url: '/m/a',
            title: 'Alpha',
            trackingCount: 2,
            thumbnailUrl: 'https://example.com/a.jpg',
          ),
          MihonManga(
            source: 42,
            url: '/m/b',
            title: 'Beta',
            favorite: false,
            chapters: [MihonChapter(url: '/b/1', name: 'B1')],
            history: [MihonHistory(url: '/b/1', lastRead: 1765400000000)],
          ),
          // Not in the library and never read: nothing to keep.
          MihonManga(source: 42, url: '/m/c', favorite: false),
        ],
        sources: [MihonSource(sourceId: _mihonId, name: 'Demo')],
      ),
    );
    expect(result.library, 1);
    expect(result.historyOnly, 1);
    expect(result.waiting, 2);
    expect(result.missingSources, ['Demo', 'Source 42']);
    expect(result.trackers, 2);

    final library = await catalog.syncSeries();
    final placeholder = library.single;
    final locator = serverOnlyLocator('$_mihonId', '/m/a');
    expect(placeholder.id, keptServerOnlySeriesId(locator));
    expect(isServerOnlySeriesId(placeholder.id), isTrue);
    expect(placeholder.source?.sourceId, serverOnlySourceId);
    expect(parseServerOnlyLocator(placeholder.source!.locator), (
      sourceId: '$_mihonId',
      url: '/m/a',
    ));
    expect(placeholder.source?.sourceName, 'Demo');
    expect(placeholder.source?.cover, Uri.parse('https://example.com/a.jpg'));

    final history = await catalog.remoteHistory();
    expect(history.single.seriesTitle, 'Beta');
    expect(history.single.chapterTitle, 'B1');
    expect(
      history.single.lastReadAt,
      DateTime.fromMillisecondsSinceEpoch(1765400000000),
    );

    // Recorded for sync like any restore.
    final changes = await catalog.withSyncTables(
      (db) => db.customSelect('SELECT kind FROM sync_changes').get(),
    );
    expect(changes, isNotEmpty);
  });

  test('a series waiting for its extension keeps its marks in a later '
      'backup, and after the extension arrives', () async {
    final missing = _FakeSources(withSource: false);
    await importLocalMihon(
      catalog,
      missing,
      const MihonBackup(
        manga: [
          MihonManga(
            source: _mihonId,
            url: '/m/a',
            title: 'Alpha',
            chapters: [
              MihonChapter(
                url: '/c/9',
                name: 'Nine',
                scanlator: 'Team',
                read: true,
                chapterNumber: 9,
              ),
              MihonChapter(url: '/c/8', name: 'Eight', bookmark: true),
              // Neither read nor marked: nothing to keep.
              MihonChapter(url: '/c/7', name: 'Seven'),
            ],
          ),
        ],
      ),
    );

    final again = await exportLocalMihon(catalog, missing);
    expect(again.chaptersWithoutLink, 0);
    final manga = decodeMihonBackupFile(again.bytes).manga.single;
    expect(manga.chapters.map((c) => (c.url, c.read, c.bookmark)), [
      ('/c/9', true, false),
      ('/c/8', false, true),
    ]);
    expect(manga.chapters.first.name, 'Nine');
    expect(manga.chapters.first.scanlator, 'Team');
    expect(manga.chapters.first.chapterNumber, 9);

    // The links move with the series when the extension arrives.
    final placeholder = (await catalog.syncSeries()).single.id;
    await catalog.adoptSyncPlaceholder(
      placeholder,
      seriesId: _seriesId('/m/a'),
      source: _source('/m/a'),
    );
    final adopted = (await catalog.mihonSnapshot()).series.single;
    expect(adopted.id, _seriesId('/m/a'));
    expect(adopted.links.keys, {
      kuchieLocatorId('/c/9'),
      kuchieLocatorId('/c/8'),
    });

    // Erasing the Library takes them too.
    await catalog.erase(library: true, downloads: false);
    expect(
      await catalog.withSyncTables(
        (db) => db.customSelect('SELECT 1 FROM mihon_links').get(),
      ),
      isEmpty,
    );
  });

  test(
    'a backup Suwayomi made imports, without its Default category',
    () async {
      const local = 'eu.kanade.tachiyomi.source.local:0';
      final result = await importLocalMihon(
        catalog,
        _InstalledLocal(local),
        await readMihonBackup(
          File(
            'test/src/features/settings/data/backup/fixtures/'
            'suwayomi_backup.tachibk',
          ).readAsBytesSync(),
        ),
      );
      expect(result.library, 3);
      expect(result.added, 3);
      expect(result.waiting, 1);
      expect(result.missingSources, ['Source 777']);

      expect(await catalog.categories(), ['QA Reading']);
      final id = localSeriesIdFor(
        origin: _origin,
        sourceId: local,
        mangaId: kuchieLocatorId('QA - Lantern Station'),
      );
      final lantern = (await catalog.syncSeries()).firstWhere(
        (series) => series.id == id,
      );
      expect(lantern.categories, ['QA Reading']);
      final marks = await catalog.chapterMarks(id);
      expect(marks[kuchieLocatorId('QA - Lantern Station/Chapter 01')], (
        read: true,
        bookmarked: true,
        pages: null,
      ));
    },
  );
}

class _InstalledLocal implements LocalMihonSources {
  const _InstalledLocal(this.localId);

  final String localId;

  @override
  Future<Map<int, LocalMihonSource>> installed() async => {
    0: (localId: localId, name: 'Local source', origin: _origin),
  };

  @override
  Future<List<LocalMihonChapterRef>?> chapters(
    LocalMihonSeries series, {
    required bool fetch,
  }) async => null;
}
