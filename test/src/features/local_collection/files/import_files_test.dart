import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:kuchie/src/features/local_collection/data/files/file_kind.dart';
import 'package:kuchie/src/features/local_collection/data/files/import_support.dart';
import 'package:kuchie/src/features/local_collection/data/files/local_document.dart';
import 'package:kuchie/src/features/local_collection/data/files/zip_book.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_updates_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:path/path.dart' as p;

import 'sample_files.dart';

class _RefusingSupport extends FakeSupport {
  @override
  Future<void> rememberPassword(String chapterId, String password) =>
      throw PlatformException(code: 'refused');
}

void main() {
  late Directory workspace;
  late LocalCatalog catalog;
  late FakeSupport support;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-import-test');
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
    support = FakeSupport();
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  String at(String name) => p.join(workspace.path, name);
  File write(String name, List<int> bytes) =>
      File(at(name))..writeAsBytesSync(bytes);

  Future<ImportProblem?> problemOf(File file) async {
    final result = await catalog.importFiles([file.path], support: support);
    expect(result.imported.length + result.failed.length, 1);
    return result.failed.firstOrNull?.problem;
  }

  Future<LocalSeries> import(File file) async {
    final result = await catalog.importFiles([file.path], support: support);
    expect(result.failed, isEmpty);
    return (await catalog.find(result.imported.single.seriesId))!;
  }

  Future<String> textOf(LocalSeries series) async {
    final document = series.chapters.single.document!;
    expect(document.kind, DocumentKind.epub);
    final book = ZipBook.openSync(document.file.path);
    return [
      for (final name in book.names.where((n) => n.endsWith('.html')))
        book.readText(name),
    ].join('\n');
  }

  group('comics', () {
    final pages = {
      'b/10.png': picture(10),
      'b/2.png': picture(2),
      'b/1.png': picture(1),
      '__MACOSX/b/._1.png': [0],
      'b/notes.txt': utf8.encode('x'),
    };
    final sorted = [picture(1), picture(2), picture(10)];

    Future<void> reads(File file) async {
      final chapter = (await import(file)).chapters.single;
      expect(
        await Future.wait(chapter.pages.map((page) => page.readAsBytes())),
        sorted,
      );
      expect(chapter.cover!.path, chapter.pages.first.path);
    }

    test('CBZ', () async => reads(zip(at('a.cbz'), pages)));
    test('CBT', () async => reads(tar(at('a.cbt'), pages)));
    test('CB7', () async => reads(sevenZip(at('a.cb7'), pages)));
    test('CBR', () async => reads(write('a.cbr', rar(pages))));
    test(
      'an archive with the wrong extension',
      () async => reads(write('a.cbz', rar(pages))),
    );

    test('a web page saved in place of the file is no book', () async {
      final page = utf8.encode('<!doctype html><p>Not found</p>');
      for (final name in ['a.cbz', 'b.cbr', 'c.epub', 'd.pdf', 'e.azw3']) {
        expect(
          await problemOf(write(name, page)),
          ImportProblem.damaged,
          reason: name,
        );
      }
      expect(await catalog.list(), isEmpty);
    });

    test('damaged, empty and locked archives say so', () async {
      final whole = zip(at('a.cbz'), pages).readAsBytesSync();
      expect(
        await problemOf(write('cut.cbz', whole.sublist(0, 90))),
        ImportProblem.damaged,
      );
      final archive = rar(pages);
      expect(
        await problemOf(write('cut.cbr', archive.sublist(0, 200))),
        ImportProblem.damaged,
      );
      expect(
        await problemOf(write('empty.cbz', const [])),
        ImportProblem.damaged,
      );
      expect(
        await problemOf(write('locked.cbr', rar(pages, encrypted: true))),
        ImportProblem.locked,
      );
      expect(
        await problemOf(
          zip(at('none.cbz'), {
            'a.nfo': [1],
          }),
        ),
        ImportProblem.noPages,
      );
      expect(await catalog.list(), isEmpty);
    });

    test('a folder of volumes is one title', () async {
      final folder = Directory(at('Saga'))..createSync();
      for (final (name, shade) in const [('v10', 10), ('v2', 2)]) {
        zip(p.join(folder.path, '$name.cbz'), {'1.png': picture(shade)});
      }
      Directory(p.join(folder.path, 'v3')).createSync();
      File(p.join(folder.path, 'v3', '1.png')).writeAsBytesSync(picture(3));
      File(p.join(folder.path, 'cover.png')).writeAsBytesSync(picture(99));
      File(p.join(folder.path, 'read me.txt')).writeAsStringSync('hi');
      final result = await catalog.importFiles([folder.path]);
      expect(result.failed, isEmpty);
      final series = (await catalog.list()).single;
      expect(series.title, 'Saga');
      expect(series.chapters.map((c) => c.title), ['v2', 'v3', 'v10']);
      expect(await series.customCover!.readAsBytes(), picture(99));

      // Picked again with one more volume: only that one is new.
      zip(p.join(folder.path, 'v11.cbz'), {'1.png': picture(11)});
      await catalog.importFiles([folder.path]);
      expect((await catalog.list()).single.chapters, hasLength(4));
    });

    test('ComicInfo groups volumes and sets the direction', () async {
      List<int> info(String extra) => utf8.encode(
        '\ufeff<?xml version="1.0"?><ComicInfo><Series>Hero</Series>'
        '<Writer>W</Writer><Summary>S</Summary>$extra</ComicInfo>',
      );
      final two = zip(at('Hero 2.cbz'), {
        '1.png': picture(2),
        'ComicInfo.xml': info(''),
      });
      final one = zip(at('Hero 1.cbz'), {
        '1.png': picture(1),
        'ComicInfo.xml': info('<Manga>YesAndRightToLeft</Manga>'),
      });
      final result = await catalog.importFiles([two.path, one.path]);
      final series = (await catalog.list()).single;
      expect(series.title, 'Hero');
      expect(series.chapters.map((c) => c.title), ['Hero 1', 'Hero 2']);
      expect(result.failed, isEmpty);
      final meta = await catalog.seriesMeta(series.id);
      expect(meta.edits, {
        'kuchie_author': 'W',
        'kuchie_description': 'S',
        'kuchie_rightToLeft': 'true',
      });
      expect(canBeServerId(localLibraryId(series.id)), isFalse);
    });

    test('pictures the device lacks are converted or refused', () async {
      support = FakeSupport(unshown: {'.tif', '.heic'});
      final tiff = zip(at('t.cbz'), {
        '1.tif': image.encodeTiff(image.Image(width: 2, height: 2)),
      });
      final page = (await import(tiff)).chapters.single.pages.single;
      expect(p.extension(page.path), '.jpg');
      expect(looksLikeImage(await page.readAsBytes()), isTrue);
      expect(
        await problemOf(
          zip(at('h.cbz'), {
            '1.heic': [1, 2],
          }),
        ),
        ImportProblem.device,
      );
    });

    test('pictures picked together are one chapter', () async {
      final result = await catalog.importFiles([
        write('b2.png', picture(2)).path,
        write('b1.png', picture(1)).path,
      ]);
      expect(result.imported, hasLength(1));
      final series = (await catalog.list()).single;
      expect(series.title, 'b1');
      expect(series.chapters.single.pages, hasLength(2));
    });
  });

  group('PDF', () {
    List<int> pdf(String more) => latin1.encode('%PDF-1.7 /Count 3 $more');

    test('keeps the file and names its pages', () async {
      final series = await import(write('Doc.pdf', pdf('')));
      final chapter = series.chapters.single;
      expect(series.title, 'Doc');
      expect(chapter.document!.kind, DocumentKind.pdf);
      expect(await chapter.document!.file.exists(), isTrue);
      expect(chapter.pages, hasLength(3));
      expect(chapter.isBook, isFalse);
      expect(await chapter.cover!.exists(), isTrue);
      expect(support.drawn, [0]);
      await catalog.setProgress(series.id, chapter.id, 9);
      expect((await catalog.list()).single.chapters.single.progress, 2);
    });

    test('asks for its password until it opens', () async {
      final file = write('Locked.pdf', pdf('/Encrypt'));
      final asked = <bool>[];
      final answers = ['no', 'open'];
      final result = await catalog.importFiles(
        [file.path],
        support: support,
        askPassword: (name, wrong) async {
          expect(name, 'Locked');
          asked.add(wrong);
          return answers.removeAt(0);
        },
      );
      expect(asked, [false, true]);
      expect(support.passwords, {result.imported.single.chapterId: 'open'});

      final refused = await catalog.importFiles(
        [write('Other.pdf', pdf('/Encrypt 2')).path],
        support: support,
        askPassword: (_, _) async => null,
      );
      expect(refused.failed.single, (
        name: 'Other.pdf',
        problem: ImportProblem.password,
      ));
      expect(
        await problemOf(write('b.pdf', pdf('broken'))),
        ImportProblem.damaged,
      );
    });

    test('imported again brings its password back, deleted drops it', () async {
      Future<ImportResult> locked() => catalog.importFiles(
        [write('Locked.pdf', pdf('/Encrypt')).path],
        support: support,
        askPassword: (_, _) async => 'open',
      );
      final first = (await locked()).imported.single;
      support.passwords.clear();
      expect((await locked()).imported.single, first);
      expect(support.passwords, {first.chapterId: 'open'});

      final forgotten = <String>[];
      catalog.onPdfRemoved = (id) async => forgotten.add(id);
      final book = await import(epub(at('x.epub')));
      await catalog.removeChapter(book.id, book.chapters.single.id);
      expect(forgotten, isEmpty);
      await catalog.removeChapter(first.seriesId, first.chapterId);
      expect(forgotten, [first.chapterId]);
    });

    test('one the device refuses leaves the others alone', () async {
      final result = await catalog.importFiles(
        [write('Locked.pdf', pdf('/Encrypt')).path, epub(at('x.epub')).path],
        support: _RefusingSupport(),
        askPassword: (_, _) async => 'open',
      );
      expect(result.failed.single, (
        name: 'Locked.pdf',
        problem: ImportProblem.failed,
      ));
      expect(result.imported, hasLength(1));
    });
  });

  group('books', () {
    test('EPUB', () async {
      final series = await import(epub(at('x.epub')));
      final chapter = series.chapters.single;
      expect(series.title, 'A Book');
      expect(chapter.isBook, isTrue);
      expect(chapter.length, 101);
      expect(await chapter.cover!.readAsBytes(), picture(9));
      expect((await catalog.seriesMeta(series.id)).edits, {
        'kuchie_author': 'Ann Author',
        'kuchie_description': 'About & more',
      });

      await catalog.setProgress(series.id, chapter.id, 140, place: 'here');
      expect(await catalog.bookPlace(series.id, chapter.id), 'here');
      expect((await catalog.list()).single.chapters.single.progress, 100);

      final mark = (
        place: 'p',
        label: 'Words',
        percent: 40,
        createdAt: DateTime.fromMillisecondsSinceEpoch(5000),
      );
      await catalog.addBookBookmark(series.id, chapter.id, mark);
      expect(await catalog.bookBookmarks(series.id, chapter.id), [mark]);

      // A backup finds the book again on another device.
      final backup = File(at('backup.json'));
      await catalog.exportMetadata(backup);
      await catalog.close();
      catalog = LocalCatalog(Directory(at('other')));
      final again = await import(epub(at('y.epub')));
      final id = again.chapters.single.id;
      expect(id, isNot(chapter.id));
      await catalog.restoreMetadata(backup);
      expect(await catalog.bookPlace(again.id, id), 'here');
      expect(await catalog.bookBookmarks(again.id, id), [mark]);
      await catalog.removeBookBookmark(again.id, id, 'p');
      expect(await catalog.bookBookmarks(again.id, id), isEmpty);

      final folder = (await catalog.list()).single.chapters.single.folder!;
      await catalog.removeChapter(again.id, id);
      expect(await folder.exists(), isFalse);
      expect(await catalog.list(), isEmpty);
    });

    test('locked books are refused', () async {
      expect(
        await problemOf(
          epub(
            at('r.epub'),
            extra: {
              'META-INF/rights.xml': [1],
            },
          ),
        ),
        ImportProblem.drm,
      );
      List<int> encryption(String algorithm) => utf8.encode(
        '<encryption><EncryptedData>'
        '<EncryptionMethod Algorithm="$algorithm"/></EncryptedData>'
        '</encryption>',
      );
      expect(
        await problemOf(
          epub(
            at('e.epub'),
            extra: {
              'META-INF/encryption.xml': encryption(
                'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
              ),
            },
          ),
        ),
        ImportProblem.drm,
      );
      // Scrambled fonts are no lock.
      expect(
        await problemOf(
          epub(
            at('f.epub'),
            extra: {
              'META-INF/encryption.xml': encryption(
                'http://www.idpf.org/2008/embedding',
              ),
            },
          ),
        ),
        isNull,
      );
      expect(
        await problemOf(write('d.azw', mobi(encryption: 2))),
        ImportProblem.drm,
      );
      expect(
        await problemOf(
          write('a.acsm', utf8.encode('<?xml?><fulfillmentToken/>')),
        ),
        ImportProblem.drm,
      );
    });

    test('MOBI', () async {
      final series = await import(write('m.azw3', mobi()));
      expect(series.title, 'Mobi Book');
      expect(series.chapters.single.document!.kind, DocumentKind.mobi);
      expect(await series.chapters.single.cover!.readAsBytes(), picture(3));
      final cut = mobi().sublist(0, 120);
      expect(await problemOf(write('c.mobi', cut)), ImportProblem.damaged);
    });

    test('FB2 in its old encoding, alone and zipped', () async {
      final bytes = await Process.run('iconv', [
        '-f',
        'utf-8',
        '-t',
        'windows-1251',
        write('u', utf8.encode(fb2())).path,
      ], stdoutEncoding: null);
      final encoded = bytes.stdout as List<int>;
      final series = await import(write('b.fb2', encoded));
      expect(series.title, 'Книга');
      expect((await catalog.seriesMeta(series.id)).edits, {
        'kuchie_author': 'Лев Толстой',
        'kuchie_description': 'О книге',
      });
      expect(await series.chapters.single.cover!.readAsBytes(), picture(6));
      final text = await textOf(series);
      expect(text, contains('Глава<br>1</h1>'));
      expect(text, contains('Текст <em>курсив</em><a href="part1.html#n1"'));
      expect(text, contains('<img src="pictures/picture1.png"'));
      expect(text, contains('id="n1"'));
      final zipped = zip(at('b.fb2.zip'), {'b.fb2': encoded});
      expect((await import(zipped)).title, 'Книга');
    });

    test('Word', () async {
      final series = await import(docx(at('w.docx')));
      expect(series.title, 'Doc Title');
      final text = await textOf(series);
      expect(text, contains('<h1 id="kuchie-h1">One</h1>'));
      expect(text, contains('<strong>Bold &lt;b&gt;</strong>'));
      expect(text, contains('href="part1.html#kuchie-footnote-2"'));
      expect(text, contains('1. The note'));
      expect(text, contains('<ol><li>first<ul><li>inner</li></ul></li></ol>'));
      expect(text, contains('<td><p>cell</p></td>'));
      expect(text, contains('<img src="pictures/picture1.png"'));
    });

    test('OpenDocument', () async {
      final text = await textOf(await import(odt(at('o.odt'))));
      expect(text, contains('Start</h1>'));
      expect(text, contains('<p>Plain <strong>strong</strong></p>'));
      expect(text, contains('<ul><li><p>item</p></li></ul>'));
      expect(text, contains('<td><p>cell</p></td>'));
      expect(text, contains('<img src="pictures/picture1.png"'));
    });

    test('RTF', () async {
      final series = await import(write('r.rtf', latin1.encode(rtf)));
      expect(series.title, 'The RTF');
      final text = await textOf(series);
      expect(text, contains('Top</h1>'));
      expect(text, contains('<strong>При</strong> 日{ok}'));
      expect(text, contains('1. below'));
      expect(text, contains('<tr><td>a</td><td>b</td></tr>'));
      expect(text, contains('<p>end</p>'));
    });

    test('Markdown and HTML', () async {
      final markdown = await import(
        write('m.md', utf8.encode('# Name\n\nA *b*\n\n- c\n\n|x|\n|-|\n|y|')),
      );
      expect(markdown.title, 'Name');
      expect(await textOf(markdown), contains('<p>A <em>b</em></p>'));
      expect(await textOf(markdown), contains('<td>y</td>'));
      final page = await import(
        write(
          'p.html',
          utf8.encode(
            '<!doctype html><html lang="id"><title>T &amp; U</title>'
            '<script>evil()</script><body onload="x"><h2>Bab</h2><p>Isi</p>'
            '<iframe src="http://x"></iframe></body></html>',
          ),
        ),
      );
      expect(page.title, 'T & U');
      final text = await textOf(page);
      expect(text, contains('<h2 id="kuchie-h1">Bab</h2>'));
      expect(text, isNot(contains('evil')));
      expect(text, isNot(contains('iframe')));
    });

    test('plain text in the encodings of its time', () async {
      const samples = {
        'shift_jis': '吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。',
        'euc-jp': '吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。',
        'gb18030': '他们说这个地方以前是一个很大的城市，现在已经没有人了。我们来看看吧。',
        'big5': '他們說這個地方以前是一個很大的城市，現在已經沒有人了。我們來看看吧。',
        'euc-kr': '옛날 어느 마을에 가난한 나무꾼이 살고 있었습니다. 그는 매일 산에 갔습니다.',
        'windows-1251':
            'Все счастливые семьи похожи друг на друга, каждая несчастлива.',
        'koi8-r':
            'Все счастливые семьи похожи друг на друга, каждая несчастлива.',
        'windows-1252':
            'Il était une fois une très jolie forêt où vivait un garçon.',
      };
      for (final MapEntry(key: charset, value: sample) in samples.entries) {
        final encoded = await Process.run('iconv', [
          '-f',
          'utf-8',
          '-t',
          charset,
          write('u', utf8.encode(sample)).path,
        ], stdoutEncoding: null);
        final series = await import(
          write('$charset.txt', encoded.stdout as List<int>),
        );
        expect(await textOf(series), contains(sample), reason: charset);
      }
      final wide = Uint8List.fromList([
        0xff,
        0xfe,
        for (final unit in 'Halo 日'.codeUnits) ...[unit & 0xff, unit >> 8],
      ]);
      expect(
        await textOf(await import(write('16.txt', wide))),
        contains('Halo 日'),
      );
    });

    test('chapters of a text file are its contents', () async {
      final text = [
        for (var i = 1; i < 4; i++) ...['Bab $i', '', 'Isi bab $i. ' * 300],
      ].join('\n');
      final series = await import(write('novel.txt', utf8.encode(text)));
      expect(series.title, 'novel');
      final book = ZipBook.openSync(series.chapters.single.document!.file.path);
      expect(book.readText('book/contents.xhtml'), contains('Bab 3</a>'));
      expect(book.contains('book/part3.html'), isTrue);
    });
  });

  test('the first page is the cover on its own page too', () async {
    final series = await import(zip(at('a.cbz'), {'1.png': picture(1)}));
    expect(
      localSeriesCoverUrl(series, catalog.keptCover),
      series.chapters.single.pages.first.uri.toString(),
    );
    // A book without a cover has none to show.
    final book = await import(write('b.txt', utf8.encode('Dear you')));
    expect(localSeriesCoverUrl(book, catalog.keptCover), isNull);
  });

  test('a file taken out of the library comes back when imported', () async {
    final file = zip(at('a.cbz'), {'1.png': picture(1)});
    final series = await import(file);
    await catalog.setInLibrary(
      seriesId: series.id,
      title: series.title,
      inLibrary: false,
    );
    final again = await import(file);
    expect(again.id, series.id);
    expect(again.inLibrary, isTrue);
    expect(again.chapters, hasLength(1));
  });

  test('no site is asked about documents, only about comics', () async {
    Future<bool> isDocument(File file) async => MangaDto.fromJson(
      localMangaJson(await import(file), id: 1, categoryIds: const []),
    ).isDocument;

    expect(await isDocument(zip(at('a.cbz'), {'1.png': picture(1)})), isFalse);
    expect(
      await isDocument(write('b.pdf', latin1.encode('%PDF-1.7 /Count 1 '))),
      isTrue,
    );
    expect(await isDocument(write('c.txt', utf8.encode('Dear you'))), isTrue);
  });

  test('formats Kuchie does not read say so', () async {
    for (final file in [
      write('old.doc', const [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]),
      write('a.djvu', latin1.encode('AT&TFORM....DJVM')),
      write('a.cba', [...List.filled(7, 1), ...latin1.encode('**ACE**')]),
      write('a.bin', const [0, 1, 2, 3, 0, 0]),
      zip(at('s.pptx'), {
        '[Content_Types].xml': [1],
        'ppt/p.xml': [1],
      }),
    ]) {
      expect(
        await problemOf(file),
        ImportProblem.unsupported,
        reason: file.path,
      );
    }
    expect(
      await problemOf(File(at('x.txt'))..writeAsStringSync(' \n')),
      ImportProblem.noPages,
    );
  });

  test('one bad file leaves the others, and copies are moved', () async {
    final good = epub(at('good.epub'));
    final result = await catalog.importFiles([
      write('bad.cbz', const [0x50, 0x4b, 3, 4, 0]).path,
      good.path,
    ], ownsFiles: true);
    expect(result.imported, hasLength(1));
    expect(result.failed.single.name, 'bad.cbz');
    expect(good.existsSync(), isFalse);
  });

  test('a catalog from before books opens with its chapters', () async {
    final series = await import(zip(at('a.cbz'), {'1.png': picture(1)}));
    await catalog.close();
    final process = await Process.run('sqlite3', [
      p.join(workspace.path, 'catalog', 'catalog.sqlite'),
      'ALTER TABLE chapters DROP COLUMN document;'
          'ALTER TABLE chapters DROP COLUMN place;'
          'DROP TABLE book_bookmarks; PRAGMA user_version = 11;',
    ]);
    expect(process.exitCode, 0, reason: '${process.stderr}');
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')));
    expect((await catalog.list()).single.id, series.id);
    expect((await import(epub(at('n.epub')))).title, 'A Book');
  });
}
