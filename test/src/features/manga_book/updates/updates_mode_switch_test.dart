import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/local_collection/data/local_updates_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/updates/server_updates_snapshot.dart';
import 'package:kuchie/src/features/manga_book/data/updates/updates_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/updates/updates_filter.dart';
import 'package:kuchie/src/features/manga_book/presentation/updates/updates_screen.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalMode extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool local) => state = local;
}

final _localMode = NotifierProvider<_LocalMode, bool>(_LocalMode.new);

/// A Local check that found nothing.
class _NoLocalUpdates extends LocalUpdatesNotifier {
  @override
  Future<void> check({bool force = false, int? categoryId}) async {}
}

class _Server implements UpdatesRepository {
  var answers = Completer<void>()..complete();

  @override
  Future<UpdatesPage?> getRecentChaptersPage({
    int pageNo = 0,
    UpdatesFilter filter = kNoUpdatesFilter,
  }) async {
    await answers.future;
    return _page;
  }

  final UpdatesPage _page = (
    nodes: [
      Fragment$ChapterWithMangaDto(
        id: 1,
        chapterNumber: 1,
        fetchedAt: '1796309240',
        mangaId: 1,
        name: 'Chapter 1',
        pageCount: 10,
        sourceOrder: 1,
        uploadDate: '0',
        url: '/c/1',
        meta: const [],
        manga: Fragment$MangaBaseDto(
          id: 1,
          genre: const [],
          initialized: true,
          meta: const [],
          sourceId: '1',
          status: Enum$MangaStatus.ONGOING,
          title: 'Series from the server',
          updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
          url: '/manga/1',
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
      ),
    ],
    hasNextPage: false,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    "Updates shows the server's chapters as soon as a server connects",
    (tester) async {
      final server = _Server();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryActiveProvider.overrideWith(
            (ref) => ref.watch(_localMode),
          ),
          localUpdatesProvider.overrideWith(_NoLocalUpdates.new),
          updatesRepositoryProvider.overrideWithValue(server),
          serverUpdatesSnapshotProvider.overrideWithValue(_LastTime()),
          libraryLastUpdatedProvider.overrideWith((ref) async => null),
          updateProgressSocketProvider.overrideWith(
            (ref) => Stream.value(null),
          ),
          failedUpdateCountProvider.overrideWith((ref) async => 0),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UpdatesScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Series from the server'), findsNothing);

      container.read(_localMode.notifier).set(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Series from the server'), findsOneWidget);

      // Away from home again: not the server's chapters.
      container.read(_localMode.notifier).set(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Series from the server'), findsNothing);

      // It answers again, slowly: the list it gave last time shows at once.
      server.answers = Completer();
      container.read(_localMode.notifier).set(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Series from the server'), findsOneWidget);
      server.answers.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Series from the server'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

/// Nothing saved on a first start, then what the server answered last.
class _LastTime extends ServerUpdatesSnapshot {
  List<Fragment$ChapterWithMangaDto>? _items;

  @override
  Future<List<Fragment$ChapterWithMangaDto>?> read(String key) async => _items;

  @override
  Future<void> write(
    String key,
    List<Fragment$ChapterWithMangaDto> items,
  ) async => _items = items;
}
