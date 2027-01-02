import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/updates/server_updates_snapshot.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/updates/updates_filter.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/updates_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/widgets/chapter_manga_grouped_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/widgets/chapter_manga_list_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/widgets/updates_grid_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/iphone_duo.dart';

void main() {
  testWidgets('unfolding and folding keep the update that was on top', (
    tester,
  ) async {
    const closed = Size(402, 874);
    tester.view.physicalSize = closed;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryActiveProvider.overrideWithValue(false),
          updatesRepositoryProvider.overrideWithValue(_Server()),
          serverUpdatesSnapshotProvider.overrideWithValue(_NothingSaved()),
          libraryLastUpdatedProvider.overrideWith((ref) async => null),
          updateProgressSocketProvider.overrideWith(
            (ref) => Stream.value(null),
          ),
          failedUpdateCountProvider.overrideWith((ref) async => 0),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UpdatesScreen(),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    position().jumpTo(2400);
    await tester.pump();
    final top = _top(tester);
    expect(top, greaterThan(20));
    for (final size in [
      const Size(852, 883),
      closed,
      for (final pose in DuoPose.trip) pose.size,
    ]) {
      final wide = size.shortestSide >= 600;
      tester.view.physicalSize = size;
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(UpdatesGridCard), wide ? findsWidgets : findsNothing);
      // Its row's first card is on top when unfolded, itself when folded.
      expect(_top(tester), closeTo(top, wide ? 5 : 0), reason: '$size');
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

int _top(WidgetTester tester) {
  final edge = tester.getTopLeft(find.byType(CustomScrollView).first).dy;
  return [
    for (final element
        in find
            .byWidgetPredicate(
              (widget) =>
                  widget is ChapterMangaListTile ||
                  widget is ChapterMangaGroupedTile ||
                  widget is UpdatesGridCard,
            )
            .evaluate())
      if ((element.renderObject! as RenderBox).localToGlobal(Offset.zero).dy >=
          edge - 1)
        switch (element.widget) {
          ChapterMangaListTile(:final chapterWithMangaDto) =>
            chapterWithMangaDto.id,
          ChapterMangaGroupedTile(:final head) => head.id,
          UpdatesGridCard(:final group) => group.head.id,
          _ => 1 << 30,
        },
  ].reduce((a, b) => a < b ? a : b);
}

class _Server implements UpdatesRepository {
  @override
  Future<UpdatesPage?> getRecentChaptersPage({
    int pageNo = 0,
    UpdatesFilter filter = kNoUpdatesFilter,
  }) async =>
      (nodes: [for (var i = 1; i <= 120; i++) _chapter(i)], hasNextPage: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NothingSaved extends ServerUpdatesSnapshot {
  @override
  Future<List<Fragment$ChapterWithMangaDto>?> read(String key) async => null;

  @override
  Future<void> write(
    String key,
    List<Fragment$ChapterWithMangaDto> items,
  ) async {}
}

Fragment$ChapterWithMangaDto _chapter(int id) => Fragment$ChapterWithMangaDto(
  id: id,
  chapterNumber: 1,
  // A new day for every 30 of them.
  fetchedAt: '${1796309240 - id ~/ 30 * 86400}',
  mangaId: id,
  name: 'Chapter 1',
  pageCount: 10,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/c/$id',
  meta: const [],
  manga: Fragment$MangaBaseDto(
    id: id,
    genre: const [],
    initialized: true,
    meta: const [],
    sourceId: '1',
    status: Enum$MangaStatus.ONGOING,
    title: 'Series $id',
    updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
    url: '/manga/$id',
    user: Fragment$MangaBaseDto$user(
      inLibrary: true,
      inLibraryAt: '0',
      unreadCount: 1,
    ),
  ),
  user: Fragment$ChapterWithMangaDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: false,
    lastPageRead: 0,
    lastReadAt: '0',
  ),
);
