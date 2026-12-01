import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/local_collection/data/local_catalog.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/sync_journal.dart';
import 'package:kuchie/src/features/sync/domain/sync_records.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory workspace;
  late LocalCatalog catalog;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-sync-write');
    catalog = LocalCatalog(Directory(p.join(workspace.path, 'catalog')))
      ..journalEnabled = true;
  });

  tearDown(() async {
    await catalog.close();
    await workspace.delete(recursive: true);
  });

  test(
    'what a cycle pulls lands in one write and stays out of the outbox',
    () async {
      final readAt = DateTime.utc(2026, 10, 1, 8);
      await catalog.applySync(
        LocalSyncWrite(
          series: const [
            LocalSyncSeriesWrite(id: 's', title: 'S', inLibrary: true),
          ],
          categories: const {'Action'},
          memberships: const {
            's': {'Action'},
          },
          chapters: [
            LocalSyncChapterWrite(
              seriesId: 's',
              seriesTitle: 'S',
              chapterId: 'c1',
              chapterTitle: 'One',
              state: ChapterState(read: true, page: 3, readAt: readAt),
            ),
            const LocalSyncChapterWrite(
              seriesId: 's',
              seriesTitle: 'S',
              chapterId: 'c2',
              chapterTitle: 'Two',
              state: ChapterState(bookmarked: true),
            ),
          ],
        ),
      );
      expect(await SyncJournal(catalog).pending(), isEmpty);
      final series = (await catalog.syncSeries()).single;
      expect(series.inLibrary, isTrue);
      expect(series.categories, ['Action']);
      expect(await catalog.syncChapterStates('s'), {
        'c1': ChapterState(read: true, page: 3, readAt: readAt),
        'c2': const ChapterState(bookmarked: true),
      });
      expect((await catalog.remoteHistory()).single.chapterId, 'c1');
    },
  );

  test('taking a series off the library keeps its row and reading', () async {
    await catalog.setInLibrary(seriesId: 's', title: 'S', inLibrary: true);
    await catalog.applySync(
      const LocalSyncWrite(
        series: [LocalSyncSeriesWrite(id: 's', title: 'S', inLibrary: false)],
      ),
    );
    expect((await catalog.syncSeries()).single.inLibrary, isFalse);
  });

  test('a server URL gives the same id as a Mihon locator', () {
    // SHA-256 of "/manga/1", as LocalSources derives a runtime manga id.
    expect(
      kuchieLocatorId('/manga/1'),
      '44d528c67672573eccb299c9a3d8e1fbc534f3c6f07db8a43541317bde668b25',
    );
  });

  test(
    'a "Needs server" series becomes the regular one with its reading',
    () async {
      final placeholder = serverOnlySeriesId('706');
      final url = '/manga/a';
      await catalog.applySync(
        LocalSyncWrite(
          series: [
            LocalSyncSeriesWrite(
              id: placeholder,
              title: 'A',
              inLibrary: true,
              source: LocalSeriesSource(
                sourceId: serverOnlySourceId,
                mangaId: '706',
                locator: serverOnlyLocator('7', url),
              ),
            ),
          ],
          categories: const {'Action'},
          memberships: {
            placeholder: const {'Action'},
          },
          chapters: [
            LocalSyncChapterWrite(
              seriesId: placeholder,
              seriesTitle: 'A',
              chapterId: kuchieLocatorId('/manga/a/1'),
              chapterTitle: 'Chapter 1',
              state: ChapterState(
                read: true,
                page: 4,
                readAt: DateTime.utc(2026, 10, 1),
              ),
            ),
          ],
        ),
      );
      await catalog.adoptSyncPlaceholder(
        placeholder,
        seriesId: 'real',
        source: LocalSeriesSource(
          sourceId: 'pkg:7',
          mangaId: kuchieLocatorId(url),
          locator: url,
        ),
      );
      final series = await catalog.syncSeries();
      expect(series.map((entry) => entry.id), ['real']);
      expect(series.single.inLibrary, isTrue);
      expect(series.single.source?.sourceId, 'pkg:7');
      expect(series.single.categories, ['Action']);
      final states = await catalog.syncChapterStates('real');
      expect(states[kuchieLocatorId('/manga/a/1')]?.read, isTrue);
      expect(states[kuchieLocatorId('/manga/a/1')]?.page, 4);
    },
  );

  test(
    'adopting into a series browsed earlier keeps it in the library',
    () async {
      final placeholder = serverOnlySeriesId('707');
      final source = LocalSeriesSource(
        sourceId: 'pkg:7',
        mangaId: kuchieLocatorId('/manga/b'),
        locator: '/manga/b',
      );
      await catalog.applySync(
        LocalSyncWrite(
          series: [
            LocalSyncSeriesWrite(
              id: 'real',
              title: 'B',
              inLibrary: false,
              source: source,
            ),
            LocalSyncSeriesWrite(
              id: placeholder,
              title: 'B',
              inLibrary: true,
              source: LocalSeriesSource(
                sourceId: serverOnlySourceId,
                mangaId: '707',
                locator: serverOnlyLocator('7', '/manga/b'),
              ),
            ),
          ],
        ),
      );
      await catalog.adoptSyncPlaceholder(
        placeholder,
        seriesId: 'real',
        source: source,
      );
      final series = await catalog.syncSeries();
      expect(series.map((entry) => entry.id), ['real']);
      expect(series.single.inLibrary, isTrue);
    },
  );

  test('the "Needs server" locator keeps the server source id', () {
    expect(parseServerOnlyLocator(serverOnlyLocator('77', 'https://x/a:b')), (
      sourceId: '77',
      url: 'https://x/a:b',
    ));
    // Made before 2.1.1: the URL alone.
    expect(parseServerOnlyLocator('/manga/a'), (
      sourceId: null,
      url: '/manga/a',
    ));
  });
}
