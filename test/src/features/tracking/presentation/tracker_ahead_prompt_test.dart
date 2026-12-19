import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/features/tracking/presentation/tracker_ahead_prompt.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChapterDto _chapter(int number, {bool read = false}) => Fragment$ChapterDto(
  chapterNumber: number.toDouble(),
  fetchedAt: '0',
  id: number,
  mangaId: 1,
  name: 'Chapter $number',
  pageCount: 0,
  sourceOrder: number,
  uploadDate: '0',
  url: '',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: false,
    isDownloaded: false,
    isRead: read,
    lastPageRead: 0,
    lastReadAt: '0',
  ),
);

class _Chapters extends MangaChapterList {
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => [
    for (var i = 1; i <= 10; i++) _chapter(i, read: i <= 3),
  ];
}

/// A tracker whose progress moves to [onTracker] once it is fetched.
class _Repo implements TrackerRepository {
  _Repo({required this.kept, double? onTracker})
    : onTracker = onTracker ?? kept;

  double kept;
  final double onTracker;
  int fetches = 0;

  @override
  Future<List<Fragment$TrackerDto>?> getTrackers() async => [
    Fragment$TrackerDto(
      id: 1,
      name: 'MyAnimeList',
      icon: '',
      isLoggedIn: true,
      isTokenExpired: false,
      supportsTrackDeletion: false,
      supportsPrivateTracking: false,
      supportsReadingDates: false,
      scores: const [],
      statuses: const [],
    ),
  ];

  @override
  Future<void> fetch(int recordId) async {
    fetches++;
    kept = onTracker;
  }

  @override
  Future<List<Fragment$TrackRecordDto>?> getMangaTrackRecords(
    int mangaId,
  ) async => [
    Fragment$TrackRecordDto(
      id: 1,
      trackerId: 1,
      remoteId: '42',
      title: 'Series',
      remoteUrl: '',
      status: 1,
      lastChapterRead: kept,
      totalChapters: 0,
      score: 0,
      displayScore: '',
      startDate: '',
      finishDate: '',
      private: false,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late SharedPreferences prefs;
  late WidgetRef pageRef;

  Future<BuildContext> pump(WidgetTester tester, _Repo repo) async {
    resetTrackerAheadPrompt();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibraryActiveProvider.overrideWithValue(true),
          trackerRepositoryProvider.overrideWithValue(repo),
          mangaChapterListProvider(mangaId: 1).overrideWith(_Chapters.new),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                pageRef = ref;
                return const Text('page');
              },
            ),
          ),
        ),
      ),
    );
    return tester.element(find.text('page'));
  }

  Future<void> offer(
    WidgetTester tester,
    BuildContext context, {
    bool fetch = false,
    bool always = false,
  }) async {
    offerTrackerProgress(
      context,
      pageRef,
      1,
      fetch: fetch,
      always: always,
    ).ignore();
    await tester.pumpAndSettle();
  }

  testWidgets('asks when the tracker is ahead, and remembers a no', (
    tester,
  ) async {
    final context = await pump(tester, _Repo(kept: 7));
    await offer(tester, context);
    expect(find.text('MyAnimeList is ahead'), findsOneWidget);
    expect(
      find.text(
        'MyAnimeList shows chapter 7 as read. '
        'Mark chapters up to 7 as read here?',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('MyAnimeList is ahead'), findsNothing);
    expect(prefs.getDouble('trackerAheadDeclined.local.1'), 7);

    // Opening the page again: the same chapter is not asked about.
    await offer(tester, context);
    expect(find.text('MyAnimeList is ahead'), findsNothing);

    // A refresh the user asked for offers it again.
    await offer(tester, context, always: true);
    expect(find.text('MyAnimeList is ahead'), findsOneWidget);
  });

  testWidgets('stays quiet when this library is level', (tester) async {
    final context = await pump(tester, _Repo(kept: 3));
    await offer(tester, context);
    expect(find.text('MyAnimeList is ahead'), findsNothing);
  });

  testWidgets('a fetch reads the tracker before comparing', (tester) async {
    final repo = _Repo(kept: 3, onTracker: 9);
    final context = await pump(tester, repo);
    await offer(tester, context, fetch: true);
    expect(repo.fetches, 1);
    expect(find.text('MyAnimeList is ahead'), findsOneWidget);
    expect(find.textContaining('chapter 9 as read'), findsOneWidget);
  });

  testWidgets('binding and the page asking together show one question', (
    tester,
  ) async {
    final context = await pump(tester, _Repo(kept: 7));
    // The sheet asks after a bind; the page, now tracked, asks as well.
    offerTrackerProgress(context, pageRef, 1, always: true).ignore();
    offerTrackerProgress(context, pageRef, 1, fetch: true).ignore();
    await tester.pumpAndSettle();
    expect(find.text('MyAnimeList is ahead'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('MyAnimeList is ahead'), findsNothing);
    // Done asking: a later question is asked again.
    await offer(tester, context, always: true);
    expect(find.text('MyAnimeList is ahead'), findsOneWidget);
  });
}
