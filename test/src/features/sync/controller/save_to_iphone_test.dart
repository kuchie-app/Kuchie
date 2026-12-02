import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuchie/src/features/local_collection/data/chapter_page_resolver.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_sources.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/sync/controller/save_to_iphone.dart';
import 'package:kuchie/src/features/sync/controller/server_chapter_pages.dart';
import 'package:kuchie/src/features/sync/data/suwayomi/suwayomi_identity.dart';
import 'package:kuchie/src/features/sync/data/sync_journal.dart';
import 'package:kuchie/src/features/sync/domain/sync_change.dart';

import '../../../../helpers/local_collection_fakes.dart';

/// The sync server's pages for every chapter: one image.
class _ServerPages implements ServerChapterPages {
  final asked = <(String, String)>[];

  @override
  Future<List<LocalSourcePage>?> pages(
    String seriesId,
    String chapterId,
  ) async {
    asked.add((seriesId, chapterId));
    return [(url: Uri.parse('https://server.test/page.png'), headers: {})];
  }
}

ChapterDto _chapter(int id, String url, {int mangaId = 7}) =>
    Fragment$ChapterDto(
      id: id,
      mangaId: mangaId,
      name: 'Chapter $id',
      chapterNumber: id.toDouble(),
      sourceOrder: id,
      pageCount: 1,
      fetchedAt: '0',
      uploadDate: '0',
      url: url,
      meta: const <Fragment$ChapterDto$meta>[],
      user: Fragment$ChapterDto$user(
        isRead: false,
        isBookmarked: false,
        isDownloaded: true,
        lastPageRead: 0,
        lastReadAt: '0',
      ),
    );

void main() {
  test('the kept page source asks the client current at each call', () async {
    final first = _ServerPages();
    final second = _ServerPages();
    var current = first;
    final pages = CurrentServerChapterPages(() => current);

    await pages.pages('s', 'a');
    current = second; // A reconnect rebuilt the client.
    await pages.pages('s', 'b');

    expect(first.asked, [('s', 'a')]);
    expect(second.asked, [('s', 'b')]);
  });

  late Directory workspace;
  late LocalCollectionServices services;
  late ProviderContainer container;
  late _ServerPages server;

  setUp(() async {
    workspace = await Directory.systemTemp.createTemp('kuchie-save-iphone');
    final client = MockClient(
      (_) async =>
          http.Response.bytes([1], 200, headers: {'content-type': 'image/png'}),
    );
    services = fakeLocalCollectionServices(
      workspace,
      clientFactory: () => client,
    );
    server = _ServerPages();
    services.downloads.serverPages = server;
    container = ProviderContainer(
      overrides: [
        ...localCollectionOverrides(services),
        currentServerChapterPagesProvider.overrideWithValue(server),
      ],
    );
    await services.catalog.setInLibrary(
      seriesId: 's',
      title: 'Lantern',
      inLibrary: true,
    );
    await SyncJournal(services.catalog).putLink(
      'suwayomi',
      const SyncLink(kind: SyncLinkKind.series, localKey: 's', remoteId: '7'),
    );
  });

  tearDown(() async {
    container.dispose();
    await services.catalog.close();
    await workspace.delete(recursive: true);
  });

  SaveToIphone save() => container.read(saveToIphoneProvider);

  test('a server chapter is saved here with the server\'s pages', () async {
    final chapter = _chapter(1, '/chapter/1');
    final localId = localChapterIdFor('s', '/chapter/1');

    expect(await save().save(7, [chapter]), 1);
    await services.downloads.idle;

    expect(server.asked, [('s', localId)]);
    final series = await services.catalog.find('s');
    expect(series!.chapters.map((c) => c.id), [localId]);
    expect(series.chapters.single.title, 'Chapter 1');
    expect((await save().series(7))!.saved, {localId});
  });

  test('a chapter already here is not queued again', () async {
    await save().save(7, [_chapter(1, '/chapter/1')]);
    await services.downloads.idle;

    expect(
      await save().save(7, [_chapter(1, '/chapter/1'), _chapter(2, '/c/2')]),
      1,
    );
    await services.downloads.idle;
    expect((await services.catalog.find('s'))!.chapters, hasLength(2));
  });

  test('a series not synced to this iPhone queues nothing', () async {
    expect(await save().save(99, [_chapter(1, '/x', mangaId: 99)]), isNull);
    expect(services.downloads.value, isEmpty);
  });

  test('Remove from iPhone deletes only the copy here', () async {
    final chapter = _chapter(1, '/chapter/1');
    await save().save(7, [chapter]);
    await services.downloads.idle;

    await save().remove(7, [chapter]);

    final series = await services.catalog.find('s');
    expect(series!.chapters, isEmpty);
    expect(series.inLibrary, isTrue);
  });
}
