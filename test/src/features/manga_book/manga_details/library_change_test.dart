// The heart answers the tap: what it opens is there at once, and a change
// shows before it is saved.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/auth/data/auth_credentials_store.dart';
import 'package:kuchie/src/features/library/data/default_category.dart';
import 'package:kuchie/src/features/library/domain/category/category_model.dart';
import 'package:kuchie/src/features/library/domain/category/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/library/presentation/category/controller/edit_category_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:kuchie/src/features/library/presentation/library/controller/library_manga_list.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/widgets/add_to_library_category.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/tracking/data/local/local_track_store.dart';
import 'package:kuchie/src/features/tracking/data/local/local_tracker_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../reader/reader_test_fixtures.dart';

CategoryDto _category(int id, String name) => Fragment$CategoryDto(
  defaultCategory: false,
  id: id,
  includeInDownload: Enum$IncludeOrExclude.UNSET,
  includeInUpdate: Enum$IncludeOrExclude.UNSET,
  name: name,
  order: id,
  mangas: Fragment$CategoryDto$mangas(totalCount: 0),
  meta: const [],
);

/// A server whose writes answer when the test says so.
class _Server extends MangaBookRepository {
  _Server()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  bool inLibrary = false;
  Set<int> categories = {};
  final log = <String>[];
  final answers = <Completer<void>>[];

  Future<void> _write(String name, void Function() change) async {
    log.add(name);
    final answer = Completer<void>();
    answers.add(answer);
    await answer.future;
    change();
  }

  MangaDto get series {
    final manga = testManga().copyWith(id: 76, title: 'Manga 76');
    return manga.copyWith(
      user: manga.user.copyWith(inLibrary: inLibrary),
      categories: Fragment$MangaDto$categories(
        nodes: [
          for (final id in categories)
            Fragment$MangaDto$categories$nodes(id: id),
        ],
      ),
    );
  }

  @override
  Future<MangaDto?> getManga({required int mangaId}) async {
    final answer = series;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return answer;
  }

  @override
  Future<MangaDto?> addMangaToLibrary(int mangaId) async {
    await _write('add', () => inLibrary = true);
    return null;
  }

  @override
  Future<void> updateMangasCategories(
    List<int> mangaIds, {
    List<int> addTo = const [],
    List<int> removeFrom = const [],
    bool clearCategories = false,
  }) => _write(
    'file $addTo $removeFrom',
    () => categories = {...categories, ...addTo}..removeAll(removeFrom),
  );

  @override
  Future<void> addMangaToCategory(int mangaId, int categoryId) => _write(
    'file [$categoryId]',
    () => categories = {...categories, categoryId},
  );

  /// Never needed while the series' page is open.
  @override
  Future<List<CategoryDto>?> getMangaCategoryList({required int mangaId}) =>
      Completer<List<CategoryDto>?>().future;
}

class _SessionStore extends AuthCredentialsStore {
  @override
  Future<AuthCredentialsState> build() async => const AuthCredentialsState();
}

class _Categories extends CategoryController {
  @override
  Future<List<CategoryDto>?> build() async => [
    _category(0, 'Default'),
    _category(1, 'Reading'),
    _category(2, 'Later'),
  ];
}

class _Preferred extends LibraryDefaultCategory {
  _Preferred(this.value);
  final int value;

  @override
  int? build() => value;
}

final _series = mangaWithIdProvider(mangaId: 76);

/// A series' page with its heart, open for a while.
Future<ProviderContainer> _openPage(
  WidgetTester tester,
  _Server server, {
  int preferred = -1,
  VoidCallback? onUndone,
}) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      sharedPreferencesProvider.overrideWithValue(
        await SharedPreferences.getInstance(),
      ),
      authCredentialsStoreProvider.overrideWith(_SessionStore.new),
      localLibraryActiveProvider.overrideWithValue(false),
      offlineSyncProvider.overrideWithValue(null),
      offlineReadDatabaseProvider.overrideWithValue(null),
      // The app's own store would be loaded once, in the first test's time.
      serverTrackerRepositoryProvider.overrideWith(
        (ref) => LocalTrackerRepository(
          ref,
          store: LocalTrackStore(),
          localLibrary: false,
        ),
      ),
      defaultCategoryIdProvider.overrideWith((ref) async => 0),
      mangaBookRepositoryProvider.overrideWithValue(server),
      categoryControllerProvider.overrideWith(_Categories.new),
      libraryDefaultCategoryProvider.overrideWith(() => _Preferred(preferred)),
      libraryMangaListProvider.overrideWith((ref) async => const <MangaDto>[]),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) {
            ref
              ..listen(categoryControllerProvider, (_, _) {})
              ..listen(defaultCategoryIdProvider, (_, _) {})
              ..listen(libraryMangaListProvider, (_, _) {});
            final manga = ref.watch(_series).value;
            final inLibrary = manga?.user.inLibrary ?? false;
            return Scaffold(
              body: TextButton(
                onPressed: manga == null
                    ? null
                    : () => inLibrary
                          ? editMangaLibraryCategories(ref, context, manga)
                          : addMangaToLibraryWithCategory(
                              ref,
                              context,
                              manga,
                              onUndone: onUndone,
                            ),
                child: Text(inLibrary ? 'in' : 'out'),
              ),
            );
          },
        ),
      ),
    ),
  );
  // Nothing moves on screen while the server answers.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(container.read(_series).value, isNotNull);
  return container;
}

void main() {
  testWidgets('a second tap opens the categories at once, as chosen', (
    tester,
  ) async {
    final server = _Server();
    await _openPage(tester, server, preferred: 1);

    await tester.tap(find.text('out'));
    await tester.pump();
    // Nothing is saved yet.
    expect(find.text('in'), findsOneWidget);
    expect(server.log, ['add']);

    await tester.tap(find.text('in'));
    await tester.pump();
    expect(find.text('Edit category'), findsOneWidget);
    CheckboxListTile box(String name) => tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, name),
    );
    expect(box('Reading').value, isTrue);
    expect(box('Later').value, isFalse);
  });

  testWidgets('a change shows while the page loads again, and is saved in '
      'order', (tester) async {
    final server = _Server();
    final container = await _openPage(tester, server, preferred: 0);

    await tester.tap(find.text('out'));
    await tester.pump();
    // The page asks again and the server doesn't know yet.
    container.invalidate(_series);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('in'), findsOneWidget);

    server.answers.last.complete();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('in'), findsOneWidget);
    }

    // Filed in two categories one after the other.
    for (final name in ['Reading', 'Later']) {
      await tester.tap(find.text('in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }
    expect(server.log, ['add', 'file [1] []']);
    server.answers.last.complete();
    await tester.pumpAndSettle();
    expect(server.log, ['add', 'file [1] []', 'file [2] []']);
    server.answers.last.complete();
    await tester.pumpAndSettle(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(_series.notifier).categories, {1, 2});
  });

  testWidgets('one that cannot be saved goes back', (tester) async {
    final server = _Server();
    var undone = 0;
    await _openPage(tester, server, preferred: 0, onUndone: () => undone++);

    await tester.tap(find.text('out'));
    await tester.pump();
    expect(find.text('in'), findsOneWidget);

    server.answers.last.completeError(StateError('no connection'));
    await tester.pumpAndSettle();
    expect(find.text('out'), findsOneWidget);
    expect(undone, 1);
  });
}
