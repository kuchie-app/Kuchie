import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/db_keys.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/library/presentation/library/widgets/library_manga_badges.dart';
import 'package:kuchie/src/features/settings/presentation/library/widgets/library_display/library_display_settings.dart';
import 'package:kuchie/src/features/settings/widgets/settings_group_card/settings_group_card.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/motion/motion_tier.dart';
import 'package:kuchie/src/widgets/compact_switch.dart';
import 'package:kuchie/src/widgets/manga_cover/providers/manga_cover_providers.dart';
import 'package:kuchie/src/widgets/manga_cover/widgets/continue_reading_button.dart';
import 'package:kuchie/src/widgets/manga_cover/widgets/manga_badges.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every badge on, or every badge off.
Map<String, Object> _all(bool on) => {
  DBKeys.unreadBadgeMode.name:
      (on ? UnreadBadgeMode.count : UnreadBadgeMode.hidden).index,
  for (final key in [
    DBKeys.downloadedBadge,
    DBKeys.onDeviceBadge,
    DBKeys.readProgressBar,
    DBKeys.showContinueReadingButton,
    DBKeys.sourcesBadge,
    DBKeys.sourceBadge,
    DBKeys.languageBadge,
  ])
    key.name: on,
};

void main() {
  late SharedPreferences prefs;

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Map<String, Object> saved = const {},
    TargetPlatform platform = TargetPlatform.iOS,
    Size size = const Size(400, 1400),
    double textScale = 1,
    bool server = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(saved);
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          onDeviceBadgeMeaningfulProvider.overrideWithValue(server),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: MotionTierScope(tier: MotionTier.off, child: child!),
          ),
          home: Scaffold(body: ListView(children: [child])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Map<String, Object> saved = const {},
    TargetPlatform platform = TargetPlatform.iOS,
    Size size = const Size(400, 1400),
    double textScale = 1,
    bool server = true,
  }) async {
    await pump(
      tester,
      SettingsGroupCard(children: libraryDisplayTiles(DisplayMode.grid)),
      saved: saved,
      platform: platform,
      size: size,
      textScale: textScale,
      server: server,
    );
    await tester.tap(find.text('Badges'));
    await tester.pumpAndSettle();
  }

  /// What the badge list offers, in order.
  List<String> choices(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.byType(LibraryMangaBadges),
        matching: find.byType(Text),
      ),
    ))
      if (text.data case final data? when data != 'Badges') data,
  ];

  Finder onCover(BadgeSide side) => find.byWidgetPredicate(
    (widget) => widget is MangaBadgeSamples && widget.side == side,
  );

  for (final server in [true, false]) {
    testWidgets('the settings offer what the Library panel offers '
        '(${server ? 'with' : 'without'} a server)', (tester) async {
      await pump(tester, const LibraryMangaBadges(), server: server);
      final inLibrary = choices(tester);
      expect(
        inLibrary,
        containsAll([
          'Unread badge',
          'Downloaded',
          'Read progress bar',
          'Continue reading button',
          'Number of sources',
          'Source icon',
          'Language',
          'Badge layout',
        ]),
      );
      expect(inLibrary.contains('On device'), server);

      for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
        await open(tester, platform: platform, server: server);
        expect(choices(tester).toSet(), inLibrary.toSet(), reason: '$platform');
        expect(
          find.descendant(
            of: find.byType(LibraryMangaBadges),
            matching: find.byType(CompactSwitch),
          ),
          findsNWidgets(server ? 7 : 6),
        );
      }
    });
  }

  testWidgets('the preview cover and badges are at their real size', (
    tester,
  ) async {
    await open(tester, saved: {DBKeys.sourcesBadge.name: true});
    final samples = onCover(BadgeSide.left);
    final cover = tester.getRect(
      find.ancestor(of: samples, matching: find.byType(Container)).first,
    );
    expect(cover.size, const Size(150, 225));
    // Not blown up: as drawn on screen, a strip is the library's 20pt.
    final drawn = tester.getRect(samples);
    expect(drawn.height, 20);
    expect(drawn.topLeft - cover.topLeft, kCoverBadgeInsets.topLeft);
    // Three badges take about half the cover, not its whole top.
    expect(drawn.width, lessThan(cover.width * .7));
  });

  testWidgets('the cover shows each choice, where the layout puts it', (
    tester,
  ) async {
    await open(tester, saved: _all(false));
    expect(onCover(BadgeSide.left), findsNothing);
    expect(onCover(BadgeSide.right), findsNothing);
    expect(find.byType(ContinueReadingButton), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    for (final title in [
      'Language',
      'Continue reading button',
      'Read progress bar',
    ]) {
      await tester.tap(find.widgetWithText(ListTile, title));
      await tester.pumpAndSettle();
    }
    expect(prefs.getBool(DBKeys.languageBadge.name), isTrue);
    expect(onCover(BadgeSide.left), findsNothing);
    expect(onCover(BadgeSide.right), findsOneWidget);
    expect(find.byType(ContinueReadingButton), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    // The language is the fifth row of the layout.
    await tester.tap(find.byTooltip('Move to left corner').at(1));
    await tester.pumpAndSettle();
    expect(onCover(BadgeSide.left), findsOneWidget);
    expect(onCover(BadgeSide.right), findsNothing);
  });

  for (final (size, textScale) in [
    (const Size(400, 1400), 1.0),
    (const Size(320, 2600), 2.0),
  ]) {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('all badges fit at ${size.width.round()} pt, text $textScale '
          '(${platform.name})', (tester) async {
        for (final on in [true, false]) {
          await open(
            tester,
            saved: _all(on),
            platform: platform,
            size: size,
            textScale: textScale,
          );
          expect(tester.takeException(), isNull);
        }
        await open(
          tester,
          saved: _all(true),
          platform: platform,
          size: size,
          textScale: textScale,
        );
        if (platform != TargetPlatform.iOS) return;
        final left = tester.getRect(onCover(BadgeSide.left));
        final right = tester.getRect(onCover(BadgeSide.right));
        expect(left.right, lessThanOrEqualTo(right.left));
        expect(left.height, moreOrLessEquals(right.height, epsilon: .1));
      });
    }
  }
}
