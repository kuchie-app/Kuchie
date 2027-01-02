// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:kuchie_archive/kuchie_archive.dart';
import 'package:path/path.dart' as p;

import 'book_details.dart';
import 'comic_info.dart';
import 'file_kind.dart';
import 'import_support.dart';

// As many as a Mihon chapter may have: long webtoon chapters pass 4000.
const maxImportPages = 20000;
const maxImportPageBytes = 64 * 1024 * 1024;
const maxImportBytes = 4 * 1024 * 1024 * 1024;

/// One chapter to import.
class ImportItem {
  const ImportItem({
    required this.name,
    required this.paths,
    this.group,
    this.cover,
  });

  /// The file's or folder's name without its extension.
  final String name;

  /// What the reader knows it by, extension and all.
  String get filename => paths.length == 1 ? p.basename(paths.single) : name;

  /// One file, or the pictures of a chapter in reading order.
  final List<String> paths;

  /// The folder whose files belong to one title.
  final String? group;

  /// A lone picture beside a folder's volumes.
  final String? cover;
}

/// The files of a comic, written to its staging folder.
typedef StagedPages = ({List<String> names, BookDetails? details});

String importPageName(int index, String extension) =>
    '${index.toString().padLeft(5, '0')}$extension';

/// What to import for the picked [paths]: a file is a chapter of its own, a
/// folder is one title with a chapter for each file or folder of pictures in
/// it. Blocks, so it runs off the UI isolate.
({List<ImportItem> items, List<ImportFailure> failed}) planImport(
  List<String> paths,
) {
  final items = <ImportItem>[];
  final failed = <ImportFailure>[];
  final pictures = <String>[];
  for (final path in paths) {
    if (FileSystemEntity.isDirectorySync(path)) {
      try {
        items.addAll(_planFolder(path));
      } on ImportException catch (error) {
        failed.add((name: p.basename(path), problem: error.problem));
      }
    } else if (isImportImage(p.basename(path))) {
      pictures.add(path);
    } else {
      items.add(
        ImportItem(name: p.basenameWithoutExtension(path), paths: [path]),
      );
    }
  }
  if (pictures.isNotEmpty) {
    // Pictures picked together are the pages of one chapter.
    pictures.sort(
      (a, b) => compareAsciiLowerCaseNatural(p.basename(a), p.basename(b)),
    );
    items.add(
      ImportItem(
        name: p.basenameWithoutExtension(pictures.first),
        paths: pictures,
      ),
    );
  }
  return (items: items, failed: failed);
}

/// Files that are books by their name. In a folder nobody picked them one by
/// one, so a stray note or web page isn't taken for one.
const _bookExtensions = {
  '.cbz',
  '.zip',
  '.cbr',
  '.rar',
  '.cb7',
  '.7z',
  '.cbt',
  '.tar',
  '.pdf',
  '.epub',
  '.mobi',
  '.prc',
  '.azw',
  '.azw3',
  '.fb2',
  '.fbz',
  '.docx',
  '.odt',
  '.rtf',
};

const _textExtensions = {'.txt', '.html', '.htm', '.xhtml', '.md', '.markdown'};

