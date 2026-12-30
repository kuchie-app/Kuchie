// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/browse_center/presentation/extension/controller/extension_update_badge.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_bottom_controls.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_top_bar.dart';
import 'package:kuchie/src/features/offline/data/offline_nav_status.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_toolbar/reader_toolbar_prefs.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/navigation.dart';
import 'package:kuchie/src/widgets/desktop/desktop_top_bar.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_segments.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_toolbar.dart';
import 'package:kuchie/src/widgets/ios/scroll_under_scaffold.dart';
import 'package:kuchie/src/widgets/ios/side_bar.dart';
import 'package:kuchie/src/widgets/ios/side_fold.dart';
import 'package:kuchie/src/widgets/shell/detail_navigation_shell_screen.dart';
import 'package:kuchie/src/widgets/shell/nav_tabs_preference.dart';
import 'package:kuchie/src/widgets/shell/top_tabs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/iphone_duo.dart';

const _duo = [DuoPose.closed, DuoPose.closedTurned, DuoPose.open];

/// The strip of [pose], from the camera down.
Rect _strip(DuoPose pose) {
  final free = pose.free;
  return pose.safe.left > 0
      ? Rect.fromLTRB(0, 80, free.left, pose.size.height)
      : Rect.fromLTRB(free.right, 80, pose.size.width, pose.size.height);
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  bool glass = true,
}) async {
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform_views,
    (_) async => null,
  );
  SharedPreferences.setMockInitialValues(const {});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        downloadsPausedBadgeProvider.overrideWith((ref) => false),
        extensionUpdateBadgeCountProvider.overrideWith((ref) async => 3),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (_, child) => SideBarHost(
          child: AppleGlassScope(available: glass, child: child!),
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The toolbar as drawn, not the one asking the strip for its room.
Finder _button(String id) => find.byElementPredicate((element) {
  final widget = element.widget;
  if (widget is! AppleGlassToolbar ||
      !widget.actions.any((action) => action.id == id)) {
    return false;
  }
  var asks = false;
  element.visitChildren((child) => asks = child.widget is FoldingToolbar);
  return !asks;
});

Widget _page(String title, {VoidCallback? onSave}) => Builder(
  builder: (context) => ScrollUnderScaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        AppleGlassToolbar(
          joined: true,
          actions: [
            for (final id in ['search', 'filter'])
              AppleGlassToolbarAction(
                id: '$title-$id',
                symbol: 'plus',
                label: id,
                onPressed: () {},
                fallbackIcon: Icons.add,
              ),
          ],
        ),
        if (onSave != null)
          TextButton(onPressed: onSave, child: const Text('Reset')),
      ],
    ),
    body: Center(
      child: TextButton(
        onPressed: () => Navigator.of(
          context,
        ).push<void>(AppPageRoute(builder: (_) => _page('Second'))),
        child: Text('$title body'),
      ),
    ),
  ),
);

