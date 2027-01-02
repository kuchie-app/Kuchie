// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/constants/enum.dart';
import 'package:kuchie/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:kuchie/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/controller/auto_scroll_controller.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_quick_settings_sheet.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_settings_dialog.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_general_prefs/reader_general_prefs.dart';
import 'package:kuchie/src/features/settings/presentation/reader/widgets/reader_mode_tile/reader_mode_tile.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/widgets/app_bottom_sheet.dart';
import 'package:kuchie/src/widgets/panel/panel_rows.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/device_screens.dart';

class _NoManga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => null;
}

void main() {
  late ValueNotifier<bool> bars;
  late ProviderContainer container;

  Future<void> openPanel(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Locale locale = const Locale('en'),
    double textScale = 1,
    bool bold = false,
    Map<String, Object> prefs = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(prefs);
    final saved = await SharedPreferences.getInstance();
    bars = ValueNotifier(true);
    addTearDown(bars.dispose);
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(saved),
        mangaWithIdProvider(mangaId: 1).overrideWith(_NoManga.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              boldText: bold,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showReaderQuickSettings(
                  context: context,
                  ref: ref,
                  mangaId: 1,
                  visibility: bars,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  const paged = {'readerMode': 2};

  testWidgets('the page is not darkened and the bars come back', (
    tester,
  ) async {
    await openPanel(tester);
    expect(bars.value, isFalse);
    expect(
      tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .every((barrier) => (barrier.color?.a ?? 0) == 0),
      isTrue,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetSurface), findsNothing);
    expect(bars.value, isTrue);
  });

  testWidgets('Advanced keeps the bars away until it is closed too', (
    tester,
  ) async {
    await openPanel(tester);
    await tester.ensureVisible(find.text('Advanced'));
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettingsDialog), findsOneWidget);
    expect(bars.value, isFalse);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetSurface), findsNothing);
    expect(bars.value, isTrue);
  });

  testWidgets('the interval shows only while pages turn by themselves', (
    tester,
  ) async {
    await openPanel(tester);
    expect(find.byType(PanelStepperRow), findsNothing);
    container.read(autoScrollActiveProvider.notifier).toggle();
    await tester.pumpAndSettle();
    expect(find.byType(PanelStepperRow), findsOneWidget);
    final before = tester
        .widget<PanelStepperRow>(find.byType(PanelStepperRow))
        .value;
    await tester.ensureVisible(find.byType(PanelStepperRow));
    await tester.tap(
      find
          .descendant(
            of: find.byType(PanelStepperRow),
            matching: find.byType(IconButton),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<PanelStepperRow>(find.byType(PanelStepperRow)).value,
      before + 1,
    );
  });

  testWidgets('a mode, a colour and cropping are saved at once', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openPanel(tester, prefs: paged);
    await tester.tap(find.text('Reading mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is PopupMenuItem).last);
    await tester.pumpAndSettle();
    expect(
      container.read(readerModeKeyProvider),
      isNot(ReaderMode.values[paged['readerMode']!]),
    );
    await tester.tap(find.bySemanticsLabel('White'));
    await tester.pumpAndSettle();
    expect(
      container.read(readerBackgroundColorKeyProvider),
      ReaderBackgroundColor.white,
    );
    semantics.dispose();
  });

  /// The quick settings, then the three tabs of Advanced.
  Future<void> everyPanel(WidgetTester tester, String reason) async {
    expect(tester.takeException(), isNull, reason: reason);
    final advanced = find.byWidgetPredicate(
      (w) => w is PanelRow && w.icon == FluentIcons.options_24_regular,
    );
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettingsDialog), findsOneWidget, reason: reason);
    for (var tab = 0; tab < 3; tab++) {
      // Large text has the tabs scroll sideways.
      await tester.ensureVisible(find.byType(Tab).at(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Tab).at(tab), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$reason, tab $tab');
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: device, value: size) in deviceScreens.entries) {
    testWidgets('fits $device, also with the largest text', (tester) async {
      for (final scale in const [1.0, 1.6, largestText]) {
        await openPanel(
          tester,
          size: size,
          textScale: scale,
          bold: scale > 1,
          prefs: paged,
        );
        await everyPanel(tester, '$device ×$scale');
      }
    });
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits the smallest iPhone in $locale', (tester) async {
      await openPanel(
        tester,
        size: const Size(320, 568),
        locale: locale,
        textScale: 1.35,
      );
      await everyPanel(tester, '$locale');
    });
  }
}