List<ImportItem> _planFolder(String folder) {
  final title = p.basename(p.normalize(folder));
  final books = <String>[];
  final texts = <String>[];
  final pictures = <String, List<String>>{};
  var count = 0;
  for (final entity in Directory(
    folder,
  ).listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = p.relative(entity.path, from: folder);
    if (isHiddenPath(relative)) continue;
    if (++count > maxImportPages * 5) {
      throw const ImportException(ImportProblem.tooLarge);
    }
    final extension = p.extension(relative).toLowerCase();
    if (_bookExtensions.contains(extension)) {
      books.add(relative);
    } else if (_textExtensions.contains(extension)) {
      texts.add(relative);
    } else if (isImportImage(relative)) {
      (pictures[p.dirname(relative)] ??= []).add(relative);
    }
  }
  if (books.isEmpty && pictures.isEmpty) books.addAll(texts);

  // cover.jpg next to the volumes is the title's cover, not a chapter.
  String? cover;
  if (books.length + pictures.length > 1 && pictures['.']?.length == 1) {
    cover = p.join(folder, pictures.remove('.')!.single);
  }
  final chapters = <({String name, List<String> files})>[
    for (final book in books)
      (name: p.withoutExtension(book), files: [p.join(folder, book)]),
    for (final MapEntry(:key, :value) in pictures.entries)
      (
        name: key == '.' ? title : key,
        files: [
          for (final file in value.sorted(compareAsciiLowerCaseNatural))
            p.join(folder, file),
        ],
      ),
  ]..sort((a, b) => compareAsciiLowerCaseNatural(a.name, b.name));
  if (chapters.isEmpty) throw const ImportException(ImportProblem.noPages);
  if (chapters.length == 1) {
    // One folder of pictures inside another is still one chapter.
    return [
      ImportItem(name: title, group: title, paths: chapters.single.files),
    ];
  }
  // A name repeated in each folder says which folder it is in.
  final names = <String, int>{};
  for (final chapter in chapters) {
    names.update(p.basename(chapter.name), (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    for (final chapter in chapters)
      ImportItem(
        name: names[p.basename(chapter.name)] == 1
            ? p.basename(chapter.name)
            : chapter.name.replaceAll('/', ' · '),
        paths: chapter.files,
        group: title,
        cover: cover,
      ),
  ];
}

/// Copies [paths], the pictures of one chapter, into [destination].
StagedPages stagePictures(List<String> paths, String destination) {
  if (paths.length > maxImportPages) {
    throw const ImportException(ImportProblem.tooLarge);
  }
  final names = <String>[];
  var total = 0;
  for (final (index, path) in paths.indexed) {
    final file = File(path);
    final size = file.lengthSync();
    if (size == 0) throw const ImportException(ImportProblem.damaged);
    total += size;
    if (size > maxImportPageBytes || total > maxImportBytes) {
      throw const ImportException(ImportProblem.tooLarge);
    }
    final name = importPageName(index, p.extension(path).toLowerCase());
    _storage(() => file.copySync(p.join(destination, name)));
    names.add(name);
  }
  return (names: names, details: null);
}

/// Writes the pictures of the archive [source] into [destination]. It goes
/// through the archive once, front to back: anything else would unpack a
/// solid RAR or 7z again for every page.
StagedPages stageArchive(String source, String destination) {
  final pages = <({String name, String file})>[];
  BookDetails? details;
  var total = 0;
  var entries = 0;
  try {
    final reader = ArchiveReader.open(source);
    try {
      while (reader.moveNext()) {
        final entry = reader.current;
        if (++entries > maxImportPages * 5) {
          throw const ImportException(ImportProblem.tooLarge);
        }
        final name = entry.name.replaceAll(r'\', '/');
        // No entry chooses where it is written, but an archive that tries
        // to is not one to trust.
        if (name.startsWith('/') || name.split('/').contains('..')) {
          throw const ImportException(ImportProblem.damaged);
        }
        if (!entry.isFile || isHiddenPath(name)) continue;
        if (p.basename(name).toLowerCase() == 'comicinfo.xml' &&
            !entry.locked) {
          final file = File(p.join(destination, 'comicinfo.xml'));
          try {
            reader.writeTo(file.path, maxBytes: 1024 * 1024);
            details ??= parseComicInfo(file.readAsBytesSync());
          } on ArchiveReadException {
            // The pages matter; what they say about themselves doesn't.
          } finally {
            if (file.existsSync()) file.deleteSync();
          }
          continue;
        }
        if (!isImportImage(name)) continue;
        if (entry.locked) throw const ImportException(ImportProblem.locked);
        if (pages.length >= maxImportPages) {
          throw const ImportException(ImportProblem.tooLarge);
        }
        final file = 'entry-${pages.length}';
        final size = reader.writeTo(
          p.join(destination, file),
          maxBytes: maxImportPageBytes,
        );
        if (size == 0) throw const ImportException(ImportProblem.damaged);
        total += size;
        if (total > maxImportBytes) {
          throw const ImportException(ImportProblem.tooLarge);
        }
        pages.add((name: name, file: file));
      }
    } finally {
      reader.close();
    }
  } on ArchiveReadException catch (error) {
    throw ImportException.fromArchive(error);
  }
  if (pages.isEmpty) throw const ImportException(ImportProblem.noPages);
  pages.sort((a, b) => compareAsciiLowerCaseNatural(a.name, b.name));
  final names = <String>[];
  for (final (index, page) in pages.indexed) {
    final name = importPageName(index, p.extension(page.name).toLowerCase());
    File(p.join(destination, page.file)).renameSync(p.join(destination, name));
    names.add(name);
  }
  return (names: names, details: details);
}

/// Copies [source] to [target], or moves it when it is a copy made for this
/// import, so a large file is never on the device twice.
void stageDocument(String source, String target, {required bool move}) {
  final file = File(source);
  if (file.lengthSync() > maxImportBytes) {
    throw const ImportException(ImportProblem.tooLarge);
  }
  if (move) {
    try {
      file.renameSync(target);
      return;
    } on FileSystemException {
      // Another volume; copied below.
    }
  }
  _storage(() => file.copySync(target));
}

/// Turns a full device into its own [ImportException].
void _storage(void Function() write) {
  try {
    write();
  } on FileSystemException catch (error) {
    // ENOSPC on Darwin and Linux alike.
    if (error.osError?.errorCode == 28) {
      throw const ImportException(ImportProblem.storageFull);
    }
    rethrow;
  }
}
