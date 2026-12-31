// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/page_sharpness.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/page_sharpness_line.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/sharpened_image_provider.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/page_sharpen/page_sharpen_tile.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/l10n/local_text.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_capability.dart';
import 'package:kuchie/src/widgets/ios/ios_settings_group_scope.dart';
import 'package:kuchie/src/widgets/popup_widgets/radio_list_popup.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    pageSharpness.clear();
  });

  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: child)),
      ),
    ),
  );

  void choose(PageSharpen level) =>
      container.read(pageSharpenKeyProvider.notifier).update(level);

  /// Lets the timers of what was read or shown run out.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> report(
    WidgetTester tester,
    SharpenStage stage,
    PageSharpen level, {
    String page = 'a',
  }) async {
    pageSharpness.report(page, stage, level);
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the choices start with how the page on screen came out', (
    tester,
  ) async {
    choose(PageSharpen.auto);
    await show(
      tester,
      RadioListPopup<PageSharpen>(
        title: 'Sharpen pages',
        header: const PageSharpnessLine(page: 'a'),
        optionList: PageSharpen.choices,
        value: PageSharpen.auto,
        getOptionTitle: (level) => level.name,
        onChange: (_) {},
      ),
    );
    final line = find.textContaining('This page: ');
    // Not read yet.
    expect(line, findsNothing);
    await report(tester, SharpenStage.asIs, PageSharpen.off);
    expect(find.text('This page: Already sharp'), findsOneWidget);
    expect(
      tester.getBottomLeft(line).dy,
      lessThan(
        tester.getTopLeft(find.byType(RadioListTile<PageSharpen>).first).dy,
      ),
    );

    choose(PageSharpen.high);
    await tester.pump();
    expect(find.text('This page: Sharpening…'), findsOneWidget);
    await report(tester, SharpenStage.sharpened, PageSharpen.high);
    expect(find.text('This page: High'), findsOneWidget);
    // Another page says nothing about this one.
    await report(tester, SharpenStage.asIs, PageSharpen.high, page: 'b');
    expect(find.text('This page: High'), findsOneWidget);

    choose(PageSharpen.medium);
    await report(tester, SharpenStage.notPossible, PageSharpen.medium);
    expect(find.text('This page: Too large to sharpen'), findsOneWidget);
    choose(PageSharpen.off);
    await tester.pump();
    expect(line, findsNothing);
    await end(tester);
  });

  for (final glass in [true, false]) {
    testWidgets('on an iPhone on its side every level is in sight, '
        '${glass ? 'with' : 'without'} glass', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      choose(PageSharpen.high);
      Future<Rect> list(Size window) async {
        tester.view.physicalSize = window;
        await show(
          tester,
          AppleGlassScope(
            available: glass,
            child: Padding(
              // The home indicator's room.
              padding: const EdgeInsets.only(bottom: 21),
              child: RadioListPopup<PageSharpen>(
                title: 'Sharpen pages',
                header: const PageSharpnessLine(page: 'a'),
                optionList: PageSharpen.choices,
                value: PageSharpen.high,
                getOptionTitle: (level) => level.name,
                onChange: (_) {},
              ),
            ),
          ),
        );
        await report(tester, SharpenStage.sharpened, PageSharpen.high);
        expect(tester.takeException(), isNull);
        return tester.getRect(find.byType(RadioList<PageSharpen>));
      }

      double row() =>
          tester.getSize(find.byType(RadioListTile<PageSharpen>).first).height;

      for (final window in const [
        Size(932, 430),
        Size(874, 402),
        Size(844, 390),
        Size(812, 375),
      ]) {
        final seen = await list(window);
        for (final level in PageSharpen.choices) {
          final name = tester.getRect(find.text(level.name));
          expect(name.top, greaterThanOrEqualTo(seen.top), reason: '$window');
          expect(
            name.bottom,
            lessThanOrEqualTo(seen.bottom),
            reason: '$window',
          );
        }
        expect(
          tester.getCenter(find.text('This page: High')).dy,
          tester.getCenter(find.text('Cancel')).dy,
        );
      }
      // Upright the rows are as they are in every other list.
      await list(const Size(402, 874));
      expect(row(), glass ? 48 : 56);
      await end(tester);
    });
  }

  test('the line is translated with its value', () {
    expect(
      translateLocalText(const Locale('ja'), 'This page: 高', 'Halaman ini: 高'),
      'このページ: 高',
    );
    expect(
      translateLocalText(
        const Locale('de'),
        'While reading, tap Seiten schärfen to see the level of the page on '
            'screen.',
        'Saat membaca, ketuk Seiten schärfen untuk melihat level halaman yang '
            'tampil.',
      ),
      'Tippe beim Lesen auf Seiten schärfen, um die Stufe der angezeigten '
      'Seite zu sehen.',
    );
  });

  testWidgets('nothing about it lies over the page', (tester) async {
    choose(PageSharpen.high);
    final bars = ValueNotifier(false);
    addTearDown(bars.dispose);
    await show(
      tester,
      ReaderChromeLayout(
        currentIndex: 0,
        pageCount: 18,
        visibility: bars,
        showSideSeekBar: false,
        onChanged: (_) {},
        onPreviousChapter: null,
        onNextChapter: null,
        topBar: (_) => const SizedBox(height: 50),
        bottomBar: (_) => const SizedBox(height: 90),
      ),
    );
    await report(tester, SharpenStage.sharpened, PageSharpen.high);
    await tester.pumpAndSettle();
    List<String?> texts() => [
      for (final text in tester.widgetList<Text>(find.byType(Text))) text.data,
    ];
    expect(texts(), ['1 / 18']);
    expect(find.byType(Icon), findsNothing);
    bars.value = true;
    await tester.pumpAndSettle();
    expect(texts(), isEmpty);
    await end(tester);
  });

  group('the setting', () {
    List<String> labels(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(PageSharpenSample),
          matching: find.byType(Text),
        ),
      ))
        text.data!,
    ];
    List<double> amounts(WidgetTester tester) => [
      for (final image in tester.widgetList<Image>(
        find.descendant(
          of: find.byType(PageSharpenSample),
          matching: find.byType(Image),
        ),
      ))
        switch (image.image) {
          SharpenedImageProvider(:final amount) => amount,
          _ => 0,
        },
    ];

    /// Which part of the picture each piece shows.
    List<AlignmentGeometry> parts(WidgetTester tester) => [
      for (final box in tester.widgetList<OverflowBox>(
        find.descendant(
          of: find.byType(PageSharpenSample),
          matching: find.byType(OverflowBox),
        ),
      ))
        box.alignment,
    ];
    void expectExplained() {
      for (final text in [
        'Makes blurry pages crisper',
        'While reading, tap Sharpen pages',
      ]) {
        // It may be under the edge of a low screen.
        expect(find.textContaining(text, skipOffstage: false), findsOneWidget);
      }
    }

    testWidgets('on iPhone its page stays open while levels are tried', (
      tester,
    ) async {
      choose(PageSharpen.off);
      await show(
        tester,
        const IOSSettingsGroupScope(child: Material(child: PageSharpenTile())),
      );
      expect(find.byType(PageSharpenSample), findsNothing);
      await tester.tap(find.text('Sharpen pages'));
      await tester.pumpAndSettle();
      expect(labels(tester), ['Off']);
      expect(amounts(tester), [0]);
      expect(parts(tester), [AlignmentDirectional.center]);
      expectExplained();

      for (final level in [
        PageSharpen.low,
        PageSharpen.medium,
        PageSharpen.high,
      ]) {
        final name = level.name[0].toUpperCase() + level.name.substring(1);
        await tester.tap(find.text(name).last);
        await tester.pump();
        expect(container.read(pageSharpenKeyProvider), level);
        expect(labels(tester), ['Off', name]);
        expect(amounts(tester), [0, level.amount]);
        expect(parts(tester), [
          AlignmentDirectional.centerStart,
          AlignmentDirectional.centerEnd,
        ]);
      }
      await tester.tap(find.text('Auto'));
      await tester.pump();
      expect(labels(tester), ['Small page · High', 'Clear page · Off']);
      expect(amounts(tester), [PageSharpen.high.amount, 0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('elsewhere the picture is under the choices', (tester) async {
      choose(PageSharpen.low);
      await show(tester, const PageSharpenTile());
      expect(find.byType(FilterChip), findsNWidgets(5));
      expect(labels(tester), ['Off', 'Low']);
      expectExplained();
      await end(tester);
    });
  });
}