void main() {
  final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);

  test('only an iPhone Duo has the strip', () {
    EdgeInsets of(DuoPose pose) => EdgeInsets.fromLTRB(
      pose.safe.left,
      pose.safe.top,
      pose.safe.right,
      pose.safe.bottom,
    );
    for (final pose in DuoPose.values) {
      final bar = SideBar.measure(pose.size, of(pose));
      expect(bar != null, _duo.contains(pose), reason: pose.name);
      if (bar == null) continue;
      expect(bar.left, pose == DuoPose.closedTurned);
      expect(bar.width, 84);
      // Room for five tabs and two buttons.
      expect(pose.size.height - bar.top - bar.bottom, greaterThan(336));
    }
    for (final (size, padding) in [
      // iPhones upright and on their side, an SE, an iPad.
      (const Size(402, 874), const EdgeInsets.only(top: 62, bottom: 34)),
      (const Size(874, 402), const EdgeInsets.fromLTRB(62, 0, 62, 20)),
      (const Size(956, 440), const EdgeInsets.fromLTRB(62, 0, 62, 21)),
      (const Size(375, 667), const EdgeInsets.only(top: 20)),
      (const Size(667, 375), EdgeInsets.zero),
      (const Size(1180, 820), const EdgeInsets.only(top: 32, bottom: 20)),
    ]) {
      expect(SideBar.measure(size, padding), isNull, reason: '$size');
    }
  });

  testWidgets('an Android phone with its camera at one side has none', (
    tester,
  ) async {
    DuoPose.closed.apply(tester);
    SideBar? bar;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          bar = SideBar.maybeOf(context);
          return const SizedBox();
        },
      ),
    );
    expect(bar, isNull);
  });

  for (final glass in [true, false]) {
    testWidgets("a page's buttons go beside it, glass: $glass", (tester) async {
      DuoPose.closed.apply(tester);
      var saved = 0;
      await _pump(
        tester,
        PhonePageFrame(child: _page('First', onSave: () => saved++)),
        glass: glass,
      );
      for (final pose in [..._duo, DuoPose.openTurned, DuoPose.closed]) {
        pose.apply(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: pose.name);
        final tools = tester.getRect(_button('First-search'));
        // Words stay in the bar.
        final reset = tester.getRect(find.text('Reset'));
        expect(pose.free.expandToInclude(reset), pose.free);
        if (pose == DuoPose.openTurned) {
          expect(pose.free.expandToInclude(tools), pose.free);
          expect(tools.width, greaterThan(tools.height));
          continue;
        }
        final strip = _strip(pose);
        expect(strip.expandToInclude(tools), strip, reason: pose.name);
        expect(tools.height, 96, reason: pose.name);
        expect(tools.center.dx, moreOrLessEquals(strip.center.dx));
      }
      await tester.tap(find.text('Reset'));
      expect(saved, 1);
    }, variant: iOS);
  }

  testWidgets('a page opened on top brings its own, back above the rest', (
    tester,
  ) async {
    DuoPose.closed.apply(tester);
    await _pump(tester, PhonePageFrame(child: _page('First')));
    await tester.tap(find.text('First body'));
    await tester.pumpAndSettle();
    final back = tester.getRect(find.byType(BackButton));
    final tools = tester.getRect(_button('Second-search'));
    final strip = _strip(DuoPose.closed);
    expect(strip.expandToInclude(back), strip);
    expect(tools.top, greaterThanOrEqualTo(back.bottom));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('First body'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(_button('First-search'), findsOneWidget);
  }, variant: iOS);

  testWidgets("a button beside the page still knows the page's tabs", (
    tester,
  ) async {
    DuoPose.closed.apply(tester);
    int? open;
    await _pump(
      tester,
      Scaffold(
        body: SideFrame(
          child: DefaultTabController(
            length: 3,
            initialIndex: 2,
            child: SideControls(
              actions: [
                Builder(
                  builder: (context) => IconButton(
                    onPressed: () => open = DefaultTabController.maybeOf(
                      SideControls.pageOf(context),
                    )?.index,
                    icon: const Icon(Icons.shuffle),
                  ),
                ),
              ],
              builder: (_, _, _) => const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.shuffle));
    expect(open, 2);
  }, variant: iOS);

  testWidgets('tabs stand at the end, open and closed', (tester) async {
    final picked = <int>[];
    for (final pose in _duo) {
      pose.apply(tester);
      await _pump(
        tester,
        Scaffold(
          body: SideFrame(
            tabs: SideTabs(
              tabs: const [
                AppTab.library,
                AppTab.updates,
                AppTab.history,
                AppTab.browse,
                AppTab.more,
              ],
              selectedIndex: 0,
              onSelected: picked.add,
            ),
            child: _page('First'),
          ),
        ),
        glass: false,
      );
      final strip = _strip(pose);
      final tabs = tester.getRect(find.byType(AppleGlassSegments));
      expect(strip.expandToInclude(tabs), strip, reason: pose.name);
      // Five tabs of 44pt and the glass's edge.
      expect(tabs.height, 224);
      expect(
        tabs.top,
        greaterThanOrEqualTo(tester.getRect(_button('First-search')).bottom),
      );
      await tester.tapAt(tabs.topCenter + const Offset(0, 2 + 44 * 3 + 22));
      expect(picked.last, 3);
      expect(find.text('3'), findsOneWidget, reason: 'the extension updates');
    }
  }, variant: iOS);

  testWidgets('an open Duo shows its tabs beside the page, not above', (
    tester,
  ) async {
    DuoPose.open.apply(tester);
    await _pump(
      tester,
      const DetailNavigationShellScreen(child: Scaffold(body: Text('Page'))),
    );
    expect(find.byType(WideTopTabs), findsNothing);
    expect(find.byType(SideTabs), findsOneWidget);
    expect(tester.getSize(find.byType(AppleGlassSegments)).height, 288);
    // Turned, the camera is above the page and the tabs are as before.
    DuoPose.openTurned.apply(tester);
    await tester.pumpAndSettle();
    expect(find.byType(WideTopTabs), findsOneWidget);
    expect(find.byType(SideTabs), findsNothing);
  }, variant: iOS);

  testWidgets('the wide bar keeps its field and gives its icons away', (
    tester,
  ) async {
    DuoPose.open.apply(tester);
    var refreshed = 0;
    await _pump(
      tester,
      Scaffold(
        body: SideFrame(
          child: Column(
            children: [
              SizedBox(
                height: 64,
                child: desktopSearchSlotContent(
                  leading: detailBackButton(() {}),
                  search: const TextField(),
                  actions: [
                    const Text('Filter'),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: () => refreshed++,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                  spacedActionCount: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final free = DuoPose.open.free;
    final strip = _strip(DuoPose.open);
    for (final finder in [find.byType(TextField), find.text('Filter')]) {
      final rect = tester.getRect(finder);
      expect(free.expandToInclude(rect), free);
    }
    for (final finder in [_button('back'), find.byTooltip('Refresh')]) {
      final rect = tester.getRect(finder);
      expect(strip.expandToInclude(rect), strip);
    }
    await tester.tap(find.byTooltip('Refresh'));
    expect(refreshed, 1);
  }, variant: iOS);

  for (final glass in [true, false]) {
    testWidgets('buttons without room go in the page\'s "…" menu, '
        'glass: $glass', (tester) async {
      final pressed = <String>[];
      AppleGlassToolbarAction action(String id, String symbol) =>
          AppleGlassToolbarAction(
            id: id,
            symbol: symbol,
            label: id,
            onPressed: () => pressed.add(id),
            fallbackIcon: Icons.add,
          );
      DuoPose.closed.apply(tester);
      await _pump(
        tester,
        Scaffold(
          body: SideFrame(
            tabs: SideTabs(
              tabs: AppTab.values.take(5).toList(),
              selectedIndex: 0,
              onSelected: (_) {},
            ),
            child: SideControls(
              actions: [
                AppleGlassToolbar(
                  joined: true,
                  actions: [
                    action('filter', 'line.3.horizontal.decrease'),
                    action('search', 'magnifyingglass'),
                  ],
                ),
                AppleGlassToolbarButton(
                  id: 'more',
                  symbol: 'ellipsis',
                  label: 'more',
                  fallbackIcon: Icons.more_vert,
                  onPressed: null,
                  menu: [
                    AppleGlassToolbarMenuItem(
                      id: 'filter',
                      title: 'own item',
                      symbol: 'plus',
                      fallbackIcon: Icons.add,
                      onSelected: () => pressed.add('own'),
                    ),
                  ],
                ),
              ],
              builder: (_, _, _) => const SizedBox.expand(),
            ),
          ),
        ),
        glass: glass,
      );
      List<AppleGlassToolbarAction> shown() => [
        for (final bar in tester.widgetList<AppleGlassToolbar>(
          find.descendant(
            of: find.byType(FoldingToolbar),
            matching: find.byType(AppleGlassToolbar),
          ),
        ))
          ...bar.actions,
      ];
      expect(shown().map((action) => action.id), ['filter', 'search', 'more']);
      DuoPose.closedTurned.apply(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(shown().map((action) => action.id), ['search', 'more']);
      final menu = shown().last.menu;
      expect(menu.map((item) => item.title), ['filter', 'own item']);
      expect(menu.map((item) => item.id).toSet(), hasLength(2));
      menu.first.onSelected!();
      menu.last.onSelected!();
      expect(pressed, ['filter', 'own']);
      final strip = _strip(DuoPose.closedTurned);
      final tabs = tester.getRect(find.byType(AppleGlassSegments));
      expect(strip.expandToInclude(tabs), strip);
      expect(
        tester.getRect(_button('more')).bottom,
        lessThanOrEqualTo(tabs.top),
      );
      // Back upright they are all there again.
      DuoPose.closed.apply(tester);
      await tester.pumpAndSettle();
      expect(shown().map((action) => action.id), ['filter', 'search', 'more']);
    }, variant: iOS);
  }

  testWidgets('a page without a "…" gets one for what has no room', (
    tester,
  ) async {
    DuoPose.closedTurned.apply(tester);
    await _pump(
      tester,
      Scaffold(
        body: SideFrame(
          tabs: SideTabs(
            tabs: AppTab.values.take(5).toList(),
            selectedIndex: 0,
            onSelected: (_) {},
          ),
          child: SideControls(
            actions: [
              AppleGlassToolbar(
                joined: true,
                actions: [
                  for (final id in ['a', 'b', 'c'])
                    AppleGlassToolbarAction(
                      id: id,
                      symbol: 'plus',
                      label: id,
                      onPressed: id == 'c' ? null : () {},
                      fallbackIcon: Icons.add,
                    ),
                ],
              ),
            ],
            builder: (_, _, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    final shown = tester
        .widget<AppleGlassToolbar>(
          find.descendant(
            of: find.byType(FoldingToolbar),
            matching: find.byType(AppleGlassToolbar),
          ),
        )
        .actions;
    expect(shown.map((action) => action.symbol), ['plus', 'ellipsis']);
    expect(shown.last.menu.map((item) => item.enabled), [true, false]);
  }, variant: iOS);

  testWidgets("a page's own list is the only one its scrollbar follows", (
    tester,
  ) async {
    DuoPose.closed.apply(tester);
    late ScrollController page;
    await _pump(
      tester,
      PhonePageFrame(
        child: ScrollUnderScaffold(
          appBar: AppBar(
            title: const Text('List'),
            actions: [
              AppleGlassToolbar(
                joined: true,
                actions: [
                  AppleGlassToolbarAction(
                    id: 'list-filter',
                    symbol: 'plus',
                    label: 'filter',
                    onPressed: () {},
                    fallbackIcon: Icons.add,
                  ),
                ],
              ),
            ],
          ),
          body: Builder(
            builder: (context) {
              page = PrimaryScrollController.of(context);
              return Scrollbar(
                child: ListView(
                  children: [
                    for (var row = 0; row < 60; row++)
                      SizedBox(height: 50, child: Text('Row $row')),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    for (final pose in [..._duo, DuoPose.openTurned, DuoPose.closed]) {
      pose.apply(tester);
      await tester.pumpAndSettle();
      expect(page.positions, hasLength(1), reason: pose.name);
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: pose.name);
    }
    expect(page.offset, greaterThan(0));
  }, variant: iOS);

  testWidgets('more buttons than fit scroll, the tabs stay', (tester) async {
    DuoPose.closedTurned.apply(tester);
    await _pump(
      tester,
      Scaffold(
        body: SideFrame(
          tabs: const SizedBox(key: ValueKey('tabs'), width: 48, height: 240),
          child: SideControls(
            actions: [
              for (var i = 0; i < 6; i++)
                IconButton(
                  onPressed: () {},
                  tooltip: 'b$i',
                  icon: const Icon(Icons.add),
                ),
            ],
            builder: (_, _, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final tabs = tester.getRect(find.byKey(const ValueKey('tabs')));
    expect(tabs.bottom, lessThanOrEqualTo(466 - 34));
    await tester.drag(find.byTooltip('b0'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byTooltip('b5')).bottom,
      lessThanOrEqualTo(tabs.top),
    );
    expect(tester.getRect(find.byKey(const ValueKey('tabs'))), tabs);
  }, variant: iOS);

  for (final sideSeekBar in [true, false]) {
    testWidgets("the reader's buttons stand beside the page, seek bar at the "
        'side: $sideSeekBar', (tester) async {
      final visibility = ValueNotifier(true);
      addTearDown(visibility.dispose);
      var back = 0;
      DuoPose.closed.apply(tester);
      await _pump(
        tester,
        Scaffold(
          body: ReaderChromeLayout(
            currentIndex: 0,
            pageCount: 17,
            visibility: visibility,
            showSideSeekBar: sideSeekBar,
            onChanged: (_) {},
            onPreviousChapter: () {},
            onNextChapter: () {},
            topBar: (_) => FloatingReaderTopBar(
              chapterTitle: 'Chapter 12',
              onBack: () => back++,
              onOpenChapters: () {},
              menu: [
                AppleGlassToolbarMenuItem(
                  id: 'share',
                  title: 'Share',
                  symbol: 'square.and.arrow.up',
                  fallbackIcon: Icons.share,
                  onSelected: () {},
                ),
              ],
            ),
            bottomBar: (floating) => ReaderBottomDock(
              currentIndex: 0,
              pageCount: 17,
              floating: floating,
              seekBarAtSide: sideSeekBar,
              reverseSeekBar: false,
              onChanged: (_) {},
              layout: ReaderToolbarLayout({
                0: ReaderToolbarButton.bookmark,
                3: ReaderToolbarButton.chapters,
                5: ReaderToolbarButton.settings,
                if (!sideSeekBar) ...{
                  6: ReaderToolbarButton.previousChapter,
                  11: ReaderToolbarButton.nextChapter,
                },
              }, seekBar: sideSeekBar ? null : (start: 7, length: 4)),
              actionFor: (button) => AppleGlassToolbarAction(
                id: button.name,
                symbol: button.symbol,
                label: button.name,
                onPressed: () {},
                fallbackIcon: button.icon,
              ),
            ),
          ),
        ),
      );
      for (final pose in [..._duo, DuoPose.openTurned, DuoPose.closed]) {
        pose.apply(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: pose.name);
        final title = tester.getRect(_button('reader-chapter-picker'));
        expect(pose.free.expandToInclude(title), pose.free);
        final more = tester.getRect(_button('reader-more'));
        final tools = tester.getRect(_button('settings'));
        final leave = tester.getRect(_button('reader-back'));
        // Behind the clock, where the strip has one.
        final shade = find.byKey(const ValueKey('reader-clock-shade'));
        if (pose == DuoPose.closed || pose == DuoPose.open) {
          final rect = tester.getRect(shade);
          expect(rect.left, greaterThan(pose.free.right));
          expect(rect.right, lessThan(pose.size.width));
          expect(rect.bottom, lessThan(leave.top), reason: pose.name);
        } else {
          expect(shade, findsNothing, reason: pose.name);
        }
        if (pose == DuoPose.openTurned) {
          for (final rect in [more, tools, leave]) {
            expect(pose.free.expandToInclude(rect), pose.free);
          }
          continue;
        }
        final strip = _strip(pose);
        for (final rect in [more, tools, leave]) {
          expect(strip.expandToInclude(rect), strip, reason: pose.name);
        }
        expect(more.top, greaterThanOrEqualTo(leave.bottom));
        expect(tools.top, greaterThanOrEqualTo(more.bottom));
        expect(tools.height, 144);
        if (!sideSeekBar) {
          // The slider keeps a chapter button at each end.
          for (final id in ['previousChapter', 'nextChapter']) {
            final rect = tester.getRect(_button(id));
            expect(pose.free.expandToInclude(rect), pose.free);
          }
        }
      }
      // They come and go with the bars.
      visibility.value = false;
      await tester.pumpAndSettle();
      expect(_button('reader-back').hitTestable(), findsNothing);
      expect(back, 0);
    }, variant: iOS);
  }
}
