import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/sync/controller/series_sides.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/sync_journal.dart';
import 'package:kuchie/src/features/sync/domain/sync_change.dart';

import '../../../../helpers/local_collection_fakes.dart';

void main() {
  late Directory workspace;
  late LocalCollectionServices services;
  late ProviderContainer container;

  final placeholder = serverOnlySeriesId('61');

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-sides');
    services = fakeLocalCollectionServices(workspace);
    for (final (id, title) in [('here', 'Lantern'), (placeholder, 'Harbor')]) {
      await services.catalog.setInLibrary(
        seriesId: id,
        title: title,
        inLibrary: true,
      );
    }
    final journal = SyncJournal(services.catalog);
    for (final (key, remote) in [
      ('here', '7'),
      (placeholder, '61'),
      ('deleted', '9'),
    ]) {
      await journal.putLink(
        'suwayomi',
        SyncLink(kind: SyncLinkKind.series, localKey: key, remoteId: remote),
      );
    }
    container = ProviderContainer(
      overrides: [
        ...localCollectionOverrides(services),
        localLibraryActiveProvider.overrideWithValue(true),
        localLibraryIndexProvider.overrideWith(
          (ref) => LocalLibraryIndex(
            mangas: const [],
            categories: const [],
            series: {
              for (final id in ['here', placeholder, 'unlinked'])
                localLibraryId(id): LocalSeries(
                  id: id,
                  title: id,
                  chapters: const [],
                  inLibrary: true,
                ),
            },
            fallbackCovers: const {},
            saved: const {},
          ),
        ),
      ],
    );
    await container.read(localLibraryIndexProvider.future);
  });

  tearDown(() async {
    container.dispose();
    await services.catalog.close();
    await workspace.delete(recursive: true);
  });

  SeriesSides sides() => container.read(seriesSidesProvider);

  test('finds a series on either side by the number of the other', () async {
    final here = localLibraryId('here');
    final waiting = localLibraryId(placeholder);
    expect(await sides().find(7, onServer: false), here);
    expect(await sides().find(here, onServer: true), 7);
    expect(await sides().find(61, onServer: false), waiting);
    expect(await sides().find(waiting, onServer: true), 61);
  });

  test('a number of the side asked for stays', () async {
    final here = localLibraryId('here');
    expect(await sides().find(7, onServer: true), 7);
    expect(await sides().find(here, onServer: false), here);
  });

  test('a series the other side lacks has no number there', () async {
    expect(await sides().find(8, onServer: false), isNull);
    // Its link outlived it.
    expect(await sides().find(9, onServer: false), isNull);
    expect(
      await sides().find(localLibraryId('unlinked'), onServer: true),
      isNull,
    );
    expect(
      await sides().find(localLibraryId('unknown'), onServer: true),
      isNull,
    );
  });

  test('tells which series wait for the server', () {
    expect(sides().needsServer(localLibraryId(placeholder)), isTrue);
    expect(sides().needsServer(localLibraryId('here')), isFalse);
    expect(sides().needsServer(localLibraryId('unknown')), isFalse);
  });
}
