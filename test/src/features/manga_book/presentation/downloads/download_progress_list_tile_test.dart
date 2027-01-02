// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/account/data/graphql/__generated__/account.graphql.dart';
import 'package:kuchie/src/features/account/domain/account_access.dart';
import 'package:kuchie/src/features/manga_book/domain/downloads/downloads_model.dart';
import 'package:kuchie/src/features/manga_book/domain/downloads/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/domain/downloads_queue/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/controller/downloads_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/downloads_screen.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/widgets/download_progress_list_tile.dart';
import 'package:kuchie/src/features/manga_book/presentation/downloads/widgets/server_downloads_body.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/graphql/__generated__/schema.graphql.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../helpers/legacy_account_access.dart';

DownloadDto _download({
  required DownloadState state,
  int chapterId = 1,
  int mangaId = 1,
  String mangaTitle = 'Test Manga',
  bool inLibrary = true,
  String? sourceId,
  double progress = 0,
  int pageCount = 20,
  int tries = 0,
}) => Fragment$DownloadDto(
  chapter: Fragment$DownloadDto$chapter(
    id: chapterId,
    name: 'Chapter $chapterId',
    sourceOrder: 1,
    pageCount: pageCount,
    user: Fragment$DownloadDto$chapter$user(isDownloaded: false),
  ),
  manga: Fragment$DownloadDto$manga(
    id: mangaId,
    title: mangaTitle,
    user: Fragment$DownloadDto$manga$user(
      downloadCount: 0,
      inLibrary: inLibrary,
    ),
    source: sourceId == null
        ? null
        : Fragment$DownloadDto$manga$source(id: sourceId),
  ),
  progress: progress,
  state: state,
  tries: tries,
  position: 0,
);

