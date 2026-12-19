// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/tracking/controller/manga_track_records_controller.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/features/tracking/presentation/hub/track_sheet.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Fragment$TrackerDto _fakeTracker({bool isLoggedIn = true, int id = 1}) =>
    Fragment$TrackerDto(
      id: id,
      name: 'MyAnimeList',
      icon: 'https://example.com/mal.png',
      isLoggedIn: isLoggedIn,
      isTokenExpired: false,
      supportsTrackDeletion: false,
      supportsPrivateTracking: false,
      supportsReadingDates: false,
      scores: const [],
      statuses: const [],
    );

Fragment$TrackRecordDto _fakeRecord({int trackerId = 1}) =>
    Fragment$TrackRecordDto(
      id: 1,
      trackerId: trackerId,
      remoteId: '42',
      title: 'My Bound Manga',
      remoteUrl: 'https://myanimelist.net/manga/42',
      status: 0,
      lastChapterRead: 0.0,
      totalChapters: 0,
      score: 0.0,
      displayScore: '',
      startDate: '',
      finishDate: '',
      private: false,
    );

final _manga = MangaDto.fromJson({
  '__typename': 'MangaType',
  'id': 1,
  'title': 'Test series',
  'user': {
    '__typename': 'MangaUserType',
    'bookmarkCount': 0,
    'downloadCount': 0,
    'inLibrary': true,
    'inLibraryAt': '0',
    'unreadCount': 0,
  },
  'chapters': {'totalCount': 0, '__typename': 'ChapterNodeList'},
  'genre': <String>[],
  'initialized': true,
  'meta': <Object>[],
  'sourceId': '0',
  'status': 'ONGOING',
  'categories': {'nodes': <Object>[], '__typename': 'CategoryNodeList'},
  'trackRecords': {'nodes': <Object>[], '__typename': 'TrackRecordNodeList'},
  'updateStrategy': 'ALWAYS_UPDATE',
  'url': '',
});

class _Manga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => _manga;
  @override
  Future<void> refresh([bool onlineFetch = false]) async {}
}

void main() {
  Future<void> pumpSheet(
    WidgetTester tester, {
    required Fragment$TrackerDto tracker,
    required List<Fragment$TrackRecordDto> records,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          trackersProvider.overrideWith((ref) async => [tracker]),
          mangaTrackRecordsProvider(
            mangaId: 1,
          ).overrideWith((ref) async => records),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TrackSheetContent(mangaId: 1)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('logged-in and logged-out cards', (tester) async {
    // A logged-in tracker with no record offers Add tracking.
    await pumpSheet(tester, tracker: _fakeTracker(), records: []);
    expect(find.text('Add tracking'), findsOneWidget);

    // A logged-out tracker with no record asks for a login.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSheet(
      tester,
      tracker: _fakeTracker(isLoggedIn: false),
      records: [],
    );
    expect(find.text('Log in to a tracker'), findsOneWidget);

    // A logged-out tracker with a bound record shows it read-only and offers
    // login to edit, not the generic empty state.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSheet(
      tester,
      tracker: _fakeTracker(isLoggedIn: false),
      records: [_fakeRecord()],
    );
    expect(find.text('My Bound Manga'), findsOneWidget);
    expect(find.text('Log in to edit'), findsOneWidget);
    expect(find.text('Log in to a tracker'), findsNothing);
  });

  testWidgets('a bind in the sheet shows on the series page at once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var records = <Fragment$TrackRecordDto>[];
    final scope = ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        trackersProvider.overrideWith((ref) async => [_fakeTracker()]),
        mangaTrackRecordsProvider(
          mangaId: 1,
        ).overrideWith((ref) async => records),
        mangaWithIdProvider(mangaId: 1).overrideWith(_Manga.new),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) {
            final bound =
                ref
                    .watch(mangaWithIdProvider(mangaId: 1))
                    .value
                    ?.trackRecords
                    .nodes
                    .length ??
                0;
            return Scaffold(
              body: TextButton(
                onPressed: () => showTrackSheet(context, 1),
                child: Text('Tracking $bound'),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpWidget(scope);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tracking 0'));
    await tester.pumpAndSettle();
    expect(find.text('Add tracking'), findsOneWidget);

    // The sheet binds and asks for the records again.
    records = [_fakeRecord()];
    ProviderScope.containerOf(
      tester.element(find.text('Add tracking')),
    ).invalidate(mangaTrackRecordsProvider(mangaId: 1));
    await tester.pumpAndSettle();

    expect(find.text('Tracking 1', skipOffstage: false), findsOneWidget);
  });

  testWidgets(
    'a removal told by the repository and the sheet together keeps the page '
    'responsive',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var records = [_fakeRecord()];
      final scope = ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          trackersProvider.overrideWith((ref) async => [_fakeTracker()]),
          mangaTrackRecordsProvider(
            mangaId: 1,
          ).overrideWith((ref) async => records),
          mangaWithIdProvider(mangaId: 1).overrideWith(_Manga.new),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) {
              // The chapter filter reads the series too, as on the real page.
              ref.watch(mangaPreferredScanlatorsProvider(mangaId: 1));
              final bound =
                  ref
                      .watch(mangaWithIdProvider(mangaId: 1))
                      .value
                      ?.trackRecords
                      .nodes
                      .length ??
                  0;
              return Scaffold(
                body: TextButton(
                  onPressed: () => showTrackSheet(context, 1),
                  child: Text('Tracking $bound'),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpWidget(scope);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tracking 0'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrackSheetContent)),
      );

      // Local mode: the repository shows the removal on the page, and the
      // sheet asks for the records again, in one frame.
      records = [];
      container
          .read(mangaWithIdProvider(mangaId: 1).notifier)
          .showTrackRecords(const []);
      container.invalidate(mangaTrackRecordsProvider(mangaId: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Tracking 0', skipOffstage: false), findsOneWidget);

      // Later changes still reach the page, also when the sheet's records
      // differ from what the page was just told.
      records = [_fakeRecord(), _fakeRecord(trackerId: 2)];
      container
          .read(mangaWithIdProvider(mangaId: 1).notifier)
          .showTrackRecords([
            Fragment$MangaDto$trackRecords$nodes(
              id: 1,
              trackerId: 1,
              remoteId: '42',
              status: 0,
              score: 0,
              title: 'My Bound Manga',
            ),
          ]);
      container.invalidate(mangaTrackRecordsProvider(mangaId: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Tracking 2', skipOffstage: false), findsOneWidget);
    },
  );
}
