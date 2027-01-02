import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/data/updates/server_updates_snapshot.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter_batch/chapter_batch_model.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/updates/updates_filter.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/updates_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/widgets/chapter_manga_grouped_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/widgets/chapter_manga_list_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/widgets/updates_grid_card.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/legacy_account_access.dart';
import '../../../../helpers/native_toolbars.dart';

Fragment$ChapterWithMangaDto _chapter(int id, int mangaId, String title) =>
    Fragment$ChapterWithMangaDto(
      id: id,
      chapterNumber: id.toDouble(),
      fetchedAt: '1796309240',
      mangaId: mangaId,
      name: 'Chapter $id',
      pageCount: 10,
      sourceOrder: id,
      uploadDate: '0',
      url: '/c/$id',
      meta: const [],
      manga: Fragment$MangaBaseDto(
        id: mangaId,
        genre: const [],
        initialized: true,
        meta: const [],
        sourceId: '1',
        status: Enum$MangaStatus.ONGOING,
        title: title,
        updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
        url: '/manga/$mangaId',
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

class _Server implements UpdatesRepository {
  int asked = 0;

  @override
  Future<UpdatesPage?> getRecentChaptersPage({
    int pageNo = 0,
    UpdatesFilter filter = kNoUpdatesFilter,
  }) async {
    asked++;
    return (
      nodes: [
        _chapter(1, 1, 'Harbor'),
        _chapter(2, 2, 'Lantern'),
        _chapter(3, 3, 'Ferry'),
      ],
      hasNextPage: false,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No saved first page: the list comes from the server, as on a first start.
class _NothingSaved extends ServerUpdatesSnapshot {
  @override
  Future<List<Fragment$ChapterWithMangaDto>?> read(String key) async => null;

  @override
  Future<void> write(
    String key,
    List<Fragment$ChapterWithMangaDto> items,
  ) async {}
}

/// Keeps a change until the test lets it through.
class _Book extends MangaBookRepository {
  _Book()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final answer = Completer<void>();
  List<int>? marked;

  @override
  Future<void> modifyBulkChapters(ChapterBatch batch) {
    marked = batch.ids;
    return answer.future;
  }
}

class _Session extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async =>
      const AuthCredentialsState.empty();
}

void main() {
  testWidgets('chapters marked read dim with the tap, the list in place', (
    tester,
  ) async {
    final toolbars = NativeToolbars(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _Server();
    final book = _Book();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
          authCredentialsStoreProvider.overrideWith(_Session.new),
          localLibraryActiveProvider.overrideWithValue(false),
          offlineActiveProvider.overrideWithValue(false),
          mangaBookRepositoryProvider.overrideWith((ref) => book),
          updatesRepositoryProvider.overrideWithValue(server),
          serverUpdatesSnapshotProvider.overrideWithValue(_NothingSaved()),
          libraryLastUpdatedProvider.overrideWith((ref) async => null),
          updateProgressSocketProvider.overrideWith(
            (ref) => Stream.value(null),
          ),
          failedUpdateCountProvider.overrideWith((ref) async => 0),
        ],
        child: MaterialApp(
          builder: (_, child) =>
              AppleGlassScope(available: true, child: child!),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UpdatesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    List<bool> read() => [
      for (final widget in tester.allWidgets)
        ?switch (widget) {
          ChapterMangaListTile(:final chapterWithMangaDto) =>
            chapterWithMangaDto.user.isRead,
          ChapterMangaGroupedTile(:final head) => head.user.isRead,
          UpdatesGridCard(:final group) => group.head.user.isRead,
          _ => null,
        },
    ];
    expect(read(), [false, false, false]);
    final place = tester.getTopLeft(find.text('Lantern'));
    await tester.longPress(find.text('Lantern'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await toolbars.press('selection-all');
    await toolbars.press('selection-read');
    expect(book.answer.isCompleted, isFalse);
    expect(read(), [true, true, true]);
    expect(toolbars.has('selection-clear'), isFalse);

    book.answer.complete();
    await tester.pumpAndSettle();
    expect(book.marked, [1, 2, 3]);
    expect(read(), [true, true, true]);
    expect(tester.getTopLeft(find.text('Lantern')), place);
    expect(server.asked, 1, reason: 'the list is not loaded again');
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('Select all picks what the list shows', (tester) async {
    final toolbars = NativeToolbars(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
          localLibraryActiveProvider.overrideWithValue(false),
          updatesRepositoryProvider.overrideWithValue(_Server()),
          serverUpdatesSnapshotProvider.overrideWithValue(_NothingSaved()),
          libraryLastUpdatedProvider.overrideWith((ref) async => null),
          updateProgressSocketProvider.overrideWith(
            (ref) => Stream.value(null),
          ),
          failedUpdateCountProvider.overrideWith((ref) async => 0),
        ],
        child: MaterialApp(
          builder: (_, child) =>
              AppleGlassScope(available: true, child: child!),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UpdatesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('Lantern');
    final place = tester.getTopLeft(row);

    Future<void> pick(Finder row) async {
      await tester.longPress(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
    }

    await pick(row);
    expect(toolbars.button('selection-clear')['title'], '1');
    expect(tester.getTopLeft(row), place, reason: 'the rows stay put');
    await toolbars.press('selection-all');
    expect(toolbars.button('selection-clear')['title'], '3');
    await toolbars.press('selection-clear');
    expect(toolbars.has('selection-clear'), isFalse);
    expect(tester.getTopLeft(row), place);

    // Only the titles the search leaves on the page.
    await toolbars.press('search-updates');
    await toolbars.search('ferry ');
    expect(find.text('Harbor'), findsNothing);
    await pick(find.text('Ferry'));
    await toolbars.press('selection-all');
    expect(toolbars.button('selection-clear')['title'], '1');
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