Future<void> _pump(WidgetTester tester, DownloadDto download) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
        downloadsFromIdProvider(1).overrideWithValue(download),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DownloadProgressListTile(
            chapterId: 1,
            toast: null,
            index: 0,
            downloadsCount: 1,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _openDesktopMenu(WidgetTester tester, Finder row) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(row));
  await tester.pump();
  final l10n = AppLocalizations.of(tester.element(row))!;
  await tester.tap(find.byTooltip(l10n.more));
  await mouse.removePointer();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('each row state renders its label, progress and menu action', (
    tester,
  ) async {
    AppLocalizations l10nFor() => AppLocalizations.of(
      tester.element(find.byType(DownloadProgressListTile)),
    )!;

    await _pump(tester, _download(state: DownloadState.QUEUED));
    var l10n = l10nFor();
    expect(find.text(l10n.queued), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _openDesktopMenu(tester, find.byType(DownloadProgressListTile));
    expect(find.text(l10n.retry), findsNothing);
    expect(find.text(l10n.cancel), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      _download(
        state: DownloadState.DOWNLOADING,
        progress: 0.96,
        pageCount: 25,
      ),
    );
    l10n = l10nFor();
    expect(find.textContaining('24/25'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await _openDesktopMenu(tester, find.byType(DownloadProgressListTile));
    expect(find.text(l10n.retry), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, _download(state: DownloadState.ERROR, tries: 3));
    l10n = l10nFor();
    expect(find.text(l10n.sourceRemoved), findsOneWidget);
    expect(find.textContaining('Error'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _openDesktopMenu(tester, find.byType(DownloadProgressListTile));
    expect(find.text(l10n.retry), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      _download(state: DownloadState.ERROR, tries: 3, sourceId: '1'),
    );
    l10n = l10nFor();
    expect(find.textContaining('Error'), findsOneWidget);
    expect(find.text(l10n.sourceRemoved), findsNothing);
  });

  group('only my downloads', () {
    Future<void> pumpBody(
      WidgetTester tester,
      AccountAccess access, {
      int each = 1,
    }) async {
      final mine = [for (var i = 0; i < each; i++) 2 * i + 1];
      final foreign = [for (final id in mine) id + 1];
      final all = [for (var id = 1; id <= 2 * each; id++) id];
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      final manageAll =
          access.canManageUsers ||
          access.capability == AccountCapability.unsupported;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settledAccountAccessProvider.overrideWithValue(access),
            sharedPreferencesProvider.overrideWithValue(prefs),
            downloadsVisibilityProvider.overrideWithValue((
              manageAll: manageAll,
              mineIds: mine,
              visibleIds: manageAll ? all : mine,
            )),
            for (final id in mine)
              downloadsFromIdProvider(id).overrideWithValue(
                _download(
                  state: DownloadState.QUEUED,
                  chapterId: id,
                  mangaId: 10,
                  mangaTitle: 'Mine Manga',
                ),
              ),
            for (final id in foreign)
              downloadsFromIdProvider(id).overrideWithValue(
                _download(
                  state: DownloadState.QUEUED,
                  chapterId: id,
                  mangaId: 20,
                  mangaTitle: 'Foreign Manga',
                  inLibrary: false,
                ),
              ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ServerDownloadsBody(
                downloadsChapterIds: all,
                queueStatus: AsyncValue.data(
                  Fragment$DownloadStatusDto(
                    state: DownloaderState.STOPPED,
                    queue: const [],
                  ),
                ),
                toast: null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final size in const [Size(390, 844), Size(1024, 1366)]) {
      testWidgets('a queue of 2000 builds only the rows in sight at $size', (
        tester,
      ) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpBody(tester, legacyAccountAccess, each: 1000);
        final rows = find.byType(DownloadProgressListTile, skipOffstage: false);
        expect(rows, findsAtLeast(5));
        expect(rows.evaluate().length, lessThan(60));

        // The rows of other accounts follow at the very end.
        final list = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        list.position.jumpTo(list.position.maxScrollExtent);
        await tester.pumpAndSettle();
        list.position.jumpTo(list.position.maxScrollExtent);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('(1000)'));
        await tester.pumpAndSettle();
        list.position.jumpTo(list.position.pixels + 400);
        await tester.pumpAndSettle();
        expect(find.text('Foreign Manga'), findsAtLeast(3));
        expect(rows.evaluate().length, lessThan(60));
      });
    }

    AppLocalizations l10nOf(WidgetTester tester) =>
        AppLocalizations.of(tester.element(find.byType(ServerDownloadsBody)))!;

    testWidgets('a picked row is coloured inside the list only', (
      tester,
    ) async {
      await pumpBody(tester, legacyAccountAccess);
      // A row's colour goes on the nearest Material above it. On the page's
      // own it showed behind the bar on top while the rows scrolled there.
      final paper = find
          .ancestor(
            of: find.byType(DownloadProgressListTile).first,
            matching: find.byType(Material),
          )
          .first;
      expect(
        find.ancestor(of: paper, matching: find.byType(ServerDownloadsBody)),
        findsOneWidget,
      );
      expect(tester.widget<Material>(paper).clipBehavior, Clip.hardEdge);
    });

    testWidgets('managers see the toggle and foreign items stay grouped', (
      tester,
    ) async {
      await pumpBody(tester, legacyAccountAccess);
      final l10n = l10nOf(tester);

      expect(find.text('Mine Manga'), findsOneWidget);
      expect(find.text('Foreign Manga'), findsNothing);
      expect(find.text('${l10n.notInYourLibrary} (1)'), findsOneWidget);
      expect(find.text(l10n.onlyMyDownloads), findsOneWidget);

      await tester.tap(find.text('${l10n.notInYourLibrary} (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Foreign Manga'), findsOneWidget);

      await _openDesktopMenu(
        tester,
        find.byType(DownloadProgressListTile).last,
      );
      expect(find.text(l10n.cancel), findsOneWidget);
      expect(find.text(l10n.cancelAllForThisSeries), findsOneWidget);
    });

    testWidgets('non-admins get the filtered view without a toggle', (
      tester,
    ) async {
      await pumpBody(
        tester,
        AccountAccess(
          capability: AccountCapability.supported,
          user: Fragment$AccountDto(
            id: 2,
            username: 'reader',
            permissions: const [],
            roles: const [Enum$UserRole.USER],
          ),
        ),
      );
      final l10n = l10nOf(tester);

      expect(find.text(l10n.onlyMyDownloads), findsNothing);
      expect(find.text('Mine Manga'), findsOneWidget);
      expect(find.text('Foreign Manga'), findsNothing);
      expect(find.textContaining(l10n.notInYourLibrary), findsNothing);
      expect(find.text(l10n.unknownSource), findsOneWidget);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text(l10n.downloadsQueue),
            matching: find.byType(Row),
          ),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text(l10n.unknownSource),
            matching: find.byType(Row),
          ),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('regulars get no queue actions without visible items', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      final status = Fragment$DownloadStatusDto(
        state: DownloaderState.STOPPED,
        queue: [
          _download(
            state: DownloadState.ERROR,
            chapterId: 2,
            mangaId: 20,
            mangaTitle: 'Foreign Manga',
            inLibrary: false,
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settledAccountAccessProvider.overrideWithValue(
              AccountAccess(
                capability: AccountCapability.supported,
                user: Fragment$AccountDto(
                  id: 2,
                  username: 'reader',
                  permissions: const [],
                  roles: const [Enum$UserRole.USER],
                ),
              ),
            ),
            sharedPreferencesProvider.overrideWithValue(prefs),
            downloadStatusProvider.overrideWith((ref) => Future.value(status)),
            downloadUpdatesProvider.overrideWith(
              (ref) => const Stream<DownloadUpdatesDto?>.empty(),
            ),
            offlineEnabledProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: DownloadsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DownloadsScreen)),
      )!;

      expect(find.byTooltip(l10n.retryAll), findsNothing);
      expect(find.byIcon(FluentIcons.delete_dismiss_24_regular), findsNothing);
      // Without the download permission the Resume button stays disabled.
      final resume = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(l10n.resume),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(resume.onPressed, isNull);
      expect(find.text(l10n.noDownloads), findsOneWidget);
    });
  });
}
