// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/theme/brand.dart';
import 'package:kuchie/src/widgets/app_bottom_sheet.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_surface.dart';
import 'package:kuchie/src/widgets/panel/panel_rows.dart';
import 'package:kuchie/src/widgets/panel/panel_sheet.dart';
import 'package:kuchie/src/widgets/panel/panel_theme.dart';
import 'package:material_ui/material_ui.dart';

ThemeData _black(TargetPlatform platform) => ThemeData(
  platform: platform,
  colorScheme: const ColorScheme.dark(surface: Colors.black),
);

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(390, 844),
    ThemeData? theme,
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? _black(TargetPlatform.iOS),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget opener(void Function(BuildContext context) open) => Builder(
    builder: (context) =>
        TextButton(onPressed: () => open(context), child: const Text('open')),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('surface', () {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('solid dark grey from edge to edge on ${platform.name}', (
        tester,
      ) async {
        await pump(
          tester,
          opener(
            (context) => showPanelSheet<void>(
              context: context,
              title: 'Panel',
              cards: (_) => [
                PanelCard(
                  children: [PanelRow(title: 'Row', onTap: () {})],
                ),
              ],
            ),
          ),
          theme: _black(platform),
        );
        await open(tester);

        final material = tester.widget<Material>(
          find
              .descendant(
                of: find.byType(AppSheetSurface),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(material.color, const Color(0xFF161618));
        expect(find.byType(AppleGlassSurface), findsNothing);
        final panel = tester.getRect(find.byType(AppSheetSurface));
        expect(panel.left, 0);
        expect(panel.right, 390);
        expect(panel.bottom, 844);
        // The last row stays clear of the home indicator.
        expect(
          tester.getRect(find.byType(PanelCard)).bottom,
          lessThanOrEqualTo(844 - 34),
        );
      });
    }

    test('a light theme gets white cards on light grey', () {
      final colors = PanelColors.from(
        ColorScheme.fromSeed(seedColor: Colors.indigo),
      );
      expect(colors.card, Colors.white);
      expect(colors.surface.computeLuminance(), lessThan(.96));
    });
  });

  group('segments', () {
    Widget filter({String title = 'Unread', bool? value}) => PanelCard(
      children: [
        PanelSegmentRow<bool?>(
          title: title,
          options: const [(null, 'Any'), (true, 'Yes'), (false, 'No')],
          value: value,
          accented: value != null,
          onChanged: (_) {},
        ),
      ],
    );

    Color? fill(WidgetTester tester, String label) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.ancestor(
                        of: find.text(label),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .color;

    testWidgets('accent only while the filter is on', (tester) async {
      await pump(tester, filter());
      final accent = Theme.of(tester.element(find.byType(PanelCard))).accent;
      expect(fill(tester, 'Any'), isNot(accent));
      await pump(tester, filter(value: true));
      expect(fill(tester, 'Yes'), accent);
      expect(fill(tester, 'Any')!.a, 0);
    });

    testWidgets('beside the name, under it, then as a list', (tester) async {
      await pump(tester, filter());
      expect(
        tester.getCenter(find.text('Any')).dy,
        closeTo(tester.getCenter(find.text('Unread')).dy, 1),
      );
      await pump(tester, filter(title: 'A filter with quite a long name'));
      expect(
        tester.getTopLeft(find.text('Any')).dy,
        greaterThan(
          tester.getBottomLeft(find.text('A filter with quite a long name')).dy,
        ),
      );
      expect(
        tester.getCenter(find.text('Any')).dy,
        tester.getCenter(find.text('No')).dy,
      );
      await pump(
        tester,
        PanelCard(
          children: [
            PanelSegmentRow<int>(
              title: 'Sharpen pages',
              options: const [
                (0, 'Off'),
                (1, 'Automatically'),
                (2, 'Low'),
                (3, 'Medium'),
                (4, 'High'),
              ],
              value: 1,
              onChanged: (_) {},
            ),
          ],
        ),
        size: const Size(320, 568),
        textScale: 1.6,
      );
      expect(
        tester.getTopLeft(find.text('High')).dy,
        greaterThan(tester.getBottomLeft(find.text('Medium')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('every row fits a small phone, large text and right-to-left', (
    tester,
  ) async {
    const long = 'A rather long name for a setting of the reader';
    for (final (size, scale, locale) in const [
      (Size(320, 568), 1.0, Locale('en')),
      (Size(320, 568), 2.0, Locale('de')),
      (Size(375, 667), 1.35, Locale('ar')),
      (Size(844, 390), 1.0, Locale('ar')),
    ]) {
      await pump(
        tester,
        size: size,
        textScale: scale,
        locale: locale,
        PanelScroll(
          children: [
            const PanelHeading('Heading', hint: long),
            PanelCard(
              children: [
                for (final title in ['Short', long]) ...[
                  PanelRow(
                    icon: Icons.abc,
                    title: title,
                    value: long,
                    menu: true,
                    onTap: () {},
                  ),
                  PanelCheckRow(
                    title: title,
                    subtitle: long,
                    chosen: true,
                    onTap: () {},
                  ),
                  PanelSwitchRow(
                    title: title,
                    subtitle: long,
                    value: true,
                    onChanged: (_) {},
                  ),
                  PanelSliderRow(
                    icon: Icons.abc,
                    title: title,
                    value: 3,
                    min: 0,
                    max: 255,
                    divisions: 255,
                    labelOf: (value) => '${value.round()}',
                    onChanged: (_) {},
                    onReset: () {},
                  ),
                  PanelStepperRow(
                    icon: Icons.abc,
                    title: title,
                    value: 5,
                    min: 1,
                    max: 30,
                    labelOf: (value) => '$value seconds',
                    onChanged: (_) {},
                  ),
                  PanelSegmentRow<int>(
                    title: title,
                    options: const [(0, 'Any'), (1, 'Yes'), (2, 'No')],
                    value: 0,
                    onChanged: (_) {},
                  ),
                ],
              ],
            ),
          ],
        ),
      );
      expect(tester.takeException(), isNull, reason: '$size ×$scale $locale');
    }
  });

  testWidgets('− and + stop at the ends', (tester) async {
    var value = 1;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => PanelCard(
          children: [
            PanelStepperRow(
              title: 'Every',
              value: value,
              min: 1,
              max: 2,
              labelOf: (value) => '$value s',
              onChanged: (next) => setState(() => value = next),
            ),
          ],
        ),
      ),
    );
    bool canTap(String tooltip) =>
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip(tooltip),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed !=
        null;
    expect(canTap('0 s'), isFalse);
    await tester.tap(find.byTooltip('2 s'));
    await tester.pumpAndSettle();
    expect(value, 2);
    expect(canTap('1 s'), isTrue);
    expect(canTap('3 s'), isFalse);
  });

  testWidgets('a choice returns what was tapped, closing it returns nothing', (
    tester,
  ) async {
    (int?,)? picked;
    var answers = 0;
    await pump(
      tester,
      opener((context) async {
        picked = await showPanelChoice<(int?,)>(
          context: context,
          title: 'Start with',
          options: const [((null,), 'Automatic'), ((1,), 'One')],
          current: (null,),
        );
        answers++;
      }),
    );
    await open(tester);
    expect(
      tester
          .widget<PanelCheckRow>(
            find.ancestor(
              of: find.text('Automatic'),
              matching: find.byType(PanelCheckRow),
            ),
          )
          .chosen,
      isTrue,
    );
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect((answers, picked), (1, (1,)));
    await open(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect((answers, picked), (2, null));
  });

  testWidgets('tabs keep the height of the longest one', (tester) async {
    Widget rows(int count) => PanelScroll(
      children: [
        PanelCard(
          children: [
            for (var i = 0; i < count; i++)
              PanelRow(title: 'Row $count.$i', onTap: () {}),
          ],
        ),
      ],
    );
    await pump(
      tester,
      opener(
        (context) => showAppBottomSheet<void>(
          context: context,
          toBottomEdge: true,
          builder: (_) => PanelTabs(
            title: 'Chapters',
            trailingOf: (tab) => tab == 0 ? const Text('Reset') : null,
            labels: const ['Filter', 'Sort'],
            children: [rows(6), rows(2)],
          ),
        ),
      ),
      theme: _black(TargetPlatform.android),
    );
    await open(tester);
    final before = tester.getRect(find.byType(AppSheetSurface));
    expect(before.top, greaterThan(200));
    expect(find.text('Reset'), findsOneWidget);
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    expect(find.text('Row 2.0').hitTestable(), findsOneWidget);
    expect(find.text('Row 6.0').hitTestable(), findsNothing);
    expect(find.text('Reset'), findsNothing);
    expect(tester.getRect(find.byType(AppSheetSurface)), before);
    // A swipe goes back.
    await tester.fling(find.text('Row 2.0'), const Offset(200, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Row 6.0').hitTestable(), findsOneWidget);
  });

  testWidgets('a list of thousands builds only what is on screen', (
    tester,
  ) async {
    final built = <int>{};
    await pump(
      tester,
      opener(
        (context) => showAppBottomSheet<void>(
          context: context,
          toBottomEdge: true,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: PanelScroll(
                  shrinkWrap: true,
                  slivers: [
                    SliverPanelCard(
                      itemCount: 5000,
                      itemBuilder: (_, index) {
                        built.add(index);
                        return PanelCheckRow(
                          title: 'Tag $index',
                          chosen: index.isEven,
                          onTap: () {},
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await open(tester);
    expect(find.text('Tag 0'), findsOneWidget);
    expect(built.length, lessThan(40));
  });
}
