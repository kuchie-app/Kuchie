// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/page_sharpness.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/page_sharpness_sign.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/sharpen/sharpened_image_provider.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/page_sharpen/page_sharpen_tile.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/ios/ios_settings_group_scope.dart';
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

  testWidgets('the label says how the page on screen came out', (tester) async {
    choose(PageSharpen.auto);
    await show(tester, const PageSharpnessLabel(page: 'a', dark: true));
    Future<void> settle() => tester.pump(const Duration(milliseconds: 250));
    // Not read yet.
    expect(find.byType(Text), findsNothing);
    await report(tester, SharpenStage.asIs, PageSharpen.off);
    await settle();
    expect(find.text('Already sharp'), findsOneWidget);

    choose(PageSharpen.high);
    await tester.pump();
    expect(find.text('Sharpening…'), findsOneWidget);
    await report(tester, SharpenStage.sharpened, PageSharpen.high);
    await settle();
    expect(find.text('Sharpened · High'), findsOneWidget);
    // It stays as long as the bars do.
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('Sharpened · High'), findsOneWidget);

    choose(PageSharpen.medium);
    await tester.pump();
    await report(tester, SharpenStage.notPossible, PageSharpen.medium);
    await settle();
    expect(find.text('Too large to sharpen'), findsOneWidget);
    choose(PageSharpen.off);
    await tester.pump();
    await settle();
    await settle();
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('the label comes with the bars; the page number stays plain', (
    tester,
  ) async {
    choose(PageSharpen.high);
    final bars = ValueNotifier(false);
    addTearDown(bars.dispose);
    await show(
      tester,
      ReaderChromeLayout(
        currentIndex: 0,
        page: 'a',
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
    final label = find.text('Sharpened · High');
    expect(find.text('1 / 18'), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
    expect(label, findsNothing);

    bars.value = true;
    await tester.pumpAndSettle();
    expect(find.text('1 / 18'), findsNothing);
    expect(label, findsOneWidget);

    bars.value = false;
    await tester.pumpAndSettle();
    expect(find.text('1 / 18'), findsOneWidget);
    expect(label, findsNothing);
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
        'Tap the middle of a page',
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
