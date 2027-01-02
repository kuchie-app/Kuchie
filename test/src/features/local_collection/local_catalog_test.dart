import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/files/file_kind.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory workspace;
  late LocalCatalog catalog;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-catalog-test');
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  Future<File> archive(String name, Map<String, List<int>> entries) async {
    final contents = Archive();
    for (final entry in entries.entries) {
      contents.addFile(ArchiveFile.bytes(entry.key, entry.value));
    }
    return File(
      p.join(workspace.path, '$name.cbz'),
    ).writeAsBytes(ZipEncoder().encode(contents));
  }

  test(
    'a clean catalog imports pages in natural order and persists reading state',
    () async {
      expect(await catalog.list(), isEmpty);
      expect(await catalog.find('a-title-not-in-library'), isNull);
      final file = await archive('Manga', {
        'book/page10.jpg': [10],
        'book/page2.jpg': [2],
        'book/page1.jpg': [1],
        'book/readme.txt': [0],
      });
      final series = await catalog.importArchive(file);
      final chapter = series.chapters.single;
      expect(series.title, 'Manga');
      expect(
        await Future.wait(chapter.pages.map((page) => page.readAsBytes())),
        [
          [1],
          [2],
          [10],
        ],
      );
      await catalog.setProgress(series.id, chapter.id, 1);
      await catalog.setBookmark(series.id, chapter.id, true);
      expect(
        (await catalog.importArchive(file, seriesId: series.id)).chapters,
        hasLength(1),
      );
      await file.delete();
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      final stored = (await catalog.list()).single.chapters.single;
      expect(stored.progress, 1);
      expect(stored.bookmarked, isTrue);
      expect(stored.lastReadAt, isNotNull);
      expect(await stored.pages[1].readAsBytes(), [2]);
    },
  );

  test('3,000 series change categories in one go', () async {
    await catalog.createCategory('Old');
    await catalog.createCategory('New');
    final ids = [for (var n = 0; n < 3000; n++) 'series-$n'];
    for (final id in ids) {
      await catalog.setInLibrary(seriesId: id, title: id, inLibrary: true);
    }
    await catalog.setCategories(ids.first, ['Old']);
    final watch = Stopwatch()..start();
    await catalog.setCategoriesOf({
      for (final id in ids) id: id == ids[1] ? const [] : const ['New'],
    });
    // One by one this took longer than adding them all.
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    final series = {
      for (final row in await catalog.syncSeries()) row.id: row.categories,
    };
    expect(series[ids.first], ['New']);
    expect(series[ids[1]], isEmpty);
    expect(series.values.where((names) => names.contains('New')).length, 2999);
  });

  test('a kept list matches a full read after every kind of write', () async {
    String shape(List<LocalSeries> all) => [
      for (final book in all)
        '${book.id}|${book.title}|${book.inLibrary}|${book.categories}|'
            '${book.source?.cover}|'
            '${[for (final c in book.chapters) '${c.id}:${c.progress}:${c.bookmarked}']}',
    ].join('\n');
    String details(Map<String, LocalLibraryDetails> all) => [
      for (final id in all.keys.toList()..sort())
        '$id|${all[id]!.rating}|${all[id]!.bookmarks}|'
            '${all[id]!.readChapters.toList()..sort()}',
    ].join('\n');
    Future<void> matches() async {
      final fresh = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      try {
        expect(shape(await catalog.list()), shape(await fresh.list()));
        expect(
          details(await catalog.libraryDetails()),
          details(await fresh.libraryDetails()),
        );
      } finally {
        await fresh.close();
      }
    }

    for (final id in ['b', 'a', 'c']) {
      await catalog.setInLibrary(seriesId: id, title: id, inLibrary: true);
    }
    await matches();
    final series = await catalog.importArchive(
      await archive('Imported', {
        'page1.jpg': [1],
        'page2.jpg': [2],
      }),
      seriesId: 'a',
    );
    final chapter = series.chapters.single;
    await matches();
    await catalog.setProgress('a', chapter.id, 1);
    await matches();
    await catalog.setChapterMarks('a', [chapter.id], read: true);
    await catalog.setBookmark('a', chapter.id, true);
    await matches();
    await catalog.setRating('a', 4);
    await catalog.renameSeries('b', 'zz last');
    await matches();
    await catalog.createCategory('Kept');
    await catalog.setCategories('c', ['Kept']);
    await matches();
    await catalog.setSourceDetails('c', cover: null, genres: const []);
    await catalog.setInLibrary(seriesId: 'd', title: 'D', inLibrary: true);
    await matches();
    await catalog.setInLibrary(seriesId: 'c', title: 'c', inLibrary: false);
    await matches();
    await catalog.resetReading('a');
    await matches();
  });

  test('Delete data erases the library and downloads separately', () async {
    final series = await catalog.importArchive(
      await archive('Kept', {
        'page1.jpg': [1],
      }),
    );
    final chapter = series.chapters.single;
    await catalog.setProgress(series.id, chapter.id, 1);
    await catalog.createCategory('Shelf');

    // Library only: the downloaded title stays, out of the library and
    // unread.
    await catalog.erase(library: true, downloads: false);
    expect(await catalog.categories(), isEmpty);
    final kept = (await catalog.list()).single;
    expect(kept.inLibrary, isFalse);
    expect(kept.chapters.single.progress, 0);
    expect(await kept.chapters.single.pages.single.exists(), isTrue);

    // Downloads too: nothing is left, files included.
    final page = kept.chapters.single.pages.single;
    await catalog.erase(library: false, downloads: true);
    expect(await catalog.list(), isEmpty);
    expect(await page.exists(), isFalse);
  });

  test('rejects archive traversal before publishing a series', () async {
    final file = await archive('Untrusted', {
      '../escape.jpg': [1],
    });
    await expectLater(
      catalog.importArchive(file),
      throwsA(isA<ImportException>()),
    );
    expect(await catalog.list(), isEmpty);
    expect(await File(p.join(workspace.path, 'escape.jpg')).exists(), isFalse);
  });

  test('migrates previous catalog with chapters into the library', () async {
    final folder = Directory(p.join(workspace.path, 'catalog'));
    final storage = await Directory(
      p.join(folder.path, 'pages', 'old-storage'),
    ).create(recursive: true);
    final page = await File(p.join(storage.path, '1.jpg')).writeAsBytes([1]);
    final db = sqlite3.open(p.join(folder.path, 'catalog.sqlite'));
    try {
      db.execute('''
        PRAGMA user_version = 2;
        CREATE TABLE series (id TEXT PRIMARY KEY, title TEXT NOT NULL);
        CREATE TABLE chapters (
          series_id TEXT, id TEXT, title TEXT, storage TEXT, page_names TEXT,
          fingerprint TEXT, position INTEGER, ready INTEGER, progress INTEGER,
          bookmarked INTEGER, last_read_at INTEGER
        );
        CREATE TABLE categories (name TEXT PRIMARY KEY);
        CREATE TABLE series_categories (series_id TEXT, name TEXT);
        INSERT INTO series VALUES ('old-id', 'Old title');
        INSERT INTO chapters VALUES ('old-id', 'chapter', 'Chapter 1',
          'old-storage', '["1.jpg"]', NULL, 1, 1, 0, 0, 1);
      ''');
    } finally {
      db.close();
    }
    final stored = (await catalog.list()).single;
    expect(stored.inLibrary, isTrue);
    expect(stored.id, 'old-id');
    expect(stored.chapters.single.pages.single.path, page.path);
    expect(await stored.chapters.single.pages.single.exists(), isTrue);
  });

  test('finishes a migration with columns already present', () async {
    await catalog.setInLibrary(
      seriesId: 'existing',
      title: 'Existing',
      inLibrary: true,
    );
    await catalog.close();
    final path = p.join(workspace.path, 'catalog', 'catalog.sqlite');
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA user_version = 2');
    } finally {
      db.close();
    }
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
    expect((await catalog.find('existing'))?.inLibrary, isTrue);
  });

  test(
    'source favorites survive relaunch and a backup without downloading',
    () async {
      const source = LocalSeriesSource(
        sourceId: 'qa.source',
        mangaId: 'lantern',
        locator: 'https://comics.example/chapters',
      );
      await catalog.setInLibrary(
        seriesId: 'title-id',
        title: 'Lantern',
        inLibrary: true,
        source: source,
      );
      await catalog.createCategory('Favorites');
      await catalog.setCategories('title-id', ['Favorites']);
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      var stored = (await catalog.find('title-id'))!;
      expect(stored.inLibrary, isTrue);
      expect(stored.chapters, isEmpty);
      expect(stored.source?.toJson(), source.toJson());
      final backup = File(p.join(workspace.path, 'library.json'));
      await catalog.exportMetadata(backup);
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'restored')));
      await catalog.restoreMetadata(backup);
      stored = (await catalog.list()).single;
      expect(stored.inLibrary, isTrue);
      expect(stored.chapters, isEmpty);
      expect(stored.categories, ['Favorites']);
      expect(stored.source?.toJson(), source.toJson());
    },
  );

  test(
    'removing a favorite preserves downloaded pages and future downloads',
    () async {
      const source = LocalSeriesSource(
        sourceId: 'qa.source',
        mangaId: 'lantern',
        locator: 'https://comics.example/chapters',
      );
      final client = MockClient(
        (_) async => http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        ),
      );
      addTearDown(client.close);
      Future<LocalSeries> save(String chapterId) => catalog.saveRemoteChapter(
        seriesId: 'title-id',
        title: 'Lantern',
        chapterId: chapterId,
        chapterTitle: chapterId,
        pages: [Uri.parse('https://comics.example/page.png')],
        client: client,
        source: source,
      );
      expect((await save('one')).inLibrary, isTrue);
      await catalog.setInLibrary(
        seriesId: 'title-id',
        title: 'Lantern',
        inLibrary: false,
        source: source,
      );
      final stored = await save('two');
      expect(stored.inLibrary, isFalse);
      expect(stored.source?.toJson(), source.toJson());
      expect(stored.chapters.map((chapter) => chapter.id), ['one', 'two']);
      expect(await stored.chapters.first.pages.single.exists(), isTrue);
    },
  );

  test(
    'keeps categories and the renamed series in the local catalog',
    () async {
      final file = await archive('Original', {
        '1.png': [1],
      });
      final series = await catalog.importArchive(file);
      await catalog.createCategory('Favorites');
      await catalog.createCategory('To read');
      await catalog.setCategories(series.id, [
        'To read',
        'Favorites',
        'To read',
      ]);
      await catalog.renameSeries(series.id, 'Renamed');
      await catalog.deleteCategory('To read');
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      final stored = (await catalog.list()).single;
      expect(stored.title, 'Renamed');
      expect(stored.categories, ['Favorites']);
      expect(await catalog.categories(), ['Favorites']);
      expect(await stored.chapters.single.pages.single.readAsBytes(), [1]);
    },
  );

  test(
    'restores reading metadata after the same archive is imported on a new device',
    () async {
      final archiveFile = await archive('Portable', {
        '1.png': [1],
        '2.png': [2],
      });
      final original = await catalog.importArchive(archiveFile);
      await catalog.createCategory('Portable');
      await catalog.createCategory('Empty category');
      await catalog.setCategories(original.id, ['Portable']);
      await catalog.setProgress(original.id, original.chapters.single.id, 1);
      await catalog.setBookmark(original.id, original.chapters.single.id, true);
      await catalog.importArchive(
        await archive('Absent', {
          '1.png': [3],
        }),
      );
      final backup = File(p.join(workspace.path, 'collection.json'));
      await catalog.exportMetadata(backup);
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'new-catalog')));
      final imported = await catalog.importArchive(archiveFile);
      expect(imported.id, isNot(original.id));
      await catalog.createCategory('Keep');
      await catalog.setCategories(imported.id, ['Keep']);
      final result = await catalog.restoreMetadata(backup);
      expect(result, (restored: 1, skipped: 1));
      final restored = (await catalog.list()).single;
      expect(restored.categories, ['Keep', 'Portable']);
      expect(restored.chapters.single.progress, 1);
      expect(restored.chapters.single.bookmarked, isTrue);
      expect(await catalog.categories(), [
        'Empty category',
        'Keep',
        'Portable',
      ]);
    },
  );

  test(
    'imports image folders and appends a new chapter to the chosen title',
    () async {
      final source = await Directory(p.join(workspace.path, 'Series')).create();
      final nested = await Directory(p.join(source.path, 'pages')).create();
      await File(p.join(nested.path, '1.png')).writeAsBytes([1]);
      final series = await catalog.importFolder(source);
      final file = await archive('Chapter 2', {
        '1.webp': [2],
      });
      final updated = await catalog.importArchive(file, seriesId: series.id);
      expect(updated.title, 'Series');
      expect(updated.chapters.map((chapter) => chapter.title), [
        'Series',
        'Chapter 2',
      ]);
      final removed = updated.chapters.last;
      await catalog.removeChapter(updated.id, removed.id);
      expect((await catalog.list()).single.chapters, hasLength(1));
      expect(await removed.pages.single.exists(), isFalse);
    },
  );

  test('previews remote pages without adding them to the catalog', () async {
    final directory = await Directory(
      p.join(workspace.path, 'preview'),
    ).create();
    final updates = <(int, int)>[];
    final pages = [
      Uri.parse('https://example.test/1'),
      Uri.parse('https://example.test/2'),
    ];
    final client = MockClient((request) async {
      expect(request.followRedirects, isFalse);
      return http.Response.bytes(
        [int.parse(request.url.path.substring(1))],
        200,
        headers: {'content-type': 'image/png'},
      );
    });
    final chapter = await catalog.previewRemoteChapter(
      directory: directory,
      chapterId: 'temp',
      title: 'Preview',
      pages: pages,
      client: client,
      onProgress: (done, total) => updates.add((done, total)),
    );
    expect(chapter.id, 'temp');
    expect(updates, [(1, 2), (2, 2)]);
    expect(await chapter.pages[1].readAsBytes(), [2]);
    expect(await catalog.list(), isEmpty);
    await directory.delete(recursive: true);
    expect(await chapter.pages[0].exists(), isFalse);
  });

  test('a page without a named image type is judged by its bytes', () async {
    const jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1];
    const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
    final html = '<!DOCTYPE html><html>blocked</html>'.codeUnits;
    final bodies = <String, (List<int>, Map<String, String>)>{
      '/octet': (jpeg, {'content-type': 'application/octet-stream'}),
      '/none': (png, const {}),
      '/octet-html': (html, {'content-type': 'application/octet-stream'}),
      '/html': (png, {'content-type': 'text/html'}),
    };
    final client = MockClient((request) async {
      final (body, headers) = bodies[request.url.path]!;
      return http.Response.bytes(body, 200, headers: headers);
    });
    final paths = bodies.keys.toList();
    final pages = LocalPreviewPages(
      directory: Directory(p.join(workspace.path, 'unnamed-preview')),
      chapterId: 'unnamed',
      title: 'Preview',
      urls: [for (final path in paths) Uri.https('image.test', path)],
      headers: List.filled(paths.length, const {}),
      client: client,
      isCancelled: () => false,
    );
    final files = pages.chapter.pages;
    expect(
      await (await pages.prepare(files[0].uri.toString())).readAsBytes(),
      jpeg,
    );
    expect(
      await (await pages.prepare(files[1].uri.toString())).readAsBytes(),
      png,
    );
    for (final index in [2, 3]) {
      await expectLater(
        pages.prepare(files[index].uri.toString()),
        throwsA(isA<http.ClientException>()),
      );
      expect(await files[index].exists(), isFalse);
    }
  });

  test(
    'source reader requests only visible files and retries pages independently',
    () async {
      final requests = <String>[];
      var fail = true;
      var closed = false;
      final client = MockClient((request) async {
        requests.add(request.url.path);
        expect(request.followRedirects, isFalse);
        expect(request.headers['referer'], 'https://source.test/');
        if (fail && request.url.path == '/2') return http.Response('', 503);
        return http.Response.bytes(
          [1],
          200,
          headers: {'content-type': 'image/png'},
        );
      });
      final pages = LocalPreviewPages(
        directory: Directory(p.join(workspace.path, 'lazy-preview')),
        chapterId: 'source-chapter',
        title: 'Preview',
        urls: List.generate(
          40,
          (index) => Uri.https('image.test', '/${index + 1}'),
        ),
        headers: List.filled(40, {'referer': 'https://source.test/'}),
        client: client,
        isCancelled: () => closed,
      );
      final files = pages.chapter.pages;
      expect(files, hasLength(40));
      expect(requests, isEmpty);
      final visible = files.first.uri.toString();
      final first = pages.prepare(visible);
      expect(pages.prepare(visible), same(first));
      expect(await (await first).readAsBytes(), [1]);
      final second = files[1].uri.toString();
      await expectLater(
        pages.prepare(second),
        throwsA(isA<http.ClientException>()),
      );
      expect(await files[1].exists(), isFalse);
      fail = false;
      expect(await (await pages.prepare(second)).readAsBytes(), [1]);
      expect(await files.last.exists(), isFalse);
      closed = true;
      await expectLater(
        pages.prepare(files.last.uri.toString()),
        throwsA(isA<LocalTransferCancelled>()),
      );
      expect(requests, ['/1', '/2', '/2']);
      expect(await catalog.list(), isEmpty);
    },
  );

  test(
    'interrupted remote chapter resumes at the next fully saved page',
    () async {
      final pages = [
        Uri.parse('https://example.test/1'),
        Uri.parse('https://example.test/2'),
      ];
      var fail = true;
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path == '/2' && fail) {
          return http.Response('retry', 503);
        }
        return http.Response.bytes(
          [int.parse(request.url.path.substring(1))],
          200,
          headers: {'content-type': 'image/png'},
        );
      });
      Future<LocalSeries> save() => catalog.saveRemoteChapter(
        seriesId: 'source:series',
        title: 'Series',
        chapterId: 'source:one',
        chapterTitle: 'Chapter 1',
        pages: pages,
        client: client,
      );
      await expectLater(save(), throwsA(isA<http.ClientException>()));
      expect(await catalog.list(), isEmpty);
      fail = false;
      final saved = await save();
      expect(requests, ['/1', '/2', '/2']);
      expect(await saved.chapters.single.pages.last.readAsBytes(), [2]);
    },
  );
  test(
    'records chapters read online as history without adding them to the catalog',
    () async {
      const source = LocalSeriesSource(
        sourceId: 'shinigami',
        mangaId: 'crazy-demon',
        locator: '/series/crazy-demon',
        cover: null,
      );
      final series = LocalSeries(
        id: 'shinigami:crazy-demon',
        title: 'Crazy Demon',
        chapters: const [],
        inLibrary: false,
        source: source,
      );
      await catalog.recordRemoteRead(
        series: series,
        chapterId: 'c165',
        chapterTitle: 'Chapter 165',
        progress: 2,
      );
      await catalog.recordRemoteRead(
        series: series,
        chapterId: 'c166',
        chapterTitle: 'Chapter 166',
        progress: 0,
      );
      // Reading 165 again moves it to the top and keeps the latest page.
      await catalog.recordRemoteRead(
        series: series,
        chapterId: 'c165',
        chapterTitle: 'Chapter 165',
        progress: 5,
      );
      expect(await catalog.list(), isEmpty);
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      final history = await catalog.remoteHistory();
      expect([for (final read in history) read.chapterId], ['c165', 'c166']);
      final latest = history.first;
      expect(latest.seriesId, 'shinigami:crazy-demon');
      expect(latest.seriesTitle, 'Crazy Demon');
      expect(latest.chapterTitle, 'Chapter 165');
      expect(latest.progress, 5);
      expect(latest.source?.locator, '/series/crazy-demon');
      expect(await catalog.remoteProgress('shinigami:crazy-demon', 'c165'), 5);
      expect(await catalog.remoteProgress('shinigami:crazy-demon', 'x'), 0);
    },
  );

  test('adds online history to a catalog from before it existed', () async {
    await catalog.setInLibrary(
      seriesId: 'existing',
      title: 'Existing',
      inLibrary: true,
    );
    await catalog.close();
    final path = p.join(workspace.path, 'catalog', 'catalog.sqlite');
    final db = sqlite3.open(path);
    try {
      db.execute(
        'DROP TABLE IF EXISTS remote_history; PRAGMA user_version = 3',
      );
    } finally {
      db.close();
    }
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
    await catalog.recordRemoteRead(
      series: LocalSeries(id: 's', title: 'S', chapters: const []),
      chapterId: 'c',
      chapterTitle: 'C',
      progress: 1,
    );
    expect((await catalog.remoteHistory()).single.progress, 1);
    expect((await catalog.find('existing'))?.inLibrary, isTrue);
  });

  test(
    'keeps the page count of online reads, also in older catalogs',
    () async {
      final series = LocalSeries(id: 's', title: 'S', chapters: const []);
      Future<void> read(int page, [int? count]) => catalog.recordRemoteRead(
        series: series,
        chapterId: 'c',
        chapterTitle: 'C',
        progress: page,
        pageCount: count,
      );
      await read(3);
      await catalog.close();
      final db = sqlite3.open(
        p.join(workspace.path, 'catalog', 'catalog.sqlite'),
      );
      try {
        db.execute(
          'ALTER TABLE remote_history DROP COLUMN page_count; '
          'PRAGMA user_version = 7',
        );
      } finally {
        db.close();
      }
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      var kept = (await catalog.remoteReads('s'))['c'];
      expect((kept?.progress, kept?.pageCount), (3, null));
      await read(4, 47);
      await read(5);
      kept = (await catalog.remoteReads('s'))['c'];
      expect((kept?.progress, kept?.pageCount), (5, 47));
      expect(await catalog.remoteReads('other'), isEmpty);
    },
  );

  test(
    'keeps rating and notes for any series, including unsaved ones',
    () async {
      expect((await catalog.seriesMeta('s')).rating, 0);
      expect((await catalog.seriesMeta('s')).notes, '');
      await catalog.setRating('s', 4);
      await catalog.setNotes('s', 'Reread arc 2');
      await catalog.setRating('s', 9);
      expect(await catalog.list(), isEmpty);
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
      final meta = await catalog.seriesMeta('s');
      expect(meta.rating, 5);
      expect(meta.notes, 'Reread arc 2');
      await catalog.setRating('s', 0);
      expect((await catalog.seriesMeta('s')).rating, 0);
      await catalog.setTags('s', [' Isekai ', 'isekai', '', 'Favorite']);
      final tagged = await catalog.seriesMeta('s');
      expect(tagged.tags, ['Isekai', 'Favorite']);
      expect(tagged.notes, 'Reread arc 2');
    },
  );
  test(
    'marks chapters read and bookmarked whether or not they are saved',
    () async {
      final file = await archive('Saved', {
        '1.jpg': [1],
      });
      final saved = await catalog.importArchive(file);
      final savedId = saved.chapters.single.id;
      expect(await catalog.chapterMarks(saved.id), isEmpty);

      await catalog.setChapterMarks(saved.id, [
        savedId,
        'online-2',
      ], read: true);
      await catalog.setChapterMarks(saved.id, ['online-2'], bookmarked: true);
      await catalog.setChapterMarks(saved.id, [savedId], bookmarked: true);
      await catalog.close();
      catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));

      final marks = await catalog.chapterMarks(saved.id);
      expect(marks['online-2'], (read: true, bookmarked: true, pages: null));
      expect(marks[savedId], (read: true, bookmarked: true, pages: null));
      // A saved chapter's own bookmark stays in sync for backups.
      expect(
        (await catalog.find(saved.id))!.chapters.single.bookmarked,
        isTrue,
      );

      await catalog.setChapterMarks(saved.id, ['online-2'], read: false);
      expect((await catalog.chapterMarks(saved.id))['online-2'], (
        read: false,
        bookmarked: true,
        pages: null,
      ));
    },
  );

  test('marks of many chapters at once are those of each series', () async {
    final saved = await catalog.importArchive(
      await archive('Saved', {
        '1.jpg': [1],
      }),
    );
    final savedId = saved.chapters.single.id;
    await catalog.setChapterMarks(saved.id, [savedId], bookmarked: true);
    // More than fit in one question, and the same chapter names everywhere.
    final chapters = [for (var i = 0; i < 900; i++) 'chapter-$i'];
    for (final series in ['one', 'two']) {
      await catalog.setChapterMarks(series, [
        for (var i = series.length; i < chapters.length; i += 3) chapters[i],
      ], read: true);
    }
    await catalog.setChapterMarks('two', chapters.take(5), bookmarked: true);

    final asked = [
      (saved.id, savedId),
      for (final series in ['one', 'two', 'never seen'])
        for (final chapter in chapters) (series, chapter),
    ];
    final marks = await catalog.marksOf(asked);
    final each = {
      for (final series in {for (final (series, _) in asked) series})
        for (final MapEntry(:key, :value) in (await catalog.chapterMarks(
          series,
        )).entries)
          (series, key): value,
    };
    expect(marks, each);
    expect(marks[(saved.id, savedId)], (
      read: false,
      bookmarked: true,
      pages: null,
    ));
    expect(await catalog.marksOf([('one', chapters[3])]), {
      ('one', chapters[3]): (read: true, bookmarked: false, pages: null),
    });
    expect(await catalog.marksOf(const []), isEmpty);
  });
  test('a custom cover replaces the first page and can be cleared', () async {
    final file = await archive('Covered', {
      '1.jpg': [1],
    });
    final series = await catalog.importArchive(file);
    expect((await catalog.find(series.id))!.customCover, isNull);

    final picked = await File(
      p.join(workspace.path, 'pick.png'),
    ).writeAsBytes([9, 9, 9]);
    await catalog.setCover(series.id, picked);
    await picked.delete();
    final covered = (await catalog.find(series.id))!.customCover!;
    expect(await covered.readAsBytes(), [9, 9, 9]);
    expect((await catalog.seriesMeta(series.id)).cover?.path, covered.path);

    await catalog.setCover(series.id, null);
    expect((await catalog.find(series.id))!.customCover, isNull);
    expect(await covered.exists(), isFalse);
  });
}
