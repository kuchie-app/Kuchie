// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/tracking/controller/manga_track_records_controller.dart';
import 'package:kuchie/src/features/tracking/data/graphql/__generated__/query.graphql.dart';
import 'package:kuchie/src/features/tracking/data/tracker_repository.dart';
import 'package:kuchie/src/features/tracking/presentation/hub/track_sheet.dart';
import 'package:kuchie/src/features/tracking/presentation/hub/widgets/track_editor.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _tracker = Fragment$TrackerDto(
  id: 1,
  name: 'MyAnimeList',
  icon: 'asset:assets/trackers/mal.png',
  isLoggedIn: true,
  isTokenExpired: false,
  supportsTrackDeletion: false,
  supportsPrivateTracking: true,
  supportsReadingDates: true,
  scores: const ['0', '7', '8'],
  statuses: [
    Fragment$TrackerDto$statuses(name: 'Reading', value: 1),
    Fragment$TrackerDto$statuses(name: 'Completed', value: 2),
  ],
);

final _kitsu = Fragment$TrackerDto(
  id: 2,
  name: 'Kitsu',
  icon: 'asset:assets/trackers/kitsu.png',
  isLoggedIn: true,
  isTokenExpired: false,
  supportsTrackDeletion: false,
  supportsPrivateTracking: false,
  supportsReadingDates: false,
  scores: const [],
  statuses: const [],
);

Fragment$TrackRecordDto _record(double chapter) => Fragment$TrackRecordDto(
  id: 7,
  trackerId: 1,
  remoteId: '42',
  title: 'Kaette Kudasai! Akutsu-san',
  remoteUrl: 'https://myanimelist.net/manga/42',
  status: 1,
  lastChapterRead: chapter,
  totalChapters: 50,
  score: 8,
  displayScore: '8',
  startDate: DateTime(2024, 3, 12).millisecondsSinceEpoch.toString(),
  finishDate: '0',
  private: true,
);

ChapterDto _chapter(int number, {required bool read}) => Fragment$ChapterDto(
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
  _Chapters(this.chapters);
  final List<ChapterDto> chapters;
  @override
  Future<List<ChapterDto>?> build({required int mangaId}) async => chapters;
}

/// Keeps what was sent, and answers with it as the tracker would.
class _Repo extends TrackerRepository {
  _Repo()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );

  final sent = <double>[];
  double chapter = 12;

  @override
  Future<void> update({
    required int recordId,
    int? status,
    String? scoreString,
    double? lastChapterRead,
    String? startDate,
    String? finishDate,
    bool? private,
  }) async {
    if (lastChapterRead == null) return;
    sent.add(lastChapterRead);
    chapter = lastChapterRead;
  }
}

void main() {
  late _Repo repo;
  late ValueNotifier<bool> open;

  Future<void> pump(WidgetTester tester, {int readHere = 0}) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    repo = _Repo();
    open = ValueNotifier(true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          trackerRepositoryProvider.overrideWithValue(repo),
          trackersProvider.overrideWith((ref) async => [_tracker, _kitsu]),
          mangaTrackRecordsProvider(
            mangaId: 1,
          ).overrideWith((ref) async => [_record(repo.chapter)]),
          mangaChapterListProvider(mangaId: 1).overrideWith(
            () => _Chapters([
              for (var i = 1; i <= 20; i++) _chapter(i, read: i <= readHere),
            ]),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: open,
              builder: (_, open, _) => open
                  ? const TrackSheetContent(mangaId: 1)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder chapter(String text) => find.text(text, findRichText: true);

  testWidgets('a bound tracker shows every detail on its card', (tester) async {
    await pump(tester);
    expect(find.text('MyAnimeList'), findsOneWidget);
    expect(find.text('Kaette Kudasai! Akutsu-san'), findsOneWidget);
    expect(find.byIcon(FluentIcons.lock_closed_16_regular), findsOneWidget);
    expect(chapter('12  / 50'), findsOneWidget);
    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('Mar 12, 2024'), findsOneWidget);
    // Kitsu is signed in but not bound: offered under Add tracking.
    expect(find.text('Add tracking'), findsOneWidget);
    expect(find.text('Kitsu'), findsOneWidget);
    // Nothing read further here: no nudge.
    expect(find.textContaining('Kuchie is at'), findsNothing);
  });

  testWidgets('− and + show at once and reach the tracker once', (
    tester,
  ) async {
    await pump(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('+1'));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(chapter('15  / 50'), findsOneWidget);
    expect(repo.sent, isEmpty);

    await tester.pump(trackChapterSettle);
    await tester.pumpAndSettle();
    expect(repo.sent, [15]);
    expect(chapter('15  / 50'), findsOneWidget);

    await tester.tap(find.byTooltip('−1'));
    await tester.pump(trackChapterSettle);
    await tester.pumpAndSettle();
    expect(repo.sent, [15, 14]);
  });

  testWidgets('closing the sheet before the taps settle still sends them', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('+1'));
    await tester.pump();
    open.value = false;
    await tester.pumpAndSettle();
    expect(repo.sent, [13]);
  });

  testWidgets('read further in Kuchie: one tap brings the tracker level', (
    tester,
  ) async {
    await pump(tester, readHere: 15);
    expect(find.text('Kuchie is at chapter 15'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(repo.sent, [15]);
    expect(find.textContaining('Kuchie is at'), findsNothing);
  });
}
