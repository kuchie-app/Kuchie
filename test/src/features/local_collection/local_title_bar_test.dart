import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/local_collection/data/local_collection_services.dart';
import 'package:kuchie/src/features/local_collection/data/local_download_queue.dart';
import 'package:kuchie/src/features/local_collection/presentation/local_mode_screens.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/widgets/desktop/desktop_page_frame.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/local_collection_fakes.dart';

/// Downloads and More kept a bar of their own under the wide screens' bar,
/// which stood empty above it.
void main() {
  Future<LocalCollectionServices> open(
    WidgetTester tester,
    Size size,
    Widget page,
  ) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final directory = Directory.systemTemp.createTempSync('title-bar');
    addTearDown(() => directory.deleteSync(recursive: true));
    final services = fakeLocalCollectionServices(directory);
    final router = GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) => Scaffold(
            body: Column(
              children: [
                if (showsMergedTopBar(context)) const DesktopTopBar(),
                Expanded(
                  child: DesktopPageFrame(wrapsNavigator: true, child: child),
                ),
              ],
            ),
          ),
          routes: [GoRoute(path: '/', builder: (context, state) => page)],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          ...localCollectionOverrides(services),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return services;
  }

  Finder inBar(Finder finder) =>
      find.descendant(of: find.byType(DesktopTopBar), matching: finder);

  final platforms = TargetPlatformVariant({
    TargetPlatform.iOS,
    TargetPlatform.android,
  });

  // An iPad or tablet, an open iPhone Duo upright and on its side.
  for (final size in const [Size(834, 1194), Size(669, 951), Size(951, 669)]) {
    final at = '${size.width.round()}x${size.height.round()}';
    testWidgets('$at: Downloads has its title and buttons in the bar', (
      tester,
    ) async {
      final services = await open(tester, size, const LocalDownloadsScreen());
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Downloads'), findsOneWidget);
      expect(inBar(find.text('Downloads')), findsOneWidget);
      final settings = inBar(find.byIcon(FluentIcons.settings_24_regular));
      expect(settings, findsOneWidget);
      expect(size.width - tester.getRect(settings).right, greaterThan(12));
      final bar = tester.getRect(find.byType(DesktopTopBar));
      expect(
        tester.getTopLeft(find.text('Recently Downloaded')).dy - bar.bottom,
        lessThan(size.height / 3),
      );

      // The queue can fill while the page is open.
      final clear = inBar(find.byIcon(FluentIcons.delete_24_regular));
      expect(clear, findsNothing);
      services.downloads.value = const [
        LocalDownload(
          LocalDownloadRequest(
            seriesId: 's',
            title: 'Night Ferry',
            chapterId: 'c',
            chapterTitle: 'Chapter 1',
            pages: [],
          ),
          LocalDownloadState.paused,
        ),
      ];
      await tester.pump();
      expect(clear, findsOneWidget);
      services.downloads.value = const [];
      await tester.pump();
      expect(clear, findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: platforms);

    testWidgets('$at: More has its title in the bar, the list right under it', (
      tester,
    ) async {
      await open(tester, size, const LocalMoreScreen());
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('More'), findsOneWidget);
      expect(inBar(find.text('More')), findsOneWidget);
      final gap =
          tester.getTopLeft(find.byType(SettingsGroupCard).first).dy -
          tester.getRect(find.byType(DesktopTopBar)).bottom;
      expect(gap, inInclusiveRange(0, 32));
      expect(tester.takeException(), isNull);
    }, variant: platforms);
  }

  Finder inAppBar(Finder finder) =>
      find.descendant(of: find.byType(AppBar), matching: finder);

  testWidgets('a phone keeps the bar of Downloads', (tester) async {
    await open(tester, const Size(402, 874), const LocalDownloadsScreen());
    expect(find.byType(DesktopTopBar), findsNothing);
    expect(inAppBar(find.text('Downloads')), findsOneWidget);
    expect(
      inAppBar(find.byIcon(FluentIcons.settings_24_regular)),
      findsOneWidget,
    );
  }, variant: platforms);

  testWidgets('a phone keeps the bar of More', (tester) async {
    await open(tester, const Size(402, 874), const LocalMoreScreen());
    expect(find.byType(DesktopTopBar), findsNothing);
    expect(inAppBar(find.text('More')), findsOneWidget);
  }, variant: platforms);
}
