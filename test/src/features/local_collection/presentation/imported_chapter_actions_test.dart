import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/account/data/account_providers.dart';
import 'package:kuchie/src/features/local_collection/data/local_library_bridge.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/chapter_model.dart';
import 'package:kuchie/src/features/manga_book/domain/chapter/graphql/__generated__/fragment.graphql.dart';
import 'package:kuchie/src/features/manga_book/widgets/chapter_actions/multi_chapters_actions_bottom_app_bar.dart';
import 'package:kuchie/src/features/offline/data/offline_repository.dart';
import 'package:kuchie/src/features/sync/controller/save_to_iphone.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/legacy_account_access.dart';

ChapterDto _chapter(int id, {required int mangaId}) => ChapterDto(
  chapterNumber: 1,
  fetchedAt: '0',
  id: id,
  mangaId: mangaId,
  name: 'Chapter',
  pageCount: 10,
  sourceOrder: 1,
  uploadDate: '0',
  url: '/c',
  meta: const [],
  user: Fragment$ChapterDto$user(
    isBookmarked: false,
    isDownloaded: true,
    isRead: false,
    lastPageRead: 0,
    lastReadAt: '0',
  ),
);

/// Server mode: what the bar offers for picked chapters.
void main() {
  Future<SelectionActionBar> open(
    WidgetTester tester,
    List<ChapterDto> chapters,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final picked = ValueNotifier({
      for (final chapter in chapters) chapter.id: chapter,
    });
    addTearDown(picked.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          localLibraryActiveProvider.overrideWithValue(false),
          settledAccountAccessProvider.overrideWithValue(legacyAccountAccess),
          offlineEnabledProvider.overrideWithValue(false),
          saveToIphoneAvailableProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MultiChaptersActionsBottomAppBar(
            selectedChapters: picked,
            afterOptionSelected: () async {},
            onSelectAll: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    return tester.widget(find.byType(SelectionActionBar));
  }

  bool downloads(SelectionActionBar bar) =>
      bar.actions.singleWhere((a) => a.id == 'selection-download').onPressed !=
      null;

  final file = localLibraryId('file');
  final files = [
    _chapter(localChapterNumber('file', '1'), mangaId: file),
    _chapter(localChapterNumber('file', '2'), mangaId: file),
  ];
  final served = [_chapter(1, mangaId: 7), _chapter(2, mangaId: 7)];

  testWidgets('imported files go from this device, with nothing to download', (
    tester,
  ) async {
    expect(downloads(await open(tester, files)), isFalse);
    expect(find.text('Remove from device'), findsOneWidget);
    expect(find.textContaining('server'), findsNothing);
    expect(find.textContaining('Save to'), findsNothing);
  });

  testWidgets("a server's chapters keep their actions", (tester) async {
    expect(downloads(await open(tester, served)), isTrue);
    expect(find.textContaining('Delete from server'), findsOneWidget);
    expect(find.textContaining('Save to'), findsOneWidget);
  });
}
