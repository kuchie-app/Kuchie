// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_providers.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_download_queue.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A pull on the Library reads it again only when the catalog changed since
/// the Library on screen was read.
void main() {
  late Directory root;
  late LocalCatalog catalog;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('kuchie-pull-test');
    catalog = LocalCatalog(Directory('${root.path}/catalog'));
  });
  tearDown(() async {
    await catalog.close();
    await root.delete(recursive: true);
  });

  test('unchanged: no new read; a write: read again', () async {
    final container = ProviderContainer(
      overrides: [
        localLibraryActiveProvider.overrideWithValue(true),
        localCollectionServicesProvider.overrideWith(
          (ref) async => LocalCollectionServices.custom(
            catalog: catalog,
            sources: LocalSources(root),
            downloads: LocalDownloadQueue(catalog, File('${root.path}/d.json')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(localLibraryIndexProvider, (_, _) {});
    // Nothing read yet: a pull reads.
    expect(await localLibraryChanged(container.read), isTrue);

    await catalog.setInLibrary(
      seriesId: 'lantern',
      title: 'Lantern',
      inLibrary: true,
      source: const LocalSeriesSource(
        sourceId: 'qa',
        mangaId: 'lantern',
        locator: '/lantern',
      ),
    );
    container.invalidate(localLibraryIndexProvider);
    expect(
      (await container.read(localLibraryIndexProvider.future)).mangas,
      hasLength(1),
    );
    expect(await localLibraryChanged(container.read), isFalse);

    await catalog.setChapterMarks('lantern', ['1'], read: true);
    expect(await localLibraryChanged(container.read), isTrue);
  });
}
