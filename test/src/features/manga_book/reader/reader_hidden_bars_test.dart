// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/chrome/reader_chrome.dart';
import 'package:kuchie/src/global_providers/global_providers.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Bar extends StatefulWidget {
  const _Bar(this.made);

  final VoidCallback made;

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  @override
  void initState() {
    super.initState();
    widget.made();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 48);
}

/// Each page turned while reading built the hidden bars again.
void main() {
  for (final sideSeekBar in [false, true]) {
    testWidgets(
      'bars that come and go stay the same ones, seek bar at the side: '
      '$sideSeekBar',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final visibility = ValueNotifier(false);
        addTearDown(visibility.dispose);
        final navigator = GlobalKey<NavigatorState>();
        var top = 0;
        var bottom = 0;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              navigatorKey: navigator,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const SizedBox.shrink(),
            ),
          ),
        );
        navigator.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              body: Stack(
                children: [
                  ReaderChromeLayout(
                    currentIndex: 3,
                    pageCount: 18,
                    visibility: visibility,
                    showSideSeekBar: sideSeekBar,
                    modeLabel: 'Paged',
                    onChanged: (_) {},
                    onPreviousChapter: null,
                    onNextChapter: null,
                    topBar: (_) => _Bar(() => top++),
                    bottomBar: (_) => _Bar(() => bottom++),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect((top, bottom), (0, 0), reason: 'the reader still slides in');

        await tester.pumpAndSettle();
        expect((top, bottom), (1, 1), reason: 'ready for the first tap');

        for (final shown in [true, false, true, false]) {
          visibility.value = shown;
          await tester.pumpAndSettle();
        }
        expect((top, bottom), (1, 1), reason: 'the same bars each time');
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }

  testWidgets('bars called for while the reader slides in show at once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final visibility = ValueNotifier(false);
    addTearDown(visibility.dispose);
    final navigator = GlobalKey<NavigatorState>();
    var top = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SizedBox.shrink(),
        ),
      ),
    );
    navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: Stack(
            children: [
              ReaderChromeLayout(
                currentIndex: 3,
                pageCount: 18,
                visibility: visibility,
                showSideSeekBar: false,
                onChanged: (_) {},
                onPreviousChapter: null,
                onNextChapter: null,
                topBar: (_) => _Bar(() => top++),
                bottomBar: (_) => const SizedBox(height: 48),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    visibility.value = true;
    await tester.pump();
    expect(top, 1);
    await tester.pumpAndSettle();
    expect(top, 1);
  });

  testWidgets('hidden bars wait, and show the right page when called for', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final visibility = ValueNotifier(true);
    addTearDown(visibility.dispose);
    final page = ValueNotifier(0);
    addTearDown(page.dispose);
    final built = <String, int>{'top': 0, 'bottom': 0};
    Widget bar(String name) {
      built[name] = built[name]! + 1;
      return SizedBox(height: 48, child: Text('$name ${page.value}'));
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Stack(
              children: [
                ListenableBuilder(
                  listenable: Listenable.merge([page, visibility]),
                  builder: (context, _) => ReaderChromeLayout(
                    currentIndex: page.value,
                    pageCount: 18,
                    visibility: visibility,
                    showSideSeekBar: false,
                    onChanged: (_) {},
                    onPreviousChapter: null,
                    onNextChapter: null,
                    topBar: (_) => bar('top'),
                    bottomBar: (_) => bar('bottom'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // In sight they follow every page.
    page.value = 1;
    await tester.pumpAndSettle();
    expect(find.text('top 1'), findsOneWidget);
    expect(find.text('bottom 1'), findsOneWidget);

    visibility.value = false;
    await tester.pumpAndSettle();
    page.value = 2;
    await tester.pumpAndSettle();
    final before = Map.of(built);
    for (var i = 3; i < 10; i++) {
      page.value = i;
      await tester.pumpAndSettle();
    }
    expect(built, before, reason: 'nobody sees them');

    // The first frame that slides them in has the right page.
    visibility.value = true;
    await tester.pump();
    expect(find.text('top 9', skipOffstage: false), findsOneWidget);
    expect(find.text('bottom 9', skipOffstage: false), findsOneWidget);
    await tester.pumpAndSettle();
    page.value = 10;
    await tester.pumpAndSettle();
    expect(find.text('bottom 10'), findsOneWidget);
  });
}
