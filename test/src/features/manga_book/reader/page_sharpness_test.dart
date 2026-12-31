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

  final ring = find.byType(CircularProgressIndicator);
  final sign = find.byWidgetPredicate(
    (widget) => widget is Icon && widget.semanticLabel == 'Sharpened',
  );

  group('beside the page number', () {
    testWidgets('a ring only for a wait that is felt, then the sign', (
      tester,
    ) async {
      choose(PageSharpen.medium);
      await show(tester, const PageSharpnessIcon(page: 'a'));
      await report(tester, SharpenStage.working, PageSharpen.medium);
      expect(ring, findsNothing);
      await tester.pump(const Duration(milliseconds: 260));
      expect(ring, findsOneWidget);
      await report(tester, SharpenStage.sharpened, PageSharpen.medium);
      expect(ring, findsNothing);
      expect(sign, findsOneWidget);
    });

    testWidgets('nothing for a page Auto leaves alone, nor with it off', (
      tester,
    ) async {
      choose(PageSharpen.auto);
      await show(tester, const PageSharpnessIcon(page: 'a'));
      await report(tester, SharpenStage.asIs, PageSharpen.off);
      await tester.pump(const Duration(seconds: 1));
      expect(ring, findsNothing);
      expect(sign, findsNothing);

      await report(tester, SharpenStage.sharpened, PageSharpen.low);
      expect(sign, findsOneWidget);
      choose(PageSharpen.off);
      await tester.pump();
      expect(sign, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(ring, findsNothing);
    });

    testWidgets('no ring turns for a page that is not on screen', (
      tester,
    ) async {
      choose(PageSharpen.high);
      await show(tester, const PageSharpnessIcon(page: 'a'));
      await tester.pump(const Duration(seconds: 1));
      expect(ring, findsNothing);
      await report(tester, SharpenStage.loading, PageSharpen.high);
      choose(PageSharpen.low);
      await tester.pump(const Duration(seconds: 1));
      expect(ring, findsNothing);
      await end(tester);
    });

    testWidgets('a page sharpened at the level before is not done yet', (
      tester,
    ) async {
      choose(PageSharpen.low);
      await show(tester, const PageSharpnessIcon(page: 'a'));
      await report(tester, SharpenStage.sharpened, PageSharpen.low);
      expect(sign, findsOneWidget);
      choose(PageSharpen.high);
      await tester.pump();
      expect(sign, findsNothing);
      await report(tester, SharpenStage.sharpened, PageSharpen.high);
      expect(sign, findsOneWidget);
      await end(tester);
    });
  });

  testWidgets('a level picked in the reader says how the page came out', (
    tester,
  ) async {
    choose(PageSharpen.auto);
    await show(tester, const PageSharpnessLabel(page: 'a', dark: true));
    await report(tester, SharpenStage.asIs, PageSharpen.off);
    // Not while reading on: only after a pick.
    expect(find.byType(Text), findsNothing);

    choose(PageSharpen.high);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Sharpening…'), findsOneWidget);
    await report(tester, SharpenStage.sharpened, PageSharpen.high);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Sharpened · High'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(Text), findsNothing);

    choose(PageSharpen.auto);
    await tester.pump();
    await report(tester, SharpenStage.asIs, PageSharpen.off);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Already sharp'), findsOneWidget);
    choose(PageSharpen.medium);
    await tester.pump();
    await report(tester, SharpenStage.notPossible, PageSharpen.medium);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Too large to sharpen'), findsOneWidget);
    choose(PageSharpen.off);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(Text), findsNothing);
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
        'Beside the page number',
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
