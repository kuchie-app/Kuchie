// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fluttertoast/fluttertoast.dart' show FToastBuilder;
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/routes/router_config.dart';
import 'package:kuchie/src/utils/extensions/custom_extensions.dart';
import 'package:kuchie/src/utils/misc/copy_with_feedback.dart';
import 'package:kuchie/src/utils/misc/toast/toast.dart';
import 'package:material_ui/material_ui.dart';

Future<Toast> _pumpToastHost(WidgetTester tester) async {
  late BuildContext hostContext;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return Toast(hostContext);
}

void main() {
  testWidgets('permission denial explains the account restriction', (
    tester,
  ) async {
    final toast = await _pumpToastHost(tester);
    toast.showError(
      'Exception while fetching data (/download) : Forbidden\r\n'
      'server.ForbiddenException: Forbidden',
    );
    await tester.pump();
    expect(
      find.text('Your account does not have permission for this action.'),
      findsOneWidget,
    );
    expect(find.textContaining('ForbiddenException'), findsNothing);
    toast.close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a server out of reach is named as such', (tester) async {
    final toast = await _pumpToastHost(tester);
    toast.showServerError(
      OperationMessageException(
        OperationException(
          linkException: ServerException(
            originalException: const SocketException('Connection refused'),
            parsedResponse: null,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Needs a connection to the server'), findsOneWidget);
    expect(find.text('Something went wrong'), findsNothing);
    toast.close();
    await tester.pump(const Duration(seconds: 5));

    toast.showServerError(Exception('Category is full'));
    await tester.pump();
    expect(find.text('Category is full'), findsOneWidget);
    toast.close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a copy is confirmed by the toast with a check, not a snackbar', (
    tester,
  ) async {
    late BuildContext page;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          builder: FToastBuilder(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                page = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    copyWithFeedback(page, 'Futari Bus');
    await tester.pump();
    // Says what was copied.
    expect(find.text('“Futari Bus” copied'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    // As wide as its words, not a bar across the screen.
    final pill = tester.getSize(
      find.ancestor(
        of: find.text('“Futari Bus” copied'),
        matching: find.byType(BackdropFilter),
      ),
    );
    expect(pill.width, lessThan(800 - 48 - 100));
    Toast(page).close();
    await tester.pump(const Duration(seconds: 5));

    // A long title is cut short in the toast only.
    copyWithFeedback(page, 'Ore dake Level Up na Ken: Ragnarok no Sekai de');
    await tester.pump();
    expect(
      find.text('“Ore dake Level Up na Ken: Ragnarok no…” copied'),
      findsOneWidget,
    );
    Toast(page).close();
    await tester.pump(const Duration(seconds: 5));

    // Several lines: the first one names it.
    Toast(page).showCopied('Kuchie 2.5.0\nServer: none');
    await tester.pump();
    expect(find.text('“Kuchie 2.5.0” copied'), findsOneWidget);
    Toast(page).close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a notice from anywhere shows as the toast, not a snackbar', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          builder: FToastBuilder(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );
    showAppNotice('Marked 3 series as read');
    await tester.pump();
    expect(find.text('Marked 3 series as read'), findsOneWidget);
    expect(find.byType(ToastWidget), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    Toast(rootNavigatorKey.currentContext!).close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a toast on a phone stays clear of the tab bar', (tester) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1
      ..viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    final toast = await _pumpToastHost(tester);
    toast.show('Queued');
    await tester.pump();
    // Without Liquid Glass the tab bar is 80 points above the home indicator.
    expect(
      tester.getBottomLeft(find.byType(ToastWidget)).dy,
      lessThanOrEqualTo(874 - 34 - 80),
    );
    toast.close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the notice of work going on stays until it is done', (
    tester,
  ) async {
    final toast = await _pumpToastHost(tester);
    final message = ValueNotifier('Importing…');
    final done = toast.showOngoing(message);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Importing…'), findsOneWidget);
    message.value = 'Importing… 2/3';
    await tester.pump();
    expect(find.text('Importing… 2/3'), findsOneWidget);
    done();
    await tester.pump();
    expect(find.text('Importing… 2/3'), findsNothing);
  });

  testWidgets('another toast takes its place and is not closed with it', (
    tester,
  ) async {
    final toast = await _pumpToastHost(tester);
    final done = toast.showOngoing(ValueNotifier('Importing…'));
    await tester.pump(const Duration(seconds: 3));
    toast.showError('Category is full');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Importing…'), findsNothing);
    expect(find.text('Category is full'), findsOneWidget);
    done();
    await tester.pump();
    expect(find.text('Category is full'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
