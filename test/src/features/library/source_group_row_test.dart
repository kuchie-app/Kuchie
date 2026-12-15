// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/source_groups.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/source_group.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';

MangaDto _manga(int id, [String? link]) =>
    MangaDto.fromJson(
      localMangaJson(
        LocalSeries(id: 's$id', title: 'Title $id', chapters: const []),
        id: id,
        categoryIds: const [],
      ),
    ).copyWith(
      meta: [
        if (link != null)
          Fragment$MangaDto$meta(key: sourceGroupMetaKey, value: link),
      ],
    );

var _seriesLoads = 0;

class _CountingManga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async {
    _seriesLoads++;
    return null;
  }
}

/// A History row asks for its series' group: the library answers, and the
/// whole series (in Local mode, its source's details) is never loaded.
void main() {
  test('groups come from the library, without loading each series', () async {
    _seriesLoads = 0;
    String link(int position) =>
        SourceLink(group: 'g', position: position).encode();
    final container = ProviderContainer(
      overrides: [
        libraryMangaListProvider.overrideWith(
          (ref) async => [_manga(1, link(0)), _manga(2, link(1)), _manga(3)],
        ),
        mangaWithIdProvider.overrideWith2((_) => _CountingManga()),
      ],
    );
    addTearDown(container.dispose);
    for (final id in [1, 2, 3, 4]) {
      container.listen(sourceGroupProvider(id), (_, _) {});
    }
    await container.read(libraryMangaListProvider.future);

    expect(container.read(sourceGroupProvider(1))?.mangaIds, [1, 2]);
    expect(container.read(sourceGroupProvider(2))?.mangaIds, [1, 2]);
    // Alone, or not in the library at all.
    expect(container.read(sourceGroupProvider(3)), isNull);
    expect(container.read(sourceGroupProvider(4)), isNull);
    expect(_seriesLoads, 0);
  });
}
