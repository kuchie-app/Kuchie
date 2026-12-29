// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/platform/platform_runtime.dart';
import 'package:kuchie/src/widgets/search_field.dart';
import 'package:kuchie/src/widgets/selection_action_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    debugAndroidOverride = null;
    selectionBarsShown.value = 0;
  });

  Future<List<String?>> openSearch(
    WidgetTester tester, {
    bool closesOnBack = true,
  }) async {
    final changes = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Text('home'),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) {
              var open = true;
              return StatefulBuilder(
                builder: (context, setState) => Scaffold(
                  body: open
                      ? SearchField(
                          onChanged: changes.add,
                          onClose: () => setState(() => open = false),
                          closesOnBack: closesOnBack,
                        )
                      : const Text('page'),
                ),
              );
            },
          ),
        );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ferry');
    return changes;
  }

  testWidgets("Android's Back closes the search, then leaves the page", (
    tester,
  ) async {
    debugAndroidOverride = true;
    final changes = await openSearch(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
    expect(changes, ['ferry', null]);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('the icons of a search field have names for TalkBack', (
    tester,
  ) async {
    debugAndroidOverride = true;
    await openSearch(tester);
    await tester.pump();
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
  });

  testWidgets('Back leaves the search open while titles are selected', (
    tester,
  ) async {
    debugAndroidOverride = true;
    await openSearch(tester);
    selectionBarsShown.value = 1;

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SearchField), findsOneWidget);
  });

  testWidgets('an opened search takes the focus from the page', (tester) async {
    debugAndroidOverride = true;
    final page = FocusNode();
    addTearDown(page.dispose);
    var open = false;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Column(
                children: [
                  if (open) SearchField(onClose: () {}),
                  Focus(focusNode: page, child: const Text('titles')),
                ],
              );
            },
          ),
        ),
      ),
    );
    page.requestFocus();
    await tester.pumpAndSettle();
    expect(page.hasPrimaryFocus, isTrue);

    update(() => open = true);
    await tester.pumpAndSettle();
    expect(page.hasPrimaryFocus, isFalse);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('Back leaves a page whose search is always there', (
    tester,
  ) async {
    debugAndroidOverride = true;
    await openSearch(tester, closesOnBack: false);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a field that is always there has no arrow, only an X while '
      'there is text', (tester) async {
    final changes = <String?>[];
    final submitted = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SearchField(onChanged: changes.add, onSubmitted: submitted.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.byTooltip('Clear text'), findsNothing);

    await tester.enterText(find.byType(TextField), 'ferry');
    await tester.pump();
    // The magnifier leaves the text alone.
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    expect(field.controller!.text, 'ferry');

    await tester.tap(find.byTooltip('Clear text'));
    await tester.pumpAndSettle();
    expect(field.controller!.text, isEmpty);
    expect(changes, ['ferry', null]);
    expect(submitted, [null]);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(find.byTooltip('Clear text'), findsNothing);
  });
}
