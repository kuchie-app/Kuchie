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
import 'package:kuchie/src/features/manga_book/presentation/upcoming/controller/upcoming_controller.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

MangaDto _manga(int id, {int? position}) =>
    MangaDto.fromJson(
      localMangaJson(
        LocalSeries(id: 's$id', title: 'Title $id', chapters: const []),
        id: id,
        categoryIds: const [],
      ),
    ).copyWith(
      meta: [
        if (position != null)
          Fragment$MangaDto$meta(
            key: sourceGroupMetaKey,
            value: SourceLink(group: 'g', position: position).encode(),
          ),
      ],
    );

void main() {
  final today = DateTime.now();
  // Weekly, the last one three days ago.
  final weekly = [
    for (var week = 0; week < 8; week++)
      today.subtract(Duration(days: 3 + 7 * week)),
  ];

  Future<ProviderContainer> container({
    Map<int, List<DateTime>> releases = const {},
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibraryActiveProvider.overrideWithValue(true),
        localReleasesProvider.overrideWith((ref) async => releases),
        libraryMangaListProvider.overrideWith(
          (ref) async => [
            _manga(1, position: 0),
            _manga(2, position: 1),
            _manga(3),
            _manga(4),
          ],
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(libraryEntriesProvider, (_, _) {});
    await c.read(libraryMangaListProvider.future);
    return c;
  }

  test(
    'Local mode predicts from the saved lists, combined series once',
    () async {
      final c = await container(releases: {1: weekly, 2: weekly, 3: weekly});
      c.listen(upcomingProvider, (_, _) {});
      final data = await c.read(upcomingProvider.future);
      expect(
        [
          for (final group in data.groups)
            for (final manga in group.mangas) manga.id,
        ],
        [1, 3],
      );
    },
  );

  test(
    'past releases of a combined series sit under its first source',
    () async {
      final c = await container(releases: {2: weekly, 3: weekly});
      final range = upcomingPastReleasesProvider(
        start: today.subtract(const Duration(days: 5)),
        end: today,
      );
      c.listen(range, (_, _) {});
      final days = await c.read(range.future);
      expect(days.values.single.map((series) => series.id), [1, 3]);
    },
  );
}
