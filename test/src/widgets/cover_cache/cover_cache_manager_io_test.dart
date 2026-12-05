// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:file/file.dart' as file;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/widgets/cover_cache/cover_cache_manager_io.dart';

List<int> _ftyp(String major, List<String> compatible) {
  final size = 16 + 4 * compatible.length;
  return [
    0,
    0,
    0,
    size,
    ...'ftyp'.codeUnits,
    ...major.codeUnits,
    0,
    0,
    0,
    0,
    for (final brand in compatible) ...brand.codeUnits,
  ];
}

class _Files implements FileSystem {
  _Files(this.folder);
  final Directory folder;

  @override
  Future<file.File> createFile(String name) async =>
      const LocalFileSystem().file('${folder.path}/$name');
}

void main() {
  group('a cover the server cannot deliver', () {
    late Directory folder;
    late CacheManager covers;
    var status = 200;

    setUp(() {
      status = 200;
      folder = Directory.systemTemp.createTempSync('covers');
      covers = coverCacheManagerWith(
        Config(
          'covers',
          repo: JsonCacheInfoRepository.withFile(
            File('${folder.path}/covers.json'),
          ),
          fileSystem: _Files(folder),
          fileService: HttpFileService(
            httpClient: MockClient(
              (request) async => http.Response(request.url.path, status),
            ),
          ),
        ),
      );
    });
    tearDown(() async {
      await covers.dispose();
      folder.deleteSync(recursive: true);
    });

    Future<String> load(String path, String key) async {
      final file = await covers
          .getFileStream('http://server$path', key: key)
          .where((response) => response is FileInfo)
          .cast<FileInfo>()
          .last;
      return file.file.readAsString();
    }

    test('shows the last one kept for that series', () async {
      await load('/1-old', '/1#cover-1');
      await load('/1-newer', '/1#cover-2');
      await load('/11', '/11#cover-3');
      status = 400;
      expect(await load('/1-newest', '/1#cover-4'), '/1-newer');

      // It is tried again next time.
      status = 200;
      expect(await load('/1-newest', '/1#cover-4'), '/1-newest');
    });

    test('fails when none was kept', () async {
      await load('/1', '/1#cover-1');
      status = 400;
      await expectLater(load('/2', '/2#cover-1'), throwsA(anything));
      await expectLater(load('/icon', '/icon'), throwsA(anything));
    });
  });

  group('isAvifHeader', () {
    test('accepts AVIF brands and rejects everything else', () {
      // Accept: avif major, avis major, and avif as a compatible brand.
      expect(isAvifHeader(_ftyp('avif', ['mif1', 'miaf'])), isTrue);
      expect(isAvifHeader(_ftyp('avis', ['avif', 'msf1'])), isTrue);
      expect(isAvifHeader(_ftyp('mif1', ['miaf', 'avif'])), isTrue);

      // Reject: HEIC and MP4, a short header, and JPEG.
      expect(isAvifHeader(_ftyp('heic', ['mif1', 'heic'])), isFalse);
      expect(isAvifHeader(_ftyp('isom', ['isom', 'mp41'])), isFalse);
      expect(isAvifHeader(_ftyp('avif', const []).take(11).toList()), isFalse);
      expect(
        isAvifHeader([
          0xff,
          0xd8,
          0xff,
          0xe0,
          0,
          0x10,
          0x4a,
          0x46,
          0x49,
          0x46,
          0,
          1,
        ]),
        isFalse,
      );
    });
  });
}
